//! 跨音源安全自动合并与全簇冲突校验（SRC-13 / Issue #31）。

use super::{is_split_blocked, UnifiedAutoMergeStats};
use crate::db::DbResultExt;
use crate::normalize::norm_key;
use crate::Library;
use lekis_types::filename_meta::parse_path_numbers;
use lekis_types::{Result, SourceId, TrackId};
use std::collections::{BTreeMap, HashMap, HashSet};

#[derive(Clone)]
pub(super) struct MergeClusterNode {
    pub(super) id: TrackId,
    pub(super) uid: String,
    pub(super) title_norm: String,
    pub(super) artist_norm: String,
    pub(super) album_norm: String,
    pub(super) eff_slot: Option<(u32, u32)>,
    pub(super) digit_tokens: Vec<String>,
    pub(super) version_tag: &'static str,
    pub(super) duration_ms: i64,
    pub(super) mbid: Option<String>,
    pub(super) max_quality: i64,
    pub(super) sources: HashSet<SourceId>,
}

impl Library {
    /// 按已识别的候选匹配边（例如声学指纹命中对）执行安全跨源自动合并。
    ///
    /// 与 [`Self::auto_merge_cross_source_tracks`] 共享同一套整簇冲突校验逻辑：
    /// 校验整个候选集合的 `mbid_recording` 冲突、版本词隔离、同专辑/空专辑曲号槽位冲突、
    /// 数字序号差异与用户手动拆分记录（`unified_split_pair`），无 MBID 曲目不会把多个互斥录音
    /// 或同源不同曲号曲目桥接合并成同一首。
    pub async fn auto_merge_matching_track_pairs(
        &self,
        pairs: Vec<(TrackId, TrackId)>,
    ) -> Result<UnifiedAutoMergeStats> {
        if pairs.is_empty() {
            return Ok(UnifiedAutoMergeStats::default());
        }
        let (nodes, split_pairs) = self.load_merge_cluster_nodes(false).await?;
        if nodes.len() < 2 {
            return Ok(UnifiedAutoMergeStats::default());
        }
        let index_by_id: HashMap<TrackId, usize> = nodes
            .iter()
            .enumerate()
            .map(|(idx, n)| (n.id, idx))
            .collect();

        let mut edges: Vec<(usize, usize)> = Vec::new();
        for (a, b) in pairs {
            if a == b {
                continue;
            }
            let (Some(&ia), Some(&ib)) = (index_by_id.get(&a), index_by_id.get(&b)) else {
                continue;
            };
            if has_distinct_sources(&nodes[ia].sources, &nodes[ib].sources) {
                edges.push((ia, ib));
            }
        }
        if edges.is_empty() {
            return Ok(UnifiedAutoMergeStats::default());
        }

        let clusters = resolve_safe_merge_clusters(&nodes, &edges, &split_pairs);
        self.apply_merge_clusters(&nodes, clusters).await
    }

