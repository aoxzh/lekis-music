-- 分离歌单条目身份（item_uid）与排序位置键（position_key），
-- 避免多台设备离线在同一位置键并发追加歌曲时发生主键碰撞或 LWW 覆盖。

CREATE TABLE playlist_item_v2 (
  playlist_id  INTEGER NOT NULL REFERENCES playlist(id) ON DELETE CASCADE,
  item_uid     TEXT    NOT NULL DEFAULT (
    lower(
      hex(randomblob(4)) || '-' ||
      hex(randomblob(2)) || '-4' ||
      substr(hex(randomblob(2)), 2) || '-' ||
      substr('89ab', 1 + (abs(random()) % 4), 1) ||
      substr(hex(randomblob(2)), 2) || '-' ||
      hex(randomblob(6))
    )
  ),
  position_key TEXT    NOT NULL,
  track_uid    TEXT    NOT NULL,
  added_at     INTEGER NOT NULL,
  PRIMARY KEY (playlist_id, item_uid)
);

-- 旧表主键为 (playlist_id, position_key)；迁移时复用原 position_key 作为 item_uid，
-- 保证各设备独立升级后既有条目身份一致，并兼容尚未升级的旧节点同步操作。
INSERT INTO playlist_item_v2 (playlist_id, item_uid, position_key, track_uid, added_at)
SELECT playlist_id, position_key, position_key, track_uid, added_at
FROM playlist_item;

DROP TABLE playlist_item;
ALTER TABLE playlist_item_v2 RENAME TO playlist_item;

CREATE INDEX IF NOT EXISTS idx_playlist_item_order
  ON playlist_item(playlist_id, position_key, item_uid);
CREATE INDEX IF NOT EXISTS idx_playlist_item_track
  ON playlist_item(track_uid);

-- 加速同步与全量备份恢复时的播放事件幂等去重查询。
CREATE INDEX IF NOT EXISTS idx_play_event_dedup
  ON play_event(track_uid, device_id, started_at);
