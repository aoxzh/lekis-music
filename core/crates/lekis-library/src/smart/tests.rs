use super::*;
use crate::db::test_util::temp_library;
use lekis_types::{AudioProps, ErrorCode, TrackQuery};
use rusqlite::params;
use std::collections::HashMap;

const FLAC_JSON: &str =
    r#"{"codec":"flac","sample_rate":44100,"bit_depth":16,"channels":2,"bitrate_kbps":1411}"#;
const MP3_JSON: &str =
    r#"{"codec":"mp3","sample_rate":44100,"bit_depth":null,"channels":2,"bitrate_kbps":320}"#;
const WAV_JSON: &str =
    r#"{"codec":"wav","sample_rate":96000,"bit_depth":24,"channels":2,"bitrate_kbps":null}"#;

/// 测试用曲目（builder 风格，写进数据库时展开成多张表）。
#[derive(Clone)]
struct Seed {
    uid: &'static str,
    title: &'static str,
    artist: &'static str,
    album: Option<(&'static str, i64)>,
    year: Option<i64>,
    duration_ms: i64,
    added_at: i64,
    loved: bool,
    rating: Option<i64>,
    play_count: i64,
    last_played: Option<i64>,
    genre: Option<&'static str>,
    audio: Option<(&'static str, i64)>,
}

fn seed(uid: &'static str, title: &'static str) -> Seed {
    Seed {
        uid,
        title,
        artist: "",
        album: None,
        year: None,
        duration_ms: 0,
        added_at: 0,
        loved: false,
        rating: None,
        play_count: 0,
        last_played: None,
        genre: None,
        audio: None,
    }
}

impl Seed {
    fn artist(mut self, artist: &'static str) -> Self {
        self.artist = artist;
        self
    }

    fn album(mut self, title: &'static str, year: i64) -> Self {
        self.album = Some((title, year));
        self
    }

    fn year(mut self, year: i64) -> Self {
        self.year = Some(year);
        self
    }

    fn duration(mut self, duration_ms: i64) -> Self {
        self.duration_ms = duration_ms;
        self
    }

    fn added(mut self, added_at: i64) -> Self {
        self.added_at = added_at;
        self
    }

    fn loved(mut self, loved: bool) -> Self {
        self.loved = loved;
        self
    }

    fn rating(mut self, rating: i64) -> Self {
        self.rating = Some(rating);
        self
    }

    fn plays(mut self, play_count: i64) -> Self {
        self.play_count = play_count;
        self
    }

    fn last_played(mut self, at: i64) -> Self {
        self.last_played = Some(at);
        self
    }

    fn genre(mut self, genre: &'static str) -> Self {
        self.genre = Some(genre);
        self
    }

    fn audio(mut self, audio_json: &'static str, quality_score: i64) -> Self {
        self.audio = Some((audio_json, quality_score));
        self
    }
}

/// 把种子数据写进临时库（曲目 / 专辑 / 流派 / 文件 / 用户数据）。
async fn seed_library(lib: &Library, seeds: Vec<Seed>) -> Result<()> {
    lib.write(move |c| {
        let tx = c.transaction().db()?;
        tx.execute(
            "INSERT INTO source (id, kind, name, addresses_json, root_path, options_json,
                                 enabled, priority, created_at)
             VALUES (1, 'local', 'Test', '[]', '', '{}', 1, 0, 0)",
            [],
        )
        .db()?;
        let mut albums: HashMap<&'static str, i64> = HashMap::new();
        let mut genres: HashMap<&'static str, i64> = HashMap::new();
        for (index, seed) in seeds.iter().enumerate() {
            let id = index as i64 + 1;
            let album_id = match seed.album {
                Some((title, year)) => {
                    let next = albums.len() as i64 + 1;
                    let album_id = *albums.entry(title).or_insert(next);
                    if album_id == next {
                        tx.execute(
                            "INSERT INTO album (id, title, title_norm, artist_line, year, created_at)
                             VALUES (?1, ?2, ?3, '', ?4, 0)",
                            params![album_id, title, title.to_lowercase(), year],
                        )
                        .db()?;
                    }
                    Some(album_id)
                }
                None => None,
            };
            tx.execute(
                "INSERT INTO track (id, uid, title, artist_line, album_id, year, duration_ms,
                                    created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8)",
                params![
                    id,
                    seed.uid,
                    seed.title,
                    seed.artist,
                    album_id,
                    seed.year,
                    seed.duration_ms,
                    seed.added_at,
                ],
            )
            .db()?;
            if let Some(name) = seed.genre {
                let next = genres.len() as i64 + 1;
                let genre_id = *genres.entry(name).or_insert(next);
                if genre_id == next {
                    tx.execute(
                        "INSERT INTO genre (id, name) VALUES (?1, ?2)",
                        params![genre_id, name],
                    )
                    .db()?;
                }
                tx.execute(
                    "INSERT INTO track_genre (track_id, genre_id) VALUES (?1, ?2)",
                    params![id, genre_id],
                )
                .db()?;
            }
            if let Some((audio_json, quality_score)) = seed.audio {
                // `track.quality_badge` 是入库时算好的冗余列，这里照真实流程生成。
                let badge = serde_json::from_str::<AudioProps>(audio_json)
                    .map(|audio| audio.quality_badge())
                    .ok();
                tx.execute(
                    "INSERT INTO file (id, source_id, path, size, mtime_ms, scan_state,
                                       audio_json, last_seen_at)
                     VALUES (?1, 1, ?2, 0, 0, 'tagged', ?3, 0)",
                    params![id, format!("track-{id}.flac"), audio_json],
                )
                .db()?;
                tx.execute(
                    "INSERT INTO track_file (track_id, file_id, source_id, external_id,
                                             quality_score)
                     VALUES (?1, ?1, 1, NULL, ?2)",
                    params![id, quality_score],
                )
                .db()?;
                tx.execute(
                    "UPDATE track SET quality_badge = ?2 WHERE id = ?1",
                    params![id, badge],
                )
                .db()?;
            }
            if seed.loved || seed.rating.is_some() || seed.play_count > 0
                || seed.last_played.is_some()
            {
                tx.execute(
                    "INSERT INTO user_state (track_uid, loved, rating, play_count, last_played)
                     VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![
                        seed.uid,
                        i64::from(seed.loved),
                        seed.rating,
                        seed.play_count,
                        seed.last_played,
                    ],
                )
                .db()?;
            }
        }
        tx.commit().db()
    })
    .await
}