    async fn load_merge_cluster_nodes(
        &self,
        positive_duration_only: bool,
    ) -> Result<(Vec<MergeClusterNode>, HashSet<(String, String)>)> {
        self.read(move |c| {
            let mut pairs = HashSet::new();
            {
                let mut stmt = c
                    .prepare_cached("SELECT uid_a, uid_b FROM unified_split_pair")
                    .db()?;
                let rows = stmt
                    .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
                    .db()?;
                for row in rows {
                    pairs.insert(row.db()?);
                }
            }

            let mut source_map: HashMap<i64, (HashSet<SourceId>, i64, Vec<String>)> =
                HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT tf.track_id, tf.source_id, tf.quality_score, COALESCE(f.path, '')
                           FROM track_file tf
                      LEFT JOIN file f ON f.id = tf.file_id
                       ORDER BY tf.quality_score DESC, tf.file_id ASC",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            SourceId(r.get(1)?),
                            r.get::<_, i64>(2)?,
                            r.get::<_, String>(3)?,
                        ))
                    })
                    .db()?;
                for row in rows {
                    let (tid, sid, q, path) = row.db()?;
                    let entry = source_map
                        .entry(tid)
                        .or_insert_with(|| (HashSet::new(), i64::MIN, Vec::new()));
                    entry.0.insert(sid);
                    entry.1 = entry.1.max(q);
                    if !path.is_empty() {
                        entry.2.push(path);
                    }
                }
            }

            let sql = if positive_duration_only {
                "SELECT t.id, t.uid, t.title, t.artist_line, COALESCE(a.title, ''),
                        t.track_no, t.disc_no, t.duration_ms, t.mbid_recording
                   FROM track t
              LEFT JOIN album a ON a.id = t.album_id
                  WHERE t.duration_ms > 0"
            } else {
                "SELECT t.id, t.uid, t.title, t.artist_line, COALESCE(a.title, ''),
                        t.track_no, t.disc_no, t.duration_ms, t.mbid_recording
                   FROM track t
              LEFT JOIN album a ON a.id = t.album_id"
            };
            let mut stmt = c.prepare_cached(sql).db()?;
            let rows = stmt
                .query_map([], |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, String>(4)?,
                        r.get::<_, Option<u32>>(5)?,
                        r.get::<_, Option<u32>>(6)?,
                        r.get::<_, i64>(7)?,
                        r.get::<_, Option<String>>(8)?,
                    ))
                })
                .db()?;

            let mut out = Vec::new();
            for row in rows {
                let (id, uid, title, artist, album, track_no, disc_no, duration_ms, mbid) =
                    row.db()?;
                let Some((sources, max_quality, paths)) = source_map.remove(&id) else {
                    continue;
                };
                if sources.is_empty() {
                    continue;
                }
                let title_norm = norm_key(&title);
                let eff_slot = effective_slot(disc_no, track_no, &paths);
                out.push(MergeClusterNode {
                    id: TrackId(id),
                    uid,
                    version_tag: extract_version_tag(&title),
                    digit_tokens: extract_digit_tokens(&title_norm),
                    title_norm,
                    artist_norm: norm_key(&artist),
                    album_norm: norm_key(&album),
                    eff_slot,
                    duration_ms,
                    mbid: mbid
                        .map(|s| s.trim().to_ascii_lowercase())
                        .filter(|s| !s.is_empty()),
                    max_quality,
                    sources,
                });
            }
            Ok((out, pairs))
        })
        .await
    }

    async fn apply_merge_clusters(
        &self,
        nodes: &[MergeClusterNode],
        clusters: Vec<Vec<usize>>,
    ) -> Result<UnifiedAutoMergeStats> {
        let mut stats = UnifiedAutoMergeStats::default();
        for indices in clusters {
            if indices.len() < 2 {
                continue;
            }
            // 保留音质最高（其次 ID 最小）的那一条。
            let Some(&keep_idx) = indices
                .iter()
                .max_by_key(|&&idx| (nodes[idx].max_quality, std::cmp::Reverse(nodes[idx].id.0)))
            else {
                continue;
            };
            let keep_id = nodes[keep_idx].id;
            let absorb: Vec<TrackId> = indices
                .iter()
                .filter(|&&idx| idx != keep_idx)
                .map(|&idx| nodes[idx].id)
                .collect();
            if absorb.is_empty() {
                continue;
            }
            let merged = self.merge_tracks(keep_id, absorb).await?;
            if merged > 0 {
                stats.groups += 1;
                stats.merged_tracks += merged;
            }
        }
        Ok(stats)
    }

    /// 跨音源自动合并同一首歌（SRC-13）：
    ///
    /// 扫描入库时完全一致的 `(artist, title, album, duration)` 已经自动归并；
    /// 本方法进一步处理跨音源常见的细微差异：
    /// - 相同 `mbid_recording`；
    /// - 时长相差 ≤ 3 秒，且规范化标题相似度 ≥ 0.92、规范化艺人相似度 ≥ 0.88（`strsim::jaro_winkler`），
    ///   同时在整个候选聚类上校验 `mbid_recording` 冲突、版本词隔离（Live / Remix / Instrumental /
    ///   Acoustic / Demo / Acapella）、同专辑/空专辑有效曲号与碟号槽位冲突、嵌入数字序号差异
    ///   以及用户手动拆分记录（`unified_split_pair`）；
    /// - 当无 MBID 曲目同时匹配多个互斥录音（或已手动拆分的曲目）时，绝不将其桥接合并，留待用户确认；
    /// - 仅合并来自**不同音源**的重复曲目，同音源内的重复文件保留给「资料库检查」供用户决策。
    pub async fn auto_merge_cross_source_tracks(&self) -> Result<UnifiedAutoMergeStats> {
        let (mut sorted, split_pairs) = self.load_merge_cluster_nodes(true).await?;

        if sorted.len() < 2 {
            return Ok(UnifiedAutoMergeStats::default());
        }

        // 先按时长排序，用双指针滑动窗口（≤ 3000ms）把比较复杂度从 O(N²) 降到近似 O(N)。
        sorted.sort_by_key(|c| (c.duration_ms, c.id.0));
        let n = sorted.len();
        let mut edges: Vec<(usize, usize)> = Vec::new();

        // 1) 同 MBID 跨源建立候选匹配边（全对全，确保与输入顺序无关）。
        let mut by_mbid: HashMap<&str, Vec<usize>> = HashMap::new();
        for (i, c) in sorted.iter().enumerate() {
            if let Some(m) = c.mbid.as_deref() {
                by_mbid.entry(m).or_default().push(i);
            }
        }
        for group in by_mbid.values() {
            for (pos, &i) in group.iter().enumerate() {
                for &j in &group[(pos + 1)..] {
                    if !nodes_conflict(&sorted[i], &sorted[j], &split_pairs)
                        && has_distinct_sources(&sorted[i].sources, &sorted[j].sources)
                    {
                        edges.push((i, j));
                    }
                }
            }
        }

        // 2) 3 秒时长窗口内做模糊标题 + 艺人相似度匹配。
        for i in 0..n {
            if sorted[i].title_norm.is_empty() || sorted[i].artist_norm.is_empty() {
                continue;
            }
            for j in (i + 1)..n {
                if sorted[j].duration_ms - sorted[i].duration_ms > 3_000 {
                    break;
                }
                let a = &sorted[i];
                let b = &sorted[j];
                if !has_distinct_sources(&a.sources, &b.sources) {
                    continue;
                }
                if nodes_conflict(a, b, &split_pairs) {
                    continue;
                }
                if b.title_norm.is_empty() || b.artist_norm.is_empty() {
                    continue;
                }
                let title_sim = strsim::jaro_winkler(&a.title_norm, &b.title_norm);
                if title_sim < 0.92 {
                    continue;
                }
                let artist_sim = strsim::jaro_winkler(&a.artist_norm, &b.artist_norm);
                if artist_sim < 0.88 {
                    continue;
                }
                edges.push((i, j));
            }
        }

        let clusters = resolve_safe_merge_clusters(&sorted, &edges, &split_pairs);
        self.apply_merge_clusters(&sorted, clusters).await
    }
}

