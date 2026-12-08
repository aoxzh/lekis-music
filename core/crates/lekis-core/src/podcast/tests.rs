use super::*;

const RSS: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"
 xmlns:content="http://purl.org/rss/1.0/modules/content/"
 xmlns:atom="http://www.w3.org/2005/Atom"
 xmlns:podcast="https://podcastindex.org/namespace/1.0">
  <channel>
<title>测试播客 &amp; 朋友</title>
<atom:link href="https://example.com/feed.xml" rel="self" type="application/rss+xml"/>
<link>https://example.com/</link>
<language>zh-cn</language>
<itunes:author>某某电台</itunes:author>
<description><![CDATA[<p>一档<b>关于</b>技术的节目。</p><p>第二段</p>]]></description>
<itunes:image href="https://example.com/cover.jpg"/>
<itunes:category text="Technology"><itunes:category text="Tech News"/></itunes:category>
<item>
  <title>第 1 期：开始</title>
  <guid isPermaLink="false">ep-1</guid>
  <pubDate>Tue, 10 Jun 2025 04:00:00 +0800</pubDate>
  <enclosure url="https://cdn.example.com/1.mp3" length="12345" type="audio/mpeg"/>
  <itunes:duration>01:02:03</itunes:duration>
  <itunes:episode>1</itunes:episode>
  <description>简介 &lt;b&gt;粗体&lt;/b&gt; &#x4F60;好</description>
</item>
<item>
  <title>第 2 期</title>
  <pubDate>Wed, 11 Jun 2025 04:00:00 GMT</pubDate>
  <enclosure url="/media/2.m4a" type="audio/x-m4a"/>
  <itunes:duration>754</itunes:duration>
  <itunes:image href="https://example.com/2.jpg"/>
  <content:encoded><![CDATA[<p>只有 content</p>]]></content:encoded>
</item>
<item>
  <title>没有音频的公告</title>
  <guid>notice</guid>
</item>
  </channel>
</rss>"#;

#[test]
fn parses_rss_with_itunes_tags() {
    let feed = parse_feed(RSS, "https://example.com/feed.xml").unwrap();
    let p = &feed.podcast;
    assert_eq!(p.title, "测试播客 & 朋友");
    assert_eq!(p.author.as_deref(), Some("某某电台"));
    assert_eq!(
        p.description.as_deref(),
        Some("一档关于技术的节目。\n\n第二段")
    );
    assert_eq!(
        p.artwork_url.as_deref(),
        Some("https://example.com/cover.jpg")
    );
    assert_eq!(p.link.as_deref(), Some("https://example.com/"));
    assert_eq!(p.categories, vec!["Technology", "Tech News"]);
    assert_eq!(p.language.as_deref(), Some("zh-cn"));
    assert_eq!(feed.episodes.len(), 2);

    // 新的在前。
    let e2 = &feed.episodes[0];
    assert_eq!(e2.title, "第 2 期");
    assert_eq!(e2.audio_url, "https://example.com/media/2.m4a");
    assert_eq!(e2.guid, "https://example.com/media/2.m4a");
    assert_eq!(e2.duration_ms, 754_000);
    assert_eq!(e2.artwork_url.as_deref(), Some("https://example.com/2.jpg"));
    assert_eq!(e2.description.as_deref(), Some("只有 content"));
    assert_eq!(e2.published_at, Some(1_749_614_400_000));

    let e1 = &feed.episodes[1];
    assert_eq!(e1.guid, "ep-1");
    assert_eq!(e1.size_bytes, Some(12345));
    assert_eq!(e1.mime_type.as_deref(), Some("audio/mpeg"));
    assert_eq!(e1.duration_ms, 3_723_000);
    assert_eq!(e1.episode_no, Some(1));
    assert_eq!(e1.description.as_deref(), Some("简介 粗体 你好"));
    // 2025-06-10 04:00 +08:00 = 2025-06-09 20:00 UTC
    assert_eq!(e1.published_at, Some(1_749_499_200_000));
    assert_eq!(p.latest_published_at, Some(1_749_614_400_000));
}

#[test]
fn parses_atom_enclosures() {
    let atom = r#"<feed xmlns="http://www.w3.org/2005/Atom" xml:lang="en">
      <title>Atom Cast</title>
      <author><name>Alice</name></author>
      <logo>https://example.org/logo.png</logo>
      <entry>
        <id>urn:1</id><title>Hello</title>
        <published>2024-01-02T03:04:05Z</published>
        <link rel="alternate" href="https://example.org/1"/>
        <link rel="enclosure" href="https://example.org/1.ogg" type="audio/ogg" length="10"/>
        <summary>Sum</summary>
      </entry>
      <entry><id>urn:2</id><title>No audio</title></entry>
    </feed>"#;
    let feed = parse_feed(atom, "https://example.org/atom").unwrap();
    assert_eq!(feed.podcast.title, "Atom Cast");
    assert_eq!(feed.podcast.author.as_deref(), Some("Alice"));
    assert_eq!(feed.episodes.len(), 1);
    assert_eq!(feed.episodes[0].audio_url, "https://example.org/1.ogg");
    assert_eq!(feed.episodes[0].published_at, Some(1_704_164_645_000));
    assert_eq!(
        feed.episodes[0].link.as_deref(),
        Some("https://example.org/1")
    );
}