/// 默认测试数据（6 首，覆盖流派 / 年份 / 编码 / 用户数据 / 通配符标题）。
fn fixture() -> Vec<Seed> {
    vec![
        seed("u-1", "Amazing Grace")
            .artist("A Band")
            .album("80s Album", 1985)
            .year(1985)
            .duration(200_000)
            .added(1_000)
            .loved(true)
            .rating(5)
            .plays(10)
            .last_played(50_000)
            .genre("Rock")
            .audio(FLAC_JSON, 100),
        seed("u-2", "Blue Notes")
            .artist("B Band")
            .album("80s Album", 1985)
            .year(1985)
            .duration(300_000)
            .added(2_000)
            .loved(true)
            .rating(2)
            .plays(1)
            .last_played(40_000)
            .genre("Jazz")
            .audio(MP3_JSON, 10),
        seed("u-3", "Crystal")
            .artist("C Band")
            .album("2000s Album", 2005)
            .year(2005)
            .duration(400_000)
            .added(3_000)
            .rating(5)
            .plays(20)
            .genre("古典")
            .audio(WAV_JSON, 90),
        seed("u-4", "100% Pure")
            .artist("D Band")
            .year(1990)
            .duration(100_000)
            .added(4_000),
        seed("u-5", "Under_score")
            .artist("E Band")
            .year(1995)
            .duration(150_000)
            .added(5_000),
        seed("u-6", "'; DROP TABLE track; --")
            .artist("F Band")
            .added(6_000),
    ]
}

fn rule(field: RuleField, op: RuleOp, value: RuleValue) -> RuleGroup {
    RuleGroup::Rule(Rule { field, op, value })
}

fn all(rules: Vec<RuleGroup>) -> RuleGroup {
    RuleGroup::All(rules)
}

fn any(rules: Vec<RuleGroup>) -> RuleGroup {
    RuleGroup::Any(rules)
}

fn not(inner: RuleGroup) -> RuleGroup {
    RuleGroup::Not(Box::new(inner))
}

fn text(value: &str) -> RuleValue {
    RuleValue::Text(value.to_string())
}

fn list(items: &[&str]) -> RuleValue {
    RuleValue::TextList(items.iter().map(|item| (*item).to_string()).collect())
}

fn rules(root: RuleGroup) -> SmartRules {
    SmartRules {
        root,
        limit: None,
        limit_percent: None,
        sort: None,
        sort_desc: false,
    }
}

/// 排序后的标题列表（默认排序键都一样，顺序取决于 id，测试里统一排序后比较）。
fn titles(rows: &[TrackRow]) -> Vec<String> {
    let mut titles = rows.iter().map(|row| row.title.clone()).collect::<Vec<_>>();
    titles.sort();
    titles
}

fn err_code<T>(result: Result<T>) -> Option<ErrorCode> {
    result.err().map(|error| error.code)
}

#[tokio::test]
async fn all_group_is_and() -> Result<()> {
    let lib = temp_library("smart-all")?;
    seed_library(&lib, fixture()).await?;
    let rules = rules(all(vec![
        rule(RuleField::Loved, RuleOp::Eq, RuleValue::Bool(true)),
        rule(RuleField::Rating, RuleOp::Ge, RuleValue::Number(5)),
    ]));
    let rows = lib.evaluate_smart_rules(&rules, 0, 50).await?;
    assert_eq!(titles(&rows), vec!["Amazing Grace"]);
    Ok(())
}

#[tokio::test]
async fn any_group_is_or() -> Result<()> {
    let lib = temp_library("smart-any")?;
    seed_library(&lib, fixture()).await?;
    let rules = rules(any(vec![
        rule(RuleField::Loved, RuleOp::Eq, RuleValue::Bool(true)),
        rule(RuleField::Rating, RuleOp::Ge, RuleValue::Number(5)),
    ]));
    let rows = lib.evaluate_smart_rules(&rules, 0, 50).await?;
    assert_eq!(
        titles(&rows),
        vec!["Amazing Grace", "Blue Notes", "Crystal"]
    );
    Ok(())
}