fn canonical_disc(disc_no: Option<u32>) -> u32 {
    disc_no.filter(|&d| d > 0).unwrap_or(1)
}

fn effective_slot(
    tag_disc: Option<u32>,
    tag_track: Option<u32>,
    paths: &[String],
) -> Option<(u32, u32)> {
    let path_slot = paths.iter().find_map(|p| parse_path_numbers(p));
    let track = tag_track.or_else(|| path_slot.map(|(_, t)| t))?;
    let disc = tag_disc
        .filter(|&d| d > 0)
        .or_else(|| path_slot.and_then(|(d, _)| d.filter(|&n| n > 0)));
    Some((canonical_disc(disc), track))
}

pub(super) fn extract_digit_tokens(text: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    let mut cur = String::new();
    for ch in text.chars() {
        if ch.is_ascii_digit() {
            cur.push(ch);
        } else if !cur.is_empty() {
            let trimmed = cur.trim_start_matches('0');
            tokens.push(if trimmed.is_empty() {
                "0".to_string()
            } else {
                trimmed.to_string()
            });
            cur.clear();
        }
    }
    if !cur.is_empty() {
        let trimmed = cur.trim_start_matches('0');
        tokens.push(if trimmed.is_empty() {
            "0".to_string()
        } else {
            trimmed.to_string()
        });
    }
    tokens
}

pub(super) fn nodes_conflict(
    a: &MergeClusterNode,
    b: &MergeClusterNode,
    split_pairs: &HashSet<(String, String)>,
) -> bool {
    if a.version_tag != b.version_tag {
        return true;
    }
    if let (Some(ma), Some(mb)) = (a.mbid.as_deref(), b.mbid.as_deref()) {
        if ma != mb {
            return true;
        }
    }
    if is_split_blocked(&a.uid, &b.uid, split_pairs) {
        return true;
    }
    let same_mbid = a.mbid.is_some() && a.mbid == b.mbid;
    if !same_mbid {
        if a.album_norm == b.album_norm {
            if let (Some(sa), Some(sb)) = (a.eff_slot, b.eff_slot) {
                if sa != sb {
                    return true;
                }
            }
        }
        if a.title_norm != b.title_norm && a.digit_tokens != b.digit_tokens {
            return true;
        }
    }
    false
}

fn cluster_is_conflict_free(
    indices: &[usize],
    nodes: &[MergeClusterNode],
    split_pairs: &HashSet<(String, String)>,
) -> bool {
    for (pos, &i) in indices.iter().enumerate() {
        for &j in &indices[(pos + 1)..] {
            if nodes_conflict(&nodes[i], &nodes[j], split_pairs) {
                return false;
            }
        }
    }
    true
}

fn cluster_has_multiple_sources(indices: &[usize], nodes: &[MergeClusterNode]) -> bool {
    let mut union: HashSet<SourceId> = HashSet::new();
    for &i in indices {
        union.extend(&nodes[i].sources);
        if union.len() >= 2 {
            return true;
        }
    }
    false
}

