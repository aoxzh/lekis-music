//! RSS / Atom 播客订阅源与极简 XML 树解析。

use super::util::{
    format_date, host_of, html_to_text, nonempty, parse_date_ms, parse_duration_ms, resolve_url,
    truncate, validate_http_url,
};
use super::{ParsedFeed, PodcastChapter};
use lekis_types::{LekisError, Podcast, PodcastEpisode, PodcastEpisodeId, PodcastId, Result};
use quick_xml::events::{BytesStart, Event};
use quick_xml::{Reader, XmlVersion};
use url::Url;

// ---------------------------------------------------------------------------
// 极简 XML 树
// ---------------------------------------------------------------------------

#[derive(Debug, Default, Clone)]
pub(super) struct Node {
    /// 带前缀的名字（`itunes:image`）。
    name: String,
    attrs: Vec<(String, String)>,
    text: String,
    pub(super) children: Vec<Node>,
}

impl Node {
    pub(super) fn local(&self) -> &str {
        self.name.rsplit_once(':').map_or(&self.name, |(_, l)| l)
    }

    fn prefix(&self) -> Option<&str> {
        self.name.split_once(':').map(|(p, _)| p)
    }

    pub(super) fn attr(&self, key: &str) -> Option<&str> {
        self.attrs
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(key))
            .map(|(_, v)| v.as_str())
            .map(str::trim)
            .filter(|v| !v.is_empty())
    }

    /// 精确匹配带前缀的名字（`itunes:duration`；无前缀写 `title`）。
    fn child(&self, name: &str) -> Option<&Node> {
        self.children
            .iter()
            .find(|c| c.name.eq_ignore_ascii_case(name))
    }

    fn children<'a>(&'a self, name: &'a str) -> impl Iterator<Item = &'a Node> + 'a {
        self.children
            .iter()
            .filter(move |c| c.name.eq_ignore_ascii_case(name))
    }

    /// 匹配本地名（忽略前缀）。
    fn child_local(&self, local: &str) -> Option<&Node> {
        self.children
            .iter()
            .find(|c| c.local().eq_ignore_ascii_case(local))
    }

    fn text_of(&self, name: &str) -> Option<String> {
        self.child(name)
            .and_then(|n| nonempty(Some(n.text.clone())))
    }
}

pub(super) fn parse_xml(xml: &str) -> Result<Node> {
    let mut reader = Reader::from_str(xml.trim_start_matches('\u{feff}'));
    reader.config_mut().trim_text(false);
    let mut stack: Vec<Node> = Vec::new();
    let mut root: Option<Node> = None;
    loop {
        let event = reader
            .read_event()
            .map_err(|e| LekisError::invalid(format!("XML parse failed: {e}")))?;
        match event {
            Event::Start(start) => stack.push(node_from_tag(&start)),
            Event::Empty(empty) => {
                let node = node_from_tag(&empty);
                attach(&mut stack, &mut root, node);
            }
            Event::End(_) => {
                if let Some(node) = stack.pop() {
                    attach(&mut stack, &mut root, node);
                }
            }
            Event::Text(text) => {
                if let Some(top) = stack.last_mut() {
                    let raw = text.into_inner();
                    let decoded = quick_xml::escape::unescape(&raw)
                        .map(|c| c.into_owned())
                        .unwrap_or_else(|_| raw.into_owned());
                    top.text.push_str(&decoded);
                }
            }
            Event::CData(cdata) => {
                if let Some(top) = stack.last_mut() {
                    top.text.push_str(&cdata.into_inner());
                }
            }
            Event::GeneralRef(reference) => {
                if let Some(top) = stack.last_mut() {
                    let raw = format!("&{};", reference.as_ref());
                    match quick_xml::escape::unescape(&raw) {
                        Ok(value) => top.text.push_str(&value),
                        Err(_) => top.text.push_str(&raw),
                    }
                }
            }
            Event::Eof => break,
            _ => {}
        }
    }
    // 不平衡的尾巴（截断的 RSS）：尽量把已经读到的部分挂回去。
    while let Some(node) = stack.pop() {
        attach(&mut stack, &mut root, node);
    }
    root.ok_or_else(|| LekisError::invalid("document has no root element"))
}

fn node_from_tag(tag: &BytesStart<'_>) -> Node {
    let mut node = Node {
        name: tag.name().as_ref().to_string(),
        ..Node::default()
    };
    for attr in tag.attributes().with_checks(false).flatten() {
        let key = attr.key.as_ref().to_string();
        let value = attr
            .normalized_value(XmlVersion::Implicit1_0)
            .map(|v| v.into_owned())
            .unwrap_or_default();
        node.attrs.push((key, value));
    }
    node
}