#[tokio::test]
async fn not_group_negates_including_missing_fields() -> Result<()> {
    let lib = temp_library("smart-not")?;
    seed_library(&lib, fixture()).await?;
    // 没有 user_state 行的曲目（u-3 ~ u-6 里的后三首）也应当匹配"没收藏"。
    let rules = rules(not(all(vec![rule(
        RuleField::Loved,
        RuleOp::Eq,
        RuleValue::Bool(true),
    )])));
    let rows = lib.evaluate_smart_rules(&rules, 0, 50).await?;
    assert_eq!(
        titles(&rows),
        vec![
            "'; DROP TABLE track; --",
            "100% Pure",
            "Crystal",
            "Under_score",
        ]
    );
    Ok(())
}

#[tokio::test]
async fn contains_escapes_like_wildcards() -> Result<()> {
    let lib = temp_library("smart-like")?;
    seed_library(&lib, fixture()).await?;

    // `%` 只当字面量：不能匹配到所有曲目。
    let percent = rules(rule(RuleField::Title, RuleOp::Contains, text("%")));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&percent, 0, 50).await?),
        vec!["100% Pure"]
    );

    // `_` 只当字面量。
    let underscore = rules(rule(RuleField::Title, RuleOp::Contains, text("_")));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&underscore, 0, 50).await?),
        vec!["Under_score"]
    );

    // 反斜杠 + 通配符组合也不会破坏 SQL。
    let mixed = rules(rule(RuleField::Title, RuleOp::Contains, text("\\% _")));
    assert!(lib.evaluate_smart_rules(&mixed, 0, 50).await?.is_empty());

    // not_contains 把缺字段的曲目也算进去（COALESCE(列, '')）。
    let not_percent = rules(rule(RuleField::Title, RuleOp::NotContains, text("%")));
    let rows = lib.evaluate_smart_rules(&not_percent, 0, 50).await?;
    assert_eq!(rows.len(), 5);
    assert!(!titles(&rows).contains(&"100% Pure".to_string()));
    Ok(())
}

#[tokio::test]
async fn between_filters_years() -> Result<()> {
    let lib = temp_library("smart-between")?;
    seed_library(&lib, fixture()).await?;
    let rules = rules(rule(
        RuleField::Year,
        RuleOp::Between,
        list(&["1985", "1990"]),
    ));
    let rows = lib.evaluate_smart_rules(&rules, 0, 50).await?;
    assert_eq!(
        titles(&rows),
        vec!["100% Pure", "Amazing Grace", "Blue Notes"]
    );
    Ok(())
}

#[tokio::test]
async fn codec_matches_lossless_and_names() -> Result<()> {
    let lib = temp_library("smart-codec")?;
    seed_library(&lib, fixture()).await?;

    let lossless = rules(rule(
        RuleField::Codec,
        RuleOp::Eq,
        RuleValue::Codec("lossless".into()),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&lossless, 0, 50).await?),
        vec!["Amazing Grace", "Crystal"]
    );

    let flac = rules(rule(
        RuleField::Codec,
        RuleOp::Eq,
        RuleValue::Codec("flac".into()),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&flac, 0, 50).await?),
        vec!["Amazing Grace"]
    );

    let lossy = rules(rule(
        RuleField::Codec,
        RuleOp::Eq,
        RuleValue::Codec("lossy".into()),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&lossy, 0, 50).await?),
        vec!["Blue Notes"]
    );

    // 码率 / 采样率直接来自 audio_json。
    let high_res = rules(rule(
        RuleField::SampleRate,
        RuleOp::Ge,
        RuleValue::Number(96_000),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&high_res, 0, 50).await?),
        vec!["Crystal"]
    );
    let high_bitrate = rules(rule(
        RuleField::BitrateKbps,
        RuleOp::Gt,
        RuleValue::Number(320),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&high_bitrate, 0, 50).await?),
        vec!["Amazing Grace"]
    );
    let cd_depth = rules(rule(RuleField::BitDepth, RuleOp::Eq, RuleValue::Number(24)));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&cd_depth, 0, 50).await?),
        vec!["Crystal"]
    );
    Ok(())
}

#[tokio::test]
async fn loved_rating_playcount_and_last_played() -> Result<()> {
    let lib = temp_library("smart-user-data")?;
    seed_library(&lib, fixture()).await?;

    let played = rules(rule(RuleField::PlayCount, RuleOp::Ge, RuleValue::Number(5)));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&played, 0, 50).await?),
        vec!["Amazing Grace", "Crystal"]
    );

    // 没评过分的曲目 rating 是 NULL，不参与 `ne` 比较。
    let not_top = rules(rule(RuleField::Rating, RuleOp::Ne, RuleValue::Number(5)));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&not_top, 0, 50).await?),
        vec!["Blue Notes"]
    );

    let recently_played = rules(rule(
        RuleField::LastPlayed,
        RuleOp::Ge,
        RuleValue::Number(45_000),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&recently_played, 0, 50).await?),
        vec!["Amazing Grace"]
    );

    let added = rules(rule(
        RuleField::AddedAt,
        RuleOp::Le,
        RuleValue::Number(2_000),
    ));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&added, 0, 50).await?),
        vec!["Amazing Grace", "Blue Notes"]
    );
    Ok(())
}