fn connected_components(node_indices: &[usize], edges: &[(usize, usize)]) -> Vec<Vec<usize>> {
    if node_indices.is_empty() {
        return Vec::new();
    }
    let pos_by_node: HashMap<usize, usize> = node_indices
        .iter()
        .enumerate()
        .map(|(pos, &idx)| (idx, pos))
        .collect();
    let m = node_indices.len();
    let mut parent: Vec<usize> = (0..m).collect();
    fn find(p: &mut [usize], mut x: usize) -> usize {
        while p[x] != x {
            p[x] = p[p[x]];
            x = p[x];
        }
        x
    }
    for &(u, v) in edges {
        let (Some(&pu), Some(&pv)) = (pos_by_node.get(&u), pos_by_node.get(&v)) else {
            continue;
        };
        let ru = find(&mut parent, pu);
        let rv = find(&mut parent, pv);
        if ru != rv {
            parent[rv] = ru;
        }
    }
    let mut groups: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
    for (pos, &idx) in node_indices.iter().enumerate() {
        let root = find(&mut parent, pos);
        groups.entry(root).or_default().push(idx);
    }
    groups.into_values().collect()
}

/// 根据候选匹配边解析安全可合并的曲目簇（与输入顺序无关）：
/// - 对整个连通分量做全对全冲突检查（`mbid_recording`、`version_tag`、`unified_split_pair`、
///   同专辑/空专辑曲号槽位冲突、数字序号差异）；
/// - 若整个连通分量无冲突且跨多个音源，则直接合并；
/// - 若分量存在冲突（例如无 MBID 曲目桥接了两个不同 MBID 录音，或第三方曲目桥接了一对手动拆分曲目），
///   则拒绝自动合并该分量中的无 MBID / 桥接曲目，仅允许同 MBID 内部且完全无冲突的跨源子簇合并。
pub(super) fn resolve_safe_merge_clusters(
    nodes: &[MergeClusterNode],
    edges: &[(usize, usize)],
    split_pairs: &HashSet<(String, String)>,
) -> Vec<Vec<usize>> {
    let valid_edges: Vec<(usize, usize)> = edges
        .iter()
        .copied()
        .filter(|&(u, v)| u != v && !nodes_conflict(&nodes[u], &nodes[v], split_pairs))
        .collect();
    if valid_edges.is_empty() {
        return Vec::new();
    }

    let all_indices: Vec<usize> = (0..nodes.len()).collect();
    let mut out: Vec<Vec<usize>> = Vec::new();

    for comp in connected_components(&all_indices, &valid_edges) {
        if comp.len() < 2 {
            continue;
        }
        if cluster_is_conflict_free(&comp, nodes, split_pairs) {
            if cluster_has_multiple_sources(&comp, nodes) {
                out.push(comp);
            }
            continue;
        }

        // 存在簇内冲突：不合并无 MBID 曲目（避免把其错误归入任意一方或充当桥接节点），
        // 仅在各自明确相同 MBID 的节点子集内重新求连通分量并再次全簇校验。
        let mut by_mbid: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for &idx in &comp {
            if let Some(m) = nodes[idx].mbid.as_deref() {
                by_mbid.entry(m).or_default().push(idx);
            }
        }
        for mbid_nodes in by_mbid.into_values() {
            if mbid_nodes.len() < 2 {
                continue;
            }
            for sub in connected_components(&mbid_nodes, &valid_edges) {
                if sub.len() >= 2
                    && cluster_is_conflict_free(&sub, nodes, split_pairs)
                    && cluster_has_multiple_sources(&sub, nodes)
                {
                    out.push(sub);
                }
            }
        }
    }

    out.sort_by_key(|c| {
        c.iter()
            .map(|&idx| nodes[idx].id.0)
            .min()
            .unwrap_or(i64::MAX)
    });
    out
}

fn has_distinct_sources(a: &HashSet<SourceId>, b: &HashSet<SourceId>) -> bool {
    a.iter().any(|s| !b.contains(s)) || b.iter().any(|s| !a.contains(s))
}

/// 提取会改变录音身份的版本关键词（避免把 Live / 伴奏 / Remix 和录音室版误合并）。
fn extract_version_tag(title: &str) -> &'static str {
    let lower = title.to_lowercase();
    for (kw, tag) in [
        ("live", "live"),
        ("现场", "live"),
        ("演唱會", "live"),
        ("演唱会", "live"),
        ("instrumental", "instrumental"),
        ("伴奏", "instrumental"),
        ("纯音乐", "instrumental"),
        ("off vocal", "instrumental"),
        ("remix", "remix"),
        ("acoustic", "acoustic"),
        ("unplugged", "acoustic"),
        ("acapella", "acapella"),
        ("a cappella", "acapella"),
        ("demo", "demo"),
    ] {
        if lower.contains(kw) {
            return tag;
        }
    }
    ""
}
