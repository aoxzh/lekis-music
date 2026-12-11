-- v1.0.0：作曲家 / 作品 / 乐章字段（LIB-02 / LIB-06）与歌单文件夹表（PL-01）。

ALTER TABLE track ADD COLUMN composer TEXT;
ALTER TABLE track ADD COLUMN work TEXT;
ALTER TABLE track ADD COLUMN movement TEXT;

CREATE INDEX IF NOT EXISTS idx_track_composer ON track(composer) WHERE composer IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_track_year ON track(year) WHERE year IS NOT NULL;

CREATE TABLE IF NOT EXISTS playlist_folder (
  uid        TEXT    PRIMARY KEY,
  name       TEXT    NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted    INTEGER NOT NULL DEFAULT 0
);