fn attach(stack: &mut [Node], root: &mut Option<Node>, node: Node) {
    match stack.last_mut() {
        Some(parent) => parent.children.push(node),
        None => {
            if root.is_none() {
                *root = Some(node);
            }
        }
    }
}

// ---------------------------------------------------------------------------
// RSS / Atom
// ---------------------------------------------------------------------------

/// 解析 RSS 2.0（含 `itunes:*` / `podcast:*` / `content:encoded`）或 Atom。
///
/// 没有音频 enclosure 的条目会被跳过；相对地址按 `feed_url` 解析。
pub fn parse_feed(xml: &str, feed_url: &str) -> Result<ParsedFeed> {
    let feed_url = validate_http_url(feed_url)?;
    let base = Url::parse(&feed_url).ok();
    let root = parse_xml(xml).map_err(|e| {
        LekisError::invalid(format!(
            "{feed_url} is not a valid podcast feed: {}",
            e.message
        ))
    })?;
    let mut parsed = match root.local().to_ascii_lowercase().as_str() {
        "rss" | "rdf" => {
            let channel = root
                .child_local("channel")
                .ok_or_else(|| LekisError::invalid("RSS feed has no <channel>"))?;
            parse_rss_channel(channel, &feed_url, base.as_ref())
        }
        "feed" => parse_atom(&root, &feed_url, base.as_ref()),
        "html" => {
            return Err(LekisError::invalid(format!(
                "{feed_url} is a web page, not a podcast RSS feed"
            )))
        }
        other => {
            return Err(LekisError::invalid(format!(
                "{feed_url} is not a podcast feed (root element <{other}>)"
            )))
        }
    };
    // 新的在前；没有日期的保持原顺序排在后面。
    parsed
        .episodes
        .sort_by_key(|e| std::cmp::Reverse(e.published_at.unwrap_or(i64::MIN)));
    // 同一个 guid 出现多次时只留第一条（有的源会重复发布）。
    let mut seen = std::collections::HashSet::new();
    parsed.episodes.retain(|e| seen.insert(e.guid.clone()));
    parsed.podcast.episode_count = parsed.episodes.len() as u32;
    parsed.podcast.unplayed_count = parsed.episodes.len() as u32;
    parsed.podcast.latest_published_at =
        parsed.episodes.iter().filter_map(|e| e.published_at).max();
    Ok(parsed)
}

pub(super) fn empty_podcast(feed_url: &str) -> Podcast {
    Podcast {
        id: PodcastId(0),
        feed_url: feed_url.to_string(),
        itunes_id: None,
        title: String::new(),
        author: None,
        description: None,
        artwork_url: None,
        link: None,
        language: None,
        categories: Vec::new(),
        subscribed: false,
        subscribed_at: None,
        last_refreshed_at: None,
        last_error: None,
        episode_count: 0,
        unplayed_count: 0,
        latest_published_at: None,
    }
}

pub(super) fn empty_episode() -> PodcastEpisode {
    PodcastEpisode {
        id: PodcastEpisodeId(0),
        podcast_id: PodcastId(0),
        podcast_title: String::new(),
        guid: String::new(),
        title: String::new(),
        description: None,
        audio_url: String::new(),
        mime_type: None,
        size_bytes: None,
        duration_ms: 0,
        published_at: None,
        artwork_url: None,
        episode_no: None,
        season_no: None,
        link: None,
        position_ms: 0,
        played: false,
        last_played_at: None,
    }
}

