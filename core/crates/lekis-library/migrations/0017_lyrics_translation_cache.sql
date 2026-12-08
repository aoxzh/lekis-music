-- 离线/在线 AI 歌词翻译永久缓存（按歌词内容 SHA-256 + 目标语言去重）。
CREATE TABLE IF NOT EXISTS lyrics_translation_cache (
  lyrics_hash    TEXT    NOT NULL,
  target_lang    TEXT    NOT NULL,
  backend        TEXT    NOT NULL,
  model          TEXT    NOT NULL,
  translated_lrc TEXT    NOT NULL,
  created_at     INTEGER NOT NULL,
  PRIMARY KEY (lyrics_hash, target_lang)
);