#[tokio::test]
async fn limit_and_sort_are_applied() -> Result<()> {
    let lib = temp_library("smart-limit-sort")?;
    seed_library(&lib, fixture()).await?;

    let mut top = rules(all(Vec::new()));
    top.sort = Some(TrackSort::MostPlayed);
    top.sort_desc = true;
    top.limit = Some(2);

    let rows = lib.evaluate_smart_rules(&top, 0, 50).await?;
    assert_eq!(
        rows.iter()
            .map(|row| row.title.as_str())
            .collect::<Vec<_>>(),
        vec!["Crystal", "Amazing Grace"]
    );

    // 第二页：规则 limit=2 时只能再翻到第 2 首。
    let page = lib.evaluate_smart_rules(&top, 1, 50).await?;
    assert_eq!(page.len(), 1);
    assert_eq!(page[0].title, "Amazing Grace");
    // 越过规则上限就是空页。
    assert!(lib.evaluate_smart_rules(&top, 2, 50).await?.is_empty());

    // 没有规则 limit 时按曲目名倒序。
    let mut by_title = rules(all(Vec::new()));
    by_title.sort_desc = true;
    assert_eq!(lib.evaluate_smart_rules(&by_title, 0, 50).await?.len(), 6);

    // 分页参数越界是 invalid。
    assert_eq!(
        err_code(lib.evaluate_smart_rules(&top, 0, 0).await),
        Some(ErrorCode::InvalidArgument)
    );
    assert_eq!(
        err_code(
            lib.evaluate_smart_rules(&top, 0, TrackQuery::MAX_LIMIT + 1)
                .await
        ),
        Some(ErrorCode::InvalidArgument)
    );
    Ok(())
}

#[tokio::test]
async fn in_and_not_in_on_genre() -> Result<()> {
    let lib = temp_library("smart-in")?;
    seed_library(&lib, fixture()).await?;

    let in_rules = rules(rule(RuleField::Genre, RuleOp::In, list(&["Rock", "Jazz"])));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&in_rules, 0, 50).await?),
        vec!["Amazing Grace", "Blue Notes"]
    );

    let contains = rules(rule(RuleField::Genre, RuleOp::Contains, text("古典")));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&contains, 0, 50).await?),
        vec!["Crystal"]
    );

    // 没有流派的曲目按空串处理，所以会出现在 not_in 的结果里。
    let not_in = rules(rule(
        RuleField::Genre,
        RuleOp::NotIn,
        list(&["Rock", "Jazz"]),
    ));
    let rows = lib.evaluate_smart_rules(&not_in, 0, 50).await?;
    assert_eq!(rows.len(), 4);
    assert!(titles(&rows).contains(&"Crystal".to_string()));

    // 空列表：in 匹配不到，not_in 匹配全部。
    let empty_in = rules(rule(RuleField::Genre, RuleOp::In, list(&[])));
    assert!(lib.evaluate_smart_rules(&empty_in, 0, 50).await?.is_empty());
    let empty_not_in = rules(rule(RuleField::Genre, RuleOp::NotIn, list(&[])));
    assert_eq!(
        lib.evaluate_smart_rules(&empty_not_in, 0, 50).await?.len(),
        6
    );
    Ok(())
}

