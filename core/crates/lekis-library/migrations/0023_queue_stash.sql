-- 命名播放队列暂存（Issue #33：多队列 / 队列会话快照）。
--
-- 本机表，不参与跨设备 HLC 同步；每条记录保存一份可随时切回的队列快照
-- （精确播放顺序、当前游标、毫秒级进度、随机/循环模式）。

CREATE TABLE queue_stash (
  id                INTEGER PRIMARY KEY AUTOINCREMENT,
  name              TEXT    NOT NULL,
  queue_json        TEXT    NOT NULL,               -- JSON 数组：PlayableId 对应的本机 track.id（仅持久化类型）
  queue_index       INTEGER NOT NULL DEFAULT 0,     -- 当前曲目在队列里的下标
  position_ms       INTEGER NOT NULL DEFAULT 0,     -- 当前曲目进度（毫秒）
  shuffle           TEXT    NOT NULL DEFAULT 'off', -- off / random / smart
  repeat_mode       TEXT    NOT NULL DEFAULT 'off', -- off / all / one
  current_track_id  INTEGER,                        -- 冗余缓存当前曲目 ID，便于首页/切换器 O(1) 渲染封面与标题
  track_count       INTEGER NOT NULL DEFAULT 0,     -- 冗余缓存曲目总数
  created_at        INTEGER NOT NULL,
  updated_at        INTEGER NOT NULL
);

CREATE INDEX idx_queue_stash_updated ON queue_stash(updated_at DESC, id DESC);

-- 记录当前活跃队列绑定的是哪条暂存（为空表示当前是未命名的临时队列）。
ALTER TABLE playback_state ADD COLUMN active_stash_id INTEGER;