fn parse_rss_channel(channel: &Node, feed_url: &str, base: Option<&Url>) -> ParsedFeed {
    let mut podcast = empty_podcast(feed_url);
    podcast.title = channel
        .text_of("title")
        .or_else(|| channel.text_of("itunes:title"))
        .map(|t| html_to_text(&t))
        .unwrap_or_else(|| host_of(feed_url));
    podcast.author = channel
        .text_of("itunes:author")
        .or_else(|| {
            channel
                .child("itunes:owner")
                .and_then(|o| o.text_of("itunes:name"))
        })
        .or_else(|| channel.text_of("author"))
        .or_else(|| channel.text_of("managingEditor"));
    podcast.description = channel
        .text_of("description")
        .or_else(|| channel.text_of("itunes:summary"))
        .or_else(|| channel.text_of("itunes:subtitle"))
        .map(|d| truncate(html_to_text(&d)));
    podcast.artwork_url = channel
        .child("itunes:image")
        .and_then(|i| i.attr("href"))
        .map(str::to_string)
        .or_else(|| channel.child("image").and_then(|i| i.text_of("url")))
        .and_then(|u| resolve_url(base, &u));
    podcast.link = channel
        .children("link")
        .find_map(|l| nonempty(Some(l.text.clone())))
        .and_then(|u| resolve_url(base, &u));
    podcast.language = channel.text_of("language");
    let mut categories = Vec::new();
    collect_categories(channel, &mut categories);
    podcast.categories = categories;

    let mut episodes = Vec::new();
    let mut chapters = std::collections::HashMap::new();
    let mut chapters_urls = std::collections::HashMap::new();
    for item in channel.children("item") {
        let Some(ep) = parse_rss_item(item, base) else {
            continue;
        };
        let item_chapters = parse_psc_chapters(item);
        if !item_chapters.is_empty() {
            chapters.insert(ep.guid.clone(), item_chapters);
        } else if let Some(url) = item
            .child("podcast:chapters")
            .and_then(|c| c.attr("url"))
            .and_then(|u| resolve_url(base, u))
        {
            chapters_urls.insert(ep.guid.clone(), url);
        }
        episodes.push(ep);
    }
    ParsedFeed {
        podcast,
        episodes,
        chapters,
        chapters_urls,
    }
}

fn parse_psc_chapters(item: &Node) -> Vec<PodcastChapter> {
    let Some(container) = item.child("psc:chapters") else {
        return Vec::new();
    };
    let mut out: Vec<PodcastChapter> = container
        .children("psc:chapter")
        .filter_map(|ch| {
            let start = ch.attr("start").and_then(parse_duration_ms)?;
            let title = ch.attr("title")?.trim().to_string();
            if title.is_empty() {
                return None;
            }
            Some(PodcastChapter {
                start_ms: start,
                title,
                url: ch.attr("href").map(str::to_string),
                img: ch.attr("image").map(str::to_string),
            })
        })
        .collect();
    out.sort_by_key(|c| c.start_ms);
    out
}

fn collect_categories(node: &Node, out: &mut Vec<String>) {
    for cat in node.children("itunes:category") {
        if let Some(text) = cat.attr("text") {
            let text = html_to_text(text);
            if !text.is_empty()
                && !out.iter().any(|c| c.eq_ignore_ascii_case(&text))
                && out.len() < 8
            {
                out.push(text);
            }
        }
        collect_categories(cat, out);
    }
}

fn parse_rss_item(item: &Node, base: Option<&Url>) -> Option<PodcastEpisode> {
    let enclosure = item
        .children("enclosure")
        .find(|e| e.attr("url").is_some() && is_audio_or_video(e.attr("type")))
        .or_else(|| item.child("enclosure"));
    let (audio_url, mime_type, size_bytes) = match enclosure.and_then(|e| e.attr("url")) {
        Some(url) => {
            let e = enclosure?;
            (
                url.to_string(),
                e.attr("type").map(str::to_string),
                e.attr("length")
                    .and_then(|l| l.parse::<u64>().ok())
                    .filter(|l| *l > 0),
            )
        }
        None => {
            // 没有 enclosure 时退回 Media RSS。
            let media = item
                .children("media:content")
                .find(|m| m.attr("url").is_some() && is_audio_or_video(m.attr("type")))?;
            (
                media.attr("url")?.to_string(),
                media.attr("type").map(str::to_string),
                media.attr("fileSize").and_then(|l| l.parse::<u64>().ok()),
            )
        }
    };
    let audio_url = resolve_url(base, &audio_url)?;

    let mut episode = empty_episode();
    episode.title = item
        .text_of("title")
        .or_else(|| item.text_of("itunes:title"))
        .map(|t| html_to_text(&t))
        .unwrap_or_default();
    episode.guid = item
        .text_of("guid")
        .map(|g| g.trim().to_string())
        .unwrap_or_else(|| audio_url.clone());
    episode.description = item
        .text_of("description")
        .or_else(|| item.text_of("content:encoded"))
        .or_else(|| item.text_of("itunes:summary"))
        .or_else(|| item.text_of("itunes:subtitle"))
        .map(|d| truncate(html_to_text(&d)))
        .filter(|d| !d.is_empty());
    episode.audio_url = audio_url;
    episode.mime_type = mime_type;
    episode.size_bytes = size_bytes;
    episode.duration_ms = item
        .text_of("itunes:duration")
        .and_then(|d| parse_duration_ms(&d))
        .unwrap_or(0);
    episode.published_at = item
        .text_of("pubDate")
        .or_else(|| item.text_of("dc:date"))
        .and_then(|d| parse_date_ms(&d));
    episode.artwork_url = item
        .child("itunes:image")
        .and_then(|i| i.attr("href"))
        .and_then(|u| resolve_url(base, u));
    episode.episode_no = item
        .text_of("itunes:episode")
        .or_else(|| item.text_of("podcast:episode"))
        .and_then(|n| n.trim().parse::<f64>().ok())
        .filter(|n| *n >= 0.0)
        .map(|n| n as u32);
    episode.season_no = item
        .text_of("itunes:season")
        .or_else(|| item.text_of("podcast:season"))
        .and_then(|n| n.trim().parse().ok());
    episode.link = item.text_of("link").and_then(|u| resolve_url(base, &u));
    if episode.title.is_empty() {
        episode.title = episode
            .published_at
            .map(format_date)
            .unwrap_or_else(|| lekis_types::tr!("未命名单集", "Untitled Episode"));
    }
    Some(episode)
}