#[tokio::test]
async fn invalid_json_reports_invalid_argument() -> Result<()> {
    // JSON 语法错误。
    assert_eq!(
        err_code(SmartRules::parse("{not json")),
        Some(ErrorCode::InvalidArgument)
    );
    // 未知规则类型。
    assert_eq!(
        err_code(SmartRules::parse(r#"{"root": {"kind": "nope"}}"#)),
        Some(ErrorCode::InvalidArgument)
    );
    // 未知字段名。
    assert_eq!(
        err_code(SmartRules::parse(
            r#"{"root": {"kind": "rule", "field": "vibe", "op": "eq", "value": {"number": 1}}}"#
        )),
        Some(ErrorCode::InvalidArgument)
    );
    // 未知操作符。
    assert_eq!(
        err_code(SmartRules::parse(
            r#"{"root": {"kind": "rule", "field": "title", "op": "smells_like", "value": {"text": "x"}}}"#
        )),
        Some(ErrorCode::InvalidArgument)
    );
    // 多余字段（拼错了不该被静默忽略）。
    assert_eq!(
        err_code(SmartRules::parse(
            r#"{"root": {"kind": "all", "rules": [], "rulez": []}}"#
        )),
        Some(ErrorCode::InvalidArgument)
    );
    // 值类型和字段不匹配。
    assert_eq!(
        err_code(SmartRules::parse(
            r#"{"root": {"kind": "rule", "field": "year", "op": "eq", "value": {"text": "1990"}}}"#
        )),
        Some(ErrorCode::InvalidArgument)
    );

    // 白名单外的字段：即使规则本身合法，也不允许生成 SQL。
    let lib = temp_library("smart-not-allowed")?;
    let allowed = AllowedColumns::standard().without(RuleField::Title);
    let rules = rules(rule(RuleField::Title, RuleOp::Contains, text("x")));
    assert_eq!(
        err_code(rules.to_sql(&allowed)),
        Some(ErrorCode::InvalidArgument)
    );
    assert!(rules.to_sql(&AllowedColumns::standard()).is_ok());
    let _ = &lib;
    Ok(())
}

#[tokio::test]
async fn validate_rejects_bad_rules() -> Result<()> {
    // limit 越界。
    let mut too_small = rules(all(Vec::new()));
    too_small.limit = Some(0);
    assert_eq!(
        err_code(too_small.validate()),
        Some(ErrorCode::InvalidArgument)
    );
    let mut too_big = rules(all(Vec::new()));
    too_big.limit = Some(MAX_RULES_LIMIT + 1);
    assert_eq!(
        err_code(too_big.validate()),
        Some(ErrorCode::InvalidArgument)
    );

    // between 只能用在数字字段、只能配数字。
    assert_eq!(
        err_code(rules(rule(RuleField::Title, RuleOp::Between, list(&["1", "2"]))).validate()),
        Some(ErrorCode::InvalidArgument)
    );
    assert_eq!(
        err_code(
            rules(rule(
                RuleField::Year,
                RuleOp::Between,
                RuleValue::Text("1990".into())
            ))
            .validate()
        ),
        Some(ErrorCode::InvalidArgument)
    );

    // contains 要文本。
    assert_eq!(
        err_code(
            rules(rule(
                RuleField::Title,
                RuleOp::Contains,
                RuleValue::Number(1)
            ))
            .validate()
        ),
        Some(ErrorCode::InvalidArgument)
    );

    // 文本过长。
    let long = "x".repeat(MAX_TEXT_LEN + 1);
    assert_eq!(
        err_code(rules(rule(RuleField::Title, RuleOp::Contains, text(&long))).validate()),
        Some(ErrorCode::InvalidArgument)
    );

    // 嵌套过深。
    let mut deep = rule(RuleField::Title, RuleOp::Contains, text("x"));
    for _ in 0..(MAX_DEPTH + 1) {
        deep = not(deep);
    }
    assert_eq!(
        err_code(rules(deep).validate()),
        Some(ErrorCode::InvalidArgument)
    );

    // 合法规则通过。
    assert!(rules(all(vec![rule(
        RuleField::Year,
        RuleOp::Between,
        list(&["1980", "1989"])
    )]))
    .validate()
    .is_ok());
    Ok(())
}

#[tokio::test]
async fn sql_injection_text_stays_literal() -> Result<()> {
    let lib = temp_library("smart-injection")?;
    seed_library(&lib, fixture()).await?;

    // 曲目标题本身就是注入串：只作为字面量匹配到它自己。
    let injected = "'; DROP TABLE track; --";
    let exact = rules(rule(RuleField::Title, RuleOp::Contains, text(injected)));
    let rows = lib.evaluate_smart_rules(&exact, 0, 50).await?;
    assert_eq!(titles(&rows), vec![injected]);

    let partial = rules(rule(RuleField::Title, RuleOp::Contains, text("DROP TABLE")));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&partial, 0, 50).await?),
        vec![injected]
    );

    // 常见的恒真注入串匹配不到任何曲目，也不会改变表结构。
    for payload in [
        "%' OR '1'='1",
        "') OR 1=1 --",
        "' UNION SELECT 1,2,3 --",
        "\\",
    ] {
        let rules = rules(all(vec![rule(
            RuleField::Title,
            RuleOp::Contains,
            text(payload),
        )]));
        assert!(
            lib.evaluate_smart_rules(&rules, 0, 50).await?.is_empty(),
            "注入串 {payload:?} 不应匹配任何曲目"
        );
    }

    // 表还在，行数没变。
    assert_eq!(lib.track_count().await?, 6);
    let artists = rules(rule(
        RuleField::Artist,
        RuleOp::Eq,
        text("F' OR '1'='1' --"),
    ));
    assert!(lib.evaluate_smart_rules(&artists, 0, 50).await?.is_empty());
    assert_eq!(lib.track_count().await?, 6);
    Ok(())
}

#[tokio::test]
async fn nsp_style_json_parses() -> Result<()> {
    // Navidrome 文档里的 "80's Top Songs"，sort 换成我们支持的 title。
    let json = r#"{
        "name": "80s Top Songs",
        "comment": "top rated from the 80s",
        "all": [
            {"any": [{"is": {"loved": true}}, {"gt": {"rating": 3}}]},
            {"inTheRange": {"year": [1981, 1990]}}
        ],
        "sort": "title",
        "order": "desc",
        "limit": 25
    }"#;
    let rules = SmartRules::parse(json)?;
    assert_eq!(rules.limit, Some(25));
    assert_eq!(rules.sort, Some(TrackSort::Title));
    assert!(rules.sort_desc);
    let expected = all(vec![
        any(vec![
            rule(RuleField::Loved, RuleOp::Eq, RuleValue::Bool(true)),
            rule(RuleField::Rating, RuleOp::Gt, RuleValue::Number(3)),
        ]),
        rule(RuleField::Year, RuleOp::Between, list(&["1981", "1990"])),
    ]);
    assert_eq!(rules.root, expected);

    // 解析出来的规则真的能求值。
    let lib = temp_library("smart-nsp")?;
    seed_library(&lib, fixture()).await?;
    let rows = lib.evaluate_smart_rules(&rules, 0, 50).await?;
    // u-4（"100% Pure"）年份落在区间里，但没有 user_state 行：vintage 1985 的两首之外
    // 它的 `rating` 是 NULL，`any` 组因此是 NULL，AND 之后不成立——字段缺失不算匹配。
    assert_eq!(titles(&rows), vec!["Amazing Grace", "Blue Notes"]);

    // 其它 `.nsp` 写法：not + in + 多个字段。
    let more = SmartRules::parse(
        r#"{"not": {"is": {"genre": "Rock"}}, "sort": "dateAdded", "order": "asc"}"#,
    )?;
    assert_eq!(more.sort, Some(TrackSort::RecentlyAdded));
    assert!(!more.sort_desc);
    let more_rows = lib.evaluate_smart_rules(&more, 0, 50).await?;
    assert_eq!(more_rows.len(), 5);

    let multi = SmartRules::parse(r#"{"all": [{"in": {"genre": ["Rock", "Jazz"]}}]}"#)?;
    assert!(matches!(multi.root, RuleGroup::All(_)));
    assert_eq!(lib.evaluate_smart_rules(&multi, 0, 50).await?.len(), 2);
    Ok(())
}

