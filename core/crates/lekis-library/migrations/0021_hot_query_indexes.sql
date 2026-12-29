-- 面向大资料库热路径的二级索引：消除专辑/艺人排序、封面候选回填、
-- 收藏/最近播放与过期补全候选清理时的全表扫描与临时 B-Tree 排序。

CREATE INDEX IF NOT EXISTS idx_album_sort_title
  ON album(sort_title, id);

CREATE INDEX IF NOT EXISTS idx_album_artist_sort
  ON album(artist_norm, sort_title, id);

CREATE INDEX IF NOT EXISTS idx_album_created
  ON album(created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS idx_artist_sort
  ON artist(sort_name, id);

CREATE INDEX IF NOT EXISTS idx_artist_display_sort
  ON artist(COALESCE(sort_name, name), id);

CREATE INDEX IF NOT EXISTS idx_track_album_artwork
  ON track(album_id, disc_no, track_no)
  WHERE artwork_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_user_state_loved
  ON user_state(track_uid)
  WHERE loved = 1;

CREATE INDEX IF NOT EXISTS idx_user_state_last_played
  ON user_state(last_played DESC)
  WHERE last_played IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_track_file_source_quality
  ON track_file(source_id, track_id, quality_score DESC, file_id);

CREATE INDEX IF NOT EXISTS idx_enrich_candidate_pending_artwork
  ON enrich_candidate(state, kind)
  WHERE state = 'pending' AND kind = 'artwork';