fn parse_atom(feed: &Node, feed_url: &str, base: Option<&Url>) -> ParsedFeed {
    let mut podcast = empty_podcast(feed_url);
    podcast.title = feed
        .child_local("title")
        .and_then(|t| nonempty(Some(html_to_text(&t.text))))
        .unwrap_or_else(|| host_of(feed_url));
    podcast.author = feed
        .child_local("author")
        .and_then(|a| a.child_local("name"))
        .and_then(|n| nonempty(Some(n.text.clone())))
        .or_else(|| feed.text_of("itunes:author"));
    podcast.description = feed
        .child_local("subtitle")
        .and_then(|s| nonempty(Some(truncate(html_to_text(&s.text)))));
    podcast.artwork_url = feed
        .child("itunes:image")
        .and_then(|i| i.attr("href").map(str::to_string))
        .or_else(|| feed.child_local("logo").map(|l| l.text.clone()))
        .or_else(|| feed.child_local("icon").map(|l| l.text.clone()))
        .and_then(|u| resolve_url(base, &u));
    podcast.link = feed
        .children
        .iter()
        .filter(|c| c.local() == "link")
        .find(|l| l.attr("rel").is_none_or(|r| r == "alternate"))
        .and_then(|l| l.attr("href"))
        .and_then(|u| resolve_url(base, u));
    podcast.language = feed.attr("xml:lang").map(str::to_string);

    let episodes = feed
        .children
        .iter()
        .filter(|c| c.local() == "entry" && c.prefix().is_none_or(|p| p == "atom"))
        .filter_map(|entry| {
            let link = entry
                .children
                .iter()
                .filter(|c| c.local() == "link")
                .find(|l| l.attr("rel") == Some("enclosure"))?;
            let audio_url = resolve_url(base, link.attr("href")?)?;
            let mut episode = empty_episode();
            episode.title = entry
                .child_local("title")
                .map(|t| html_to_text(&t.text))
                .unwrap_or_default();
            episode.guid = entry
                .child_local("id")
                .and_then(|i| nonempty(Some(i.text.clone())))
                .unwrap_or_else(|| audio_url.clone());
            episode.description = entry
                .child_local("summary")
                .or_else(|| entry.child_local("content"))
                .map(|s| truncate(html_to_text(&s.text)))
                .filter(|s| !s.is_empty());
            episode.mime_type = link.attr("type").map(str::to_string);
            episode.size_bytes = link.attr("length").and_then(|l| l.parse().ok());
            episode.audio_url = audio_url;
            episode.published_at = entry
                .child_local("published")
                .or_else(|| entry.child_local("updated"))
                .and_then(|d| parse_date_ms(&d.text));
            episode.duration_ms = entry
                .text_of("itunes:duration")
                .and_then(|d| parse_duration_ms(&d))
                .unwrap_or(0);
            episode.link = entry
                .children
                .iter()
                .filter(|c| c.local() == "link")
                .find(|l| l.attr("rel").is_none_or(|r| r == "alternate"))
                .and_then(|l| l.attr("href"))
                .and_then(|u| resolve_url(base, u));
            if episode.title.is_empty() {
                episode.title = lekis_types::tr!("未命名单集", "Untitled Episode");
            }
            Some(episode)
        })
        .collect();
    ParsedFeed {
        podcast,
        episodes,
        chapters: std::collections::HashMap::new(),
        chapters_urls: std::collections::HashMap::new(),
    }
}

fn is_audio_or_video(mime: Option<&str>) -> bool {
    match mime {
        None => true,
        Some(m) => {
            let m = m.trim().to_ascii_lowercase();
            m.is_empty()
                || m.starts_with("audio/")
                || m.starts_with("video/")
                || m == "application/octet-stream"
                || m == "application/ogg"
                || m == "application/x-mpegurl"
        }
    }
}