#[tokio::test]
async fn nsp_unsupported_parts_are_reported() -> Result<()> {
    // 未知的 `.nsp` 操作符。
    let err = SmartRules::parse(r#"{"all": [{"bogusOp": {"lastPlayed": 30}}]}"#)
        .err()
        .map(|error| error.message)
        .unwrap_or_default();
    assert!(err.contains("bogusOp"), "错误信息应当点名操作符: {err}");

    // 不支持的排序字段。
    let err = SmartRules::parse(r#"{"all": [], "sort": "random"}"#)
        .err()
        .map(|error| error.message)
        .unwrap_or_default();
    assert!(err.contains("random"), "错误信息应当点名排序: {err}");

    // 未知字段名。
    let err = SmartRules::parse(r#"{"all": [{"is": {"vibe": "chill"}}]}"#)
        .err()
        .map(|error| error.message)
        .unwrap_or_default();
    assert!(err.contains("vibe"), "错误信息应当点名字段: {err}");

    // 越界的 limitPercent 必须拒绝。
    assert_eq!(
        err_code(SmartRules::parse(r#"{"all": [], "limitPercent": 0}"#)),
        Some(ErrorCode::InvalidArgument)
    );
    assert_eq!(
        err_code(SmartRules::parse(r#"{"all": [], "limitPercent": 101}"#)),
        Some(ErrorCode::InvalidArgument)
    );
    // 空的规则组。
    assert_eq!(
        err_code(SmartRules::parse("{}")),
        Some(ErrorCode::InvalidArgument)
    );
    Ok(())
}

#[tokio::test]
async fn nsp_extended_operators_and_limit_percent_evaluate_accurately() -> Result<()> {
    let lib = temp_library("smart-nsp-extended")?;
    let now = now_ms();
    let day = 86_400_000i64;
    let jan_10_2024 = parse_iso_timestamp_ms("2024-01-10", false).expect("date");
    let jan_20_2024 = parse_iso_timestamp_ms("2024-01-20", false).expect("date");
    seed_library(
        &lib,
        vec![
            seed("u-a", "Alpha Song")
                .artist("Band One")
                .year(1985)
                .added(jan_10_2024)
                .last_played(now - 2 * day),
            seed("u-b", "Beta Mix")
                .artist("Band Two")
                .year(1995)
                .added(jan_20_2024)
                .last_played(now - 60 * day),
            seed("u-c", "Gamma Song")
                .artist("Band Three")
                .year(2005)
                .added(now - 5 * day), // 从未播放（last_played = NULL）
            seed("u-d", "Delta Outro")
                .artist("Band Four")
                .year(2015)
                .added(now - 40 * day)
                .last_played(now - 10 * day),
        ],
    )
    .await?;

    // startsWith & endsWith
    let sw = SmartRules::parse(r#"{"startsWith": {"title": "Alpha"}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&sw, 0, 50).await?),
        vec!["Alpha Song"]
    );
    let ew = SmartRules::parse(r#"{"endsWith": {"title": "Song"}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&ew, 0, 50).await?),
        vec!["Alpha Song", "Gamma Song"]
    );

    // inTheLast & notInTheLast
    let recent_played = SmartRules::parse(r#"{"inTheLast": {"lastPlayed": 15}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&recent_played, 0, 50).await?),
        vec!["Alpha Song", "Delta Outro"]
    );
    let stale_or_unplayed = SmartRules::parse(r#"{"notInTheLast": {"lastPlayed": 15}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&stale_or_unplayed, 0, 50).await?),
        vec!["Beta Mix", "Gamma Song"]
    );

    // before / earlierThan / after（支持 ISO 日期与年份）
    let before = SmartRules::parse(r#"{"before": {"dateAdded": "2024-01-15"}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&before, 0, 50).await?),
        vec!["Alpha Song"]
    );
    let earlier = SmartRules::parse(r#"{"earlierThan": {"year": 1995}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&earlier, 0, 50).await?),
        vec!["Alpha Song"]
    );
    let after = SmartRules::parse(r#"{"after": {"dateAdded": "2024-01-15"}}"#)?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&after, 0, 50).await?),
        vec!["Beta Mix", "Delta Outro", "Gamma Song"]
    );

    // inPlaylist & notInPlaylist（支持按歌单 ID、UID 或名称引用）
    let pl_id = lib.create_playlist("Favorites", None).await?;
    let pl = lib.get_playlist(pl_id).await?;
    lib.add_to_playlist(pl_id, lekis_types::TrackUid("u-a".into()), None, None)
        .await?;
    lib.add_to_playlist(pl_id, lekis_types::TrackUid("u-c".into()), None, None)
        .await?;
    let in_pl = SmartRules::parse(&format!(r#"{{"inPlaylist": {{"id": "{}"}}}}"#, pl.uid))?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&in_pl, 0, 50).await?),
        vec!["Alpha Song", "Gamma Song"]
    );
    let not_in_pl = SmartRules::parse(&format!(r#"{{"notInPlaylist": {{"id": {}}}}}"#, pl_id.0))?;
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&not_in_pl, 0, 50).await?),
        vec!["Beta Mix", "Delta Outro"]
    );

    // limitPercent：4 首的 50% = 2 首；25% = 1 首。
    let pct50 = SmartRules::parse(r#"{"all": [], "limitPercent": 50}"#)?;
    assert_eq!(pct50.limit_percent, Some(50));
    assert_eq!(lib.count_smart_rules(&pct50).await?, 2);
    assert_eq!(lib.evaluate_smart_rules(&pct50, 0, 50).await?.len(), 2);

    let pct25 = SmartRules::parse(r#"{"all": [], "limitPercent": 25}"#)?;
    assert_eq!(lib.count_smart_rules(&pct25).await?, 1);
    assert_eq!(lib.evaluate_smart_rules(&pct25, 0, 50).await?.len(), 1);
    Ok(())
}

#[tokio::test]
async fn rules_round_trip_through_json() -> Result<()> {
    let original = SmartRules {
        root: all(vec![
            rule(RuleField::Genre, RuleOp::In, list(&["Rock", "Jazz"])),
            not(rule(RuleField::Title, RuleOp::Contains, text("live 50%"))),
            any(vec![
                rule(RuleField::Loved, RuleOp::Eq, RuleValue::Bool(true)),
                rule(
                    RuleField::Codec,
                    RuleOp::Eq,
                    RuleValue::Codec("lossless".into()),
                ),
            ]),
        ]),
        limit: Some(120),
        limit_percent: Some(50),
        sort: Some(TrackSort::RecentlyAdded),
        sort_desc: true,
    };
    let json = original.to_json()?;
    assert!(
        json.contains("\"kind\":\"all\""),
        "序列化后应当带 kind: {json}"
    );
    assert_eq!(SmartRules::parse(&json)?, original);

    // 大小写 / 下划线不敏感的操作符名与字段名。
    let lenient = SmartRules::parse(
        r#"{"root": {"kind": "rule", "field": "DurationMS", "op": "GreaterThanOrEqual", "value": {"number": 1}}}"#,
    );
    assert_eq!(err_code(lenient), Some(ErrorCode::InvalidArgument));
    let ok = SmartRules::parse(
        r#"{"root": {"kind": "rule", "field": "Duration_MS", "op": "GE", "value": {"number": 1}}}"#,
    )?;
    assert_eq!(
        ok.root,
        rule(RuleField::DurationMs, RuleOp::Ge, RuleValue::Number(1))
    );
    Ok(())
}

#[tokio::test]
async fn set_and_clear_playlist_rules() -> Result<()> {
    let lib = temp_library("smart-playlist")?;
    seed_library(&lib, fixture()).await?;

    let id = lib.create_playlist("智能歌单", None).await?;
    assert_eq!(lib.get_playlist(id).await?.kind, PlaylistKind::Static);
    assert!(lib.playlist_rules(id).await?.is_none());

    let top_rated = rules(rule(RuleField::Rating, RuleOp::Ge, RuleValue::Number(5)));
    lib.set_playlist_rules(id, Some(&top_rated)).await?;
    assert_eq!(lib.get_playlist(id).await?.kind, PlaylistKind::Smart);
    assert_eq!(lib.playlist_rules(id).await?, Some(top_rated.clone()));

    let rows = lib.smart_playlist_tracks(id, 0, 50).await?;
    assert_eq!(titles(&rows), vec!["Amazing Grace", "Crystal"]);
    assert_eq!(lib.count_smart_rules(&top_rated).await?, 2);
    // 播放上下文也走规则求值，而不是空的 playlist_item。
    let context_ids = lib
        .context_track_ids(crate::TrackContext::Playlist(id))
        .await?;
    assert_eq!(context_ids.len(), 2);
    assert!(context_ids.iter().all(Option::is_some));

    // 改规则立刻生效（实时更新）。
    let by_codec = rules(rule(
        RuleField::Codec,
        RuleOp::Eq,
        RuleValue::Codec("mp3".into()),
    ));
    lib.set_playlist_rules(id, Some(&by_codec)).await?;
    assert_eq!(
        titles(&lib.smart_playlist_tracks(id, 0, 50).await?),
        vec!["Blue Notes"]
    );

    // 清除规则 → 退回普通歌单，求值报 invalid。
    lib.set_playlist_rules(id, None).await?;
    assert_eq!(lib.get_playlist(id).await?.kind, PlaylistKind::Static);
    assert!(lib.playlist_rules(id).await?.is_none());
    assert_eq!(
        err_code(lib.smart_playlist_tracks(id, 0, 50).await),
        Some(ErrorCode::InvalidArgument)
    );

    // 不存在的歌单：读写规则都是 not_found。
    let ghost = PlaylistId(9999);
    assert_eq!(
        err_code(lib.set_playlist_rules(ghost, Some(&top_rated)).await),
        Some(ErrorCode::NotFound)
    );
    assert_eq!(
        err_code(lib.playlist_rules(ghost).await),
        Some(ErrorCode::NotFound)
    );
    assert_eq!(
        err_code(lib.smart_playlist_tracks(ghost, 0, 50).await),
        Some(ErrorCode::NotFound)
    );

    // 规则里的 limit 生效在歌单层面。
    let mut limited = rules(all(Vec::new()));
    limited.limit = Some(3);
    lib.set_playlist_rules(id, Some(&limited)).await?;
    assert_eq!(lib.smart_playlist_tracks(id, 0, 50).await?.len(), 3);
    assert_eq!(
        lib.count_smart_rules(&limited).await?,
        3,
        "预览数也要遵守规则自己的 limit"
    );
    Ok(())
}

#[tokio::test]
async fn playlist_items_are_not_materialized() -> Result<()> {
    let lib = temp_library("smart-no-items")?;
    seed_library(&lib, fixture()).await?;
    let id = lib.create_playlist("实时歌单", None).await?;
    lib.set_playlist_rules(
        id,
        Some(&rules(rule(
            RuleField::Loved,
            RuleOp::Eq,
            RuleValue::Bool(true),
        ))),
    )
    .await?;

    // 智能歌单不写 playlist_item：条目数是 0，但求值有 2 首。
    assert_eq!(lib.get_playlist(id).await?.track_count, 0);
    assert!(lib.playlist_items(id, 0, 10).await?.is_empty());
    assert_eq!(lib.smart_playlist_tracks(id, 0, 50).await?.len(), 2);

    // 也能把静态歌单的条目当普通曲目来求值（同一套 JOIN）。
    let rows = lib
        .evaluate_smart_rules(&rules(all(Vec::new())), 0, 50)
        .await?;
    assert_eq!(rows.len(), 6);
    assert!(rows.iter().all(|row| !row.title.is_empty()));
    assert!(rows.iter().any(|row| row.loved));
    Ok(())
}

#[tokio::test]
async fn text_ops_are_case_insensitive_for_ascii() -> Result<()> {
    let lib = temp_library("smart-case")?;
    seed_library(&lib, fixture()).await?;

    // LIKE 默认对 ASCII 不区分大小写。
    let lower = rules(rule(RuleField::Title, RuleOp::Contains, text("amazing")));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&lower, 0, 50).await?),
        vec!["Amazing Grace"]
    );
    // `=` 区分大小写（字面量比较）。
    let upper = rules(rule(RuleField::Title, RuleOp::Eq, text("AMAZING GRACE")));
    assert!(lib.evaluate_smart_rules(&upper, 0, 50).await?.is_empty());
    let exact = rules(rule(RuleField::Title, RuleOp::Eq, text("Amazing Grace")));
    assert_eq!(
        titles(&lib.evaluate_smart_rules(&exact, 0, 50).await?),
        vec!["Amazing Grace"]
    );
    Ok(())
}

#[test]
fn escape_like_is_idempotent_for_plain_text() {
    assert_eq!(escape_like("plain"), "plain");
    assert_eq!(escape_like("50%"), "50\\%");
    assert_eq!(escape_like("a_b"), "a\\_b");
    assert_eq!(escape_like("c:\\x"), "c:\\\\x");
    assert_eq!(escape_like(""), "");
}

#[test]
fn field_and_op_names_are_stable() {
    // 这些名字会写进数据库和 FFI，不能无意中改掉。
    assert_eq!(RuleField::DurationMs.as_str(), "duration_ms");
    assert_eq!(RuleField::QualityScore.as_str(), "quality_score");
    assert_eq!(RuleOp::NotContains.as_str(), "not_contains");
    assert_eq!(RuleOp::Between.as_str(), "between");
    for field in [
        RuleField::Title,
        RuleField::Artist,
        RuleField::Album,
        RuleField::Genre,
        RuleField::Year,
        RuleField::DurationMs,
        RuleField::BitrateKbps,
        RuleField::SampleRate,
        RuleField::BitDepth,
        RuleField::Codec,
        RuleField::Loved,
        RuleField::Rating,
        RuleField::PlayCount,
        RuleField::AddedAt,
        RuleField::LastPlayed,
        RuleField::QualityScore,
    ] {
        assert_eq!(rule_field(field.as_str()).ok(), Some(field));
    }
    assert_eq!(
        rule_op("isNot").ok(),
        Some(RuleOp::Ne),
        "nsp 的 isNot 应当映射成 ne"
    );
}

#[test]
fn nsp_sort_parses_release_year_and_file_modified() -> Result<()> {
    for (raw, expected) in [
        ("year", TrackSort::ReleaseYear),
        ("releaseYear", TrackSort::ReleaseYear),
        ("dateModified", TrackSort::FileModified),
        ("fileModified", TrackSort::FileModified),
    ] {
        let parsed = SmartRules::parse(&format!(r#"{{"all": [], "sort": "{raw}"}}"#))?;
        assert_eq!(parsed.sort, Some(expected), "failed for sort {raw:?}");
    }
    Ok(())
}