#[test]
fn rejects_html_and_garbage() {
    assert!(parse_feed("<html><body>hi</body></html>", "https://e.com/").is_err());
    assert!(parse_feed("not xml at all", "https://e.com/").is_err());
    assert!(parse_feed(RSS, "file:///etc/passwd").is_err());
}

#[test]
fn parses_itunes_search_json() {
    let json = r#"{"resultCount":3,"results":[
      {"wrapperType":"track","kind":"podcast","collectionId":1166949390,"trackId":1166949390,
       "artistName":"日谈公园","collectionName":"日谈公园",
       "feedUrl":"http://www.ximalaya.com/album/5574153.xml",
       "artworkUrl100":"https://is1-ssl.mzstatic.com/a/100x100bb.jpg",
       "artworkUrl600":"https://is1-ssl.mzstatic.com/a/600x600bb.jpg",
       "primaryGenreName":"表演艺术","trackCount":870},
      {"kind":"podcast","collectionId":1166949390,"collectionName":"dup"},
      {"kind":"podcast","collectionId":2,"collectionName":"  ","feedUrl":"https://x"}
    ]}"#;
    let items = parse_itunes_results(json).unwrap();
    assert_eq!(items.len(), 1);
    let p = &items[0];
    assert_eq!(p.itunes_id, Some(1166949390));
    assert_eq!(p.title, "日谈公园");
    assert_eq!(
        p.feed_url.as_deref(),
        Some("http://www.ximalaya.com/album/5574153.xml")
    );
    assert_eq!(
        p.artwork_url.as_deref(),
        Some("https://is1-ssl.mzstatic.com/a/600x600bb.jpg")
    );
    assert_eq!(p.genre.as_deref(), Some("表演艺术"));
    assert_eq!(p.episode_count, Some(870));
    assert!(parse_itunes_results("<html>").is_err());
}

