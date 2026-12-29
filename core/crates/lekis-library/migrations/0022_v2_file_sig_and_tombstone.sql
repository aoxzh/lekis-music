-- v2.0: 物理文件内容签名（零额外 VFS IO 识别移动/重命名/路径交换）与曲目软删除墓碑时间戳。

ALTER TABLE file ADD COLUMN content_sig TEXT;
CREATE INDEX IF NOT EXISTS idx_file_source_size_sig
  ON file(source_id, size, content_sig)
  WHERE content_sig IS NOT NULL;

ALTER TABLE track ADD COLUMN missing_since INTEGER;
CREATE INDEX IF NOT EXISTS idx_track_missing_since
  ON track(missing_since)
  WHERE missing_since IS NOT NULL;
