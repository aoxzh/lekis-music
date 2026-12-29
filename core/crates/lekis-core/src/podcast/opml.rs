//! 播客 OPML 2.0 订阅导入与导出。

use super::feed::{parse_xml, Node};
use super::util::{host_of, normalize_feed_input};
use super::OpmlEntry;
use lekis_types::{LekisError, Podcast, Result};

// ---------------------------------------------------------------------------
// OPML
// ---------------------------------------------------------------------------

/// 解析 OPML：递归收集所有带 `xmlUrl` 的 `<outline>`（文件夹会被展开）。
pub fn parse_opml(text: &str) -> Result<Vec<OpmlEntry>> {
    let root = parse_xml(text)?;
    if !root.local().eq_ignore_ascii_case("opml") {
        return Err(LekisError::invalid("not an OPML document"));
    }
    let mut out = Vec::new();
    let mut seen = std::collections::HashSet::new();
    fn walk(node: &Node, out: &mut Vec<OpmlEntry>, seen: &mut std::collections::HashSet<String>) {
        for child in &node.children {
            if child.local().eq_ignore_ascii_case("outline") {
                if let Some(feed) = child
                    .attr("xmlUrl")
                    .or_else(|| child.attr("url"))
                    .and_then(|u| normalize_feed_input(u).ok())
                {
                    if seen.insert(feed.clone()) {
                        let title = child
                            .attr("text")
                            .or_else(|| child.attr("title"))
                            .map(str::to_string)
                            .unwrap_or_else(|| host_of(&feed));
                        out.push(OpmlEntry {
                            title,
                            feed_url: feed,
                        });
                    }
                }
            }
            walk(child, out, seen);
        }
    }
    walk(&root, &mut out, &mut seen);
    Ok(out)
}

/// 导出 OPML 2.0。
pub fn export_opml(podcasts: &[Podcast]) -> String {
    let mut out = String::from(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head>\n    <title>Lekis Podcasts</title>\n  </head>\n  <body>\n",
    );
    for p in podcasts {
        out.push_str(&format!(
            "    <outline type=\"rss\" text=\"{t}\" title=\"{t}\" xmlUrl=\"{u}\"",
            t = xml_escape(&p.title),
            u = xml_escape(&p.feed_url)
        ));
        if let Some(link) = &p.link {
            out.push_str(&format!(" htmlUrl=\"{}\"", xml_escape(link)));
        }
        out.push_str(" />\n");
    }
    out.push_str("  </body>\n</opml>\n");
    out
}

fn xml_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            c if (c as u32) < 0x20 && c != '\t' && c != '\n' && c != '\r' => {}
            c => out.push(c),
        }
    }
    out
}