#[test]
fn parses_itunes_top_chart_json() {
    let json = r#"{"feed":{"entry":[
      {"im:name":{"label":"声动早咖啡"},
       "im:image":[{"label":"https://is1-ssl.mzstatic.com/x/55x55bb.png"},
                   {"label":"https://is1-ssl.mzstatic.com/x/170x170bb.png"}],
       "id":{"label":"https://podcasts.apple.com/cn/podcast/id1573189055?uo=2",
             "attributes":{"im:id":"1573189055"}},
       "im:artist":{"label":"声动活泼"},
       "category":{"attributes":{"im:id":"1493","label":"创业"}}}
    ]}}"#;
    let items = parse_itunes_top(json).unwrap();
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].itunes_id, Some(1573189055));
    assert_eq!(items[0].title, "声动早咖啡");
    assert_eq!(items[0].author.as_deref(), Some("声动活泼"));
    assert_eq!(items[0].genre.as_deref(), Some("创业"));
    assert_eq!(
        items[0].artwork_url.as_deref(),
        Some("https://is1-ssl.mzstatic.com/x/600x600bb.png")
    );
    // 单条时 entry 是对象。
    let single =
        r#"{"feed":{"entry":{"im:name":{"label":"One"},"id":{"attributes":{"im:id":"5"}}}}}"#;
    assert_eq!(parse_itunes_top(single).unwrap()[0].itunes_id, Some(5));
    assert!(parse_itunes_top(r#"{"feed":{}}"#).unwrap().is_empty());
}

#[test]
fn opml_roundtrip() {
    let opml = r#"<?xml version="1.0"?>
      <opml version="1.0"><head><title>x</title></head><body>
        <outline text="Folder">
          <outline type="rss" text="A &amp; B" xmlUrl="https://a.example/feed"/>
          <outline type="rss" title="C" xmlUrl="feed://c.example/rss"/>
        </outline>
        <outline type="rss" text="dup" xmlUrl="https://a.example/feed"/>
        <outline type="rss" text="bad" xmlUrl="javascript:alert(1)"/>
      </body></opml>"#;
    let entries = parse_opml(opml).unwrap();
    assert_eq!(
        entries,
        vec![
            OpmlEntry {
                title: "A & B".into(),
                feed_url: "https://a.example/feed".into()
            },
            OpmlEntry {
                title: "C".into(),
                feed_url: "https://c.example/rss".into()
            },
        ]
    );
    let mut p = empty_podcast("https://a.example/feed?x=1&y=2");
    p.title = "A & \"B\"".into();
    let out = export_opml(&[p]);
    let back = parse_opml(&out).unwrap();
    assert_eq!(back[0].title, "A & \"B\"");
    assert_eq!(back[0].feed_url, "https://a.example/feed?x=1&y=2");
    assert!(parse_opml("<rss/>").is_err());
}

#[test]
fn durations_and_dates() {
    assert_eq!(parse_duration_ms("1:02:03"), Some(3_723_000));
    assert_eq!(parse_duration_ms("62:03"), Some(3_723_000));
    assert_eq!(parse_duration_ms("3723"), Some(3_723_000));
    assert_eq!(parse_duration_ms("12.5"), Some(12_500));
    assert_eq!(parse_duration_ms("abc"), None);
    assert_eq!(parse_date_ms("Thu, 01 Jan 1970 00:00:00 GMT"), Some(0));
    assert_eq!(parse_date_ms("1 Jan 1970 01:00:00 +0100"), Some(0));
    assert_eq!(
        parse_date_ms("Thu, 1 Jan 1970 00:00 EST"),
        Some(5 * 3600 * 1000)
    );
    assert_eq!(parse_date_ms("1970-01-01T08:00:00+08:00"), Some(0));
    assert_eq!(parse_date_ms("1970-01-02"), Some(86_400_000));
    assert_eq!(parse_date_ms("garbage"), None);
    assert_eq!(format_date(1_749_614_400_000), "2025-06-11");
}

#[test]
fn feed_input_and_apple_links() {
    assert_eq!(
        normalize_feed_input("feed://example.com/rss").unwrap(),
        "https://example.com/rss"
    );
    assert_eq!(
        normalize_feed_input("example.com/rss").unwrap(),
        "https://example.com/rss"
    );
    assert!(normalize_feed_input("ftp://example.com/rss").is_err());
    assert_eq!(
        apple_podcast_id("https://podcasts.apple.com/cn/podcast/%E6%97%A5/id1166949390?uo=4"),
        Some(1166949390)
    );
    assert_eq!(apple_podcast_id("https://example.com/id123"), None);
}

#[test]
fn finished_threshold() {
    assert!(!is_finished(0, 0));
    assert!(!is_finished(60_000, 3_600_000));
    assert!(is_finished(3_590_000, 3_600_000));
    assert!(is_finished(99_000, 100_000));
}

#[test]
fn synthetic_ids_route_to_episode() {
    let mut e = empty_episode();
    e.id = PodcastEpisodeId(3);
    e.title = "T".into();
    e.podcast_title = "P".into();
    let t = episode_track(&e);
    assert_eq!(
        PodcastEpisodeId::from_track_id(t.id),
        Some(PodcastEpisodeId(3))
    );
    assert_eq!(episode_track_row(&e).artist_line, "P");
}

/// 手动验证真实 RSS：`LEKIS_PODCAST_FEED_FILE=feed.xml cargo test -p lekis-core real_feed_file -- --ignored --nocapture`。
#[test]
#[ignore]
fn real_feed_file() {
    let path = std::env::var("LEKIS_PODCAST_FEED_FILE").expect("LEKIS_PODCAST_FEED_FILE");
    let xml = std::fs::read_to_string(path).unwrap();
    let started = std::time::Instant::now();
    let feed = parse_feed(&xml, "https://example.com/feed.xml").unwrap();
    println!(
        "{} by {:?}: {} episodes in {:?}",
        feed.podcast.title,
        feed.podcast.author,
        feed.episodes.len(),
        started.elapsed()
    );
    for e in feed.episodes.iter().take(3) {
        println!(
            "  {} | {:?} | {} ms | {}",
            e.title,
            e.published_at.map(format_date),
            e.duration_ms,
            e.audio_url
        );
    }
    assert!(!feed.episodes.is_empty());
}

#[tokio::test]
async fn client_parses_mock_directory_and_feed() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        for _ in 0..2 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).await.unwrap();
            let req = String::from_utf8_lossy(&buf[..n]).to_string();
            let body = if req.starts_with("GET /search") {
                assert!(req.contains("media=podcast"));
                assert!(req.contains("country=cn"));
                format!(
                    r#"{{"results":[{{"kind":"podcast","collectionId":9,"collectionName":"Mock","feedUrl":"http://{addr}/feed.xml"}}]}}"#
                )
            } else {
                RSS.to_string()
            };
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            stream.write_all(resp.as_bytes()).await.unwrap();
            let _ = stream.shutdown().await;
        }
    });
    let client = PodcastClient::with_base(format!("http://{addr}")).unwrap();
    let found = client.search("mock", "CN", 10).await.unwrap();
    assert_eq!(found.len(), 1);
    let feed = client
        .fetch_feed(found[0].feed_url.as_deref().unwrap())
        .await
        .unwrap();
    assert_eq!(feed.episodes.len(), 2);
}
