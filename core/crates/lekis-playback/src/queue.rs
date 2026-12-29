//! 播放队列（PLY-09）。纯数据结构，不涉及音频。

use lekis_types::{RepeatMode, ShuffleMode, TrackId};
use std::collections::HashMap;

/// 从队列中按曲目 ID 删除所有出现项后的结果。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RemoveTrackOutcome {
    /// 删除的总条数。
    pub removed_count: usize,
    /// 删除前当前曲目是否就是被删除的曲目。
    pub was_current: bool,
}

/// 按播放顺序批量删除指定下标集合后的结果。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RemoveIndicesOutcome {
    /// 实际删除的条目数（自动忽略越界或重复下标）。
    pub removed_count: usize,
    /// 当前正在播放的游标位置是否在删除集合内。
    pub removed_current: bool,
}

/// 智能随机（PLY-09）的曲目画像提示：按艺人打散、按听歌偏好轻度加权。
#[derive(Debug, Clone, PartialEq)]
pub struct ShuffleHint {
    /// 归一化艺人标识（相同艺人尽量不连续出现）。
    pub artist_key: String,
    /// 偏好权重（默认 `1.0`；红心 / 高分 / 久未听可大于 `1.0`）。
    pub weight: f32,
}

impl Default for ShuffleHint {
    fn default() -> Self {
        Self {
            artist_key: String::new(),
            weight: 1.0,
        }
    }
}

/// 播放队列。
///
/// 随机播放时不打乱 `items` 本身，而是维护一个播放顺序 `order`，
/// 这样关闭随机后能回到原来的顺序，UI 显示的"接下来播放"也从 `order` 取。
#[derive(Debug, Clone, Default)]
pub struct Queue {
    items: Vec<TrackId>,
    order: Vec<usize>,
    /// 当前在 `order` 里的位置。
    cursor: Option<usize>,
    repeat: RepeatMode,
    shuffle: ShuffleMode,
    seed: u64,
    /// 智能随机的艺人 / 偏好提示。
    smart_hints: HashMap<TrackId, ShuffleHint>,
}

impl Queue {
    /// 用一组曲目替换队列，从 `start` 开始播放。
    pub fn set(&mut self, items: Vec<TrackId>, start: usize) {
        self.items = items;
        self.rebuild_order(Some(start));
    }

    /// 按已保存的播放顺序原样恢复队列与精确游标，绝不重新洗牌。
    ///
    /// 用于应用重启恢复上次播放状态：保留随机/循环模式标志的同时保持既有的播放顺序与历史记录。
    pub fn restore_ordered(
        &mut self,
        tracks: Vec<TrackId>,
        start: usize,
        shuffle: ShuffleMode,
        repeat: RepeatMode,
    ) {
        let len = tracks.len();
        self.items = tracks;
        self.order = (0..len).collect();
        self.cursor = if len == 0 {
            None
        } else {
            Some(start.min(len - 1))
        };
        self.shuffle = shuffle;
        self.repeat = repeat;
    }

    /// 当前曲目。
    pub fn current(&self) -> Option<TrackId> {
        let pos = *self.order.get(self.cursor?)?;
        self.items.get(pos).copied()
    }

    /// 当前曲目在 `items` 里的下标。
    pub fn current_index(&self) -> Option<usize> {
        self.order.get(self.cursor?).copied()
    }

    /// 队列长度。
    pub fn len(&self) -> usize {
        self.items.len()
    }

    /// 是否为空。
    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    /// 下一首会是什么（不移动游标）。无缝播放用它提前预加载。
    pub fn peek_next(&self) -> Option<TrackId> {
        self.peek_next_steps(1)
    }

    /// 从当前曲目往后看第 `steps` 首（不移动游标，重复 / 随机 / 列表循环语义与
    /// [`Self::advance`] 一致）。
    ///
    /// 无缝播放（PLY-01）在解码线程已经拼好下一首、但队列还没推进时，
    /// 需要预装「下下首」——否则很短的曲目会在引擎推进队列之前就再次 EOF。
    /// `steps = 0` 等同于 [`Self::current`]。
    pub fn peek_next_steps(&self, steps: usize) -> Option<TrackId> {
        let mut cursor = self.cursor?;
        for _ in 0..steps {
            cursor = self.next_cursor_from(cursor, false)?;
        }
        self.items.get(*self.order.get(cursor)?).copied()
    }

    /// 前进到下一首。`user_initiated` 为 `true` 时（用户点了"下一首"），单曲循环也会切歌。
    ///
    /// 当 `RepeatMode::Off` 且已处于队列末尾时返回 `None`，但保留当前游标在末曲位置（不置空），
    /// 以便队尾自然结束后快照曲目与索引保持一致，且用户点击播放或上一首仍可正常恢复。
    pub fn advance(&mut self, user_initiated: bool) -> Option<TrackId> {
        let next = self.next_cursor(user_initiated)?;
        self.cursor = Some(next);
        self.current()
    }

    /// 回到上一首。
    pub fn previous(&mut self) -> Option<TrackId> {
        let cur = self.cursor?;
        self.cursor = Some(if cur == 0 {
            if self.repeat == RepeatMode::All {
                self.order.len().saturating_sub(1)
            } else {
                0
            }
        } else {
            cur - 1
        });
        self.current()
    }

    /// 在当前曲目之后插入（"下一首播放"）。
    pub fn play_next(&mut self, track: TrackId) {
        self.insert_after_current(vec![track]);
    }

    /// 在当前曲目之后按顺序插入多首（"下一首播放"）。随机模式下它们也紧跟当前曲目，
    /// 其余曲目的播放顺序不变。
    pub fn insert_after_current(&mut self, tracks: Vec<TrackId>) {
        if tracks.is_empty() {
            return;
        }
        let k = tracks.len();
        let at_item = self
            .current_index()
            .map(|i| i + 1)
            .unwrap_or(self.items.len());
        for o in &mut self.order {
            if *o >= at_item {
                *o += k;
            }
        }
        self.items.splice(at_item..at_item, tracks);
        let at_pos = self.cursor.map(|c| c + 1).unwrap_or(self.order.len());
        self.order.splice(at_pos..at_pos, at_item..at_item + k);
    }

    /// 追加到队尾（随机模式下也排在最后，已有的播放顺序不变）。
    pub fn append(&mut self, tracks: impl IntoIterator<Item = TrackId>) {
        let start = self.items.len();
        self.items.extend(tracks);
        self.order.extend(start..self.items.len());
    }

    /// 按**播放顺序**列出队列（UI 的"播放队列"页按这个显示）。
    pub fn ordered(&self) -> Vec<TrackId> {
        self.order
            .iter()
            .filter_map(|&i| self.items.get(i).copied())
            .collect()
    }

    /// 当前曲目在播放顺序里的位置。
    pub fn position(&self) -> Option<usize> {
        self.cursor
    }

    /// 恢复播放顺序游标到指定位置（越界时忽略；自动跳过整批失败时用于回滚到起点）。
    pub(crate) fn set_position(&mut self, pos: Option<usize>) {
        self.cursor = pos.filter(|&p| p < self.order.len());
    }

    /// 跳转到播放顺序中的第 `pos` 首，保留既有随机顺序与播放历史（不重新洗牌）。
    pub fn jump_to(&mut self, pos: usize) -> Option<TrackId> {
        if pos >= self.order.len() {
            return None;
        }
        self.cursor = Some(pos);
        self.current()
    }

    /// 原子清空当前曲目之后的全部待播曲目，返回被移除的条数。
    ///
    /// 当前曲目及之前的历史顺序保持原样；单次批量收缩避免 O(N) 次逐条删除与版本风暴。
    pub fn clear_upcoming(&mut self) -> usize {
        let Some(cur) = self.cursor else {
            return 0;
        };
        let keep_len = cur + 1;
        if keep_len >= self.order.len() {
            return 0;
        }
        let removed_count = self.order.len() - keep_len;
        let mut keep_item = vec![false; self.items.len()];
        for &idx in &self.order[..keep_len] {
            if let Some(slot) = keep_item.get_mut(idx) {
                *slot = true;
            }
        }
        let mut new_items = Vec::with_capacity(keep_len);
        let mut index_map = vec![usize::MAX; self.items.len()];
        for (old_idx, &id) in self.items.iter().enumerate() {
            if keep_item[old_idx] {
                index_map[old_idx] = new_items.len();
                new_items.push(id);
            }
        }
        self.order.truncate(keep_len);
        for idx in &mut self.order {
            *idx = index_map[*idx];
        }
        self.items = new_items;
        removed_count
    }

    /// 原子随机打乱当前曲目之后的待播曲目，返回参与洗牌的条数。
    ///
    /// 当前曲目与之前的历史条目保持不变；顺序模式下直接重排 `items` 以保持 `order == 0..n` 不变式。
    pub fn shuffle_upcoming(&mut self, seed: u64) -> usize {
        let Some(cur) = self.cursor else {
            return 0;
        };
        let start = cur + 1;
        let len = self.order.len();
        if start + 1 >= len {
            return 0;
        }
        let mut state = seed | 1;
        if self.shuffle == ShuffleMode::Off {
            for i in (start + 1..len).rev() {
                state = xorshift64(state);
                let span = (i - start) as u64 + 1;
                let j = start + (state % span) as usize;
                self.items.swap(i, j);
            }
        } else {
            for i in (start + 1..len).rev() {
                state = xorshift64(state);
                let span = (i - start) as u64 + 1;
                let j = start + (state % span) as usize;
                self.order.swap(i, j);
            }
        }
        len - start
    }

    /// 按播放顺序下标集合一次性原子删除多首曲目（自动去重并忽略越界下标）。
    ///
    /// 游标语义与连续调用 [`Self::remove_at`] 完全一致：
    /// - 当前曲目不在删除集中时保持不变（按前方删除数量修正游标）；
    /// - 当前曲目被删时落到其后第一首存活曲目（无则落到新末曲；清空则为 `None`）。
    pub fn remove_indices(&mut self, indices: &[usize]) -> RemoveIndicesOutcome {
        let n = self.order.len();
        if indices.is_empty() || n == 0 {
            return RemoveIndicesOutcome {
                removed_count: 0,
                removed_current: false,
            };
        }
        let mut remove_pos = vec![false; n];
        let mut removed_count = 0usize;
        for &pos in indices {
            if pos < n && !remove_pos[pos] {
                remove_pos[pos] = true;
                removed_count += 1;
            }
        }
        if removed_count == 0 {
            return RemoveIndicesOutcome {
                removed_count: 0,
                removed_current: false,
            };
        }
        let old_cursor = self.cursor;
        let removed_current = old_cursor.is_some_and(|c| remove_pos[c]);
        let mut removed_before_cursor = 0usize;
        let mut keep_item = vec![false; self.items.len()];
        let mut new_order = Vec::with_capacity(n - removed_count);
        for (pos, &item_idx) in self.order.iter().enumerate() {
            if remove_pos[pos] {
                if old_cursor.is_some_and(|c| pos < c) {
                    removed_before_cursor += 1;
                }
            } else {
                if let Some(slot) = keep_item.get_mut(item_idx) {
                    *slot = true;
                }
                new_order.push(item_idx);
            }
        }
        let mut new_items = Vec::with_capacity(new_order.len());
        let mut index_map = vec![usize::MAX; self.items.len()];
        for (old_idx, &id) in self.items.iter().enumerate() {
            if keep_item[old_idx] {
                index_map[old_idx] = new_items.len();
                new_items.push(id);
            }
        }
        for idx in &mut new_order {
            *idx = index_map[*idx];
        }
        self.items = new_items;
        self.order = new_order;
        self.cursor = if self.order.is_empty() {
            None
        } else {
            old_cursor.map(|c| {
                c.saturating_sub(removed_before_cursor)
                    .min(self.order.len() - 1)
            })
        };
        RemoveIndicesOutcome {
            removed_count,
            removed_current,
        }
    }

    /// 删除播放顺序里第 `pos` 首，返回被删的曲目。
    ///
    /// 删的是当前曲目时，游标落到原来的下一首（没有下一首就落到新的最后一首）。
    pub fn remove_at(&mut self, pos: usize) -> Option<TrackId> {
        if pos >= self.order.len() {
            return None;
        }
        let idx = self.order.remove(pos);
        let removed = self.items.remove(idx);
        for o in &mut self.order {
            if *o > idx {
                *o -= 1;
            }
        }
        if let Some(c) = self.cursor {
            self.cursor = if self.order.is_empty() {
                None
            } else if pos < c {
                Some(c - 1)
            } else if pos == c {
                Some(c.min(self.order.len() - 1))
            } else {
                Some(c)
            };
        }
        Some(removed)
    }

    /// 删除队列中所有等于 `track_id` 的条目，同时保持游标语义一致。
    ///
    /// - 若被删条目不含当前曲目，当前曲目保持不变（仅按前方删除数量修正游标偏移）；
    /// - 若当前曲目也在删除范围内，游标落到其后的下一首存活曲目（无下一首则落到新的末曲；队列清空则为 `None`）。
    pub fn remove_track(&mut self, track_id: TrackId) -> RemoveTrackOutcome {
        let was_current = self.current() == Some(track_id);
        let old_cursor = self.cursor;
        let mut removed_before_cursor = 0usize;
        let mut removed_count = 0usize;
        let mut new_order = Vec::with_capacity(self.order.len());

        for (pos, &item_idx) in self.order.iter().enumerate() {
            if self.items.get(item_idx) == Some(&track_id) {
                removed_count += 1;
                if old_cursor.is_some_and(|c| pos < c) {
                    removed_before_cursor += 1;
                }
            } else {
                new_order.push(item_idx);
            }
        }

        if removed_count == 0 {
            return RemoveTrackOutcome {
                removed_count: 0,
                was_current: false,
            };
        }

        let mut new_items = Vec::with_capacity(self.items.len().saturating_sub(removed_count));
        let mut index_map = vec![usize::MAX; self.items.len()];
        for (old_idx, &id) in self.items.iter().enumerate() {
            if id != track_id {
                index_map[old_idx] = new_items.len();
                new_items.push(id);
            }
        }
        for idx in &mut new_order {
            *idx = index_map[*idx];
        }
        self.items = new_items;
        self.order = new_order;
        self.cursor = if self.order.is_empty() {
            None
        } else {
            old_cursor.map(|c| {
                c.saturating_sub(removed_before_cursor)
                    .min(self.order.len() - 1)
            })
        };

        RemoveTrackOutcome {
            removed_count,
            was_current,
        }
    }

    /// 把播放顺序里第 `from` 首挪到 `to`。当前曲目不变。越界时返回 `false`。
    pub fn move_item(&mut self, from: usize, to: usize) -> bool {
        let n = self.order.len();
        if from >= n || to >= n {
            return false;
        }
        if from == to {
            return true;
        }
        if self.shuffle == ShuffleMode::Off {
            // 顺序播放时 order 恒为 0..n：直接挪 items，关掉随机后也保持用户排好的顺序。
            let t = self.items.remove(from);
            self.items.insert(to, t);
        } else {
            let v = self.order.remove(from);
            self.order.insert(to, v);
        }
        if let Some(c) = self.cursor {
            self.cursor = Some(if c == from {
                to
            } else if from < c && c <= to {
                c - 1
            } else if to <= c && c < from {
                c + 1
            } else {
                c
            });
        }
        true
    }

    /// 循环模式。
    pub fn repeat(&self) -> RepeatMode {
        self.repeat
    }

    /// 随机模式。
    pub fn shuffle(&self) -> ShuffleMode {
        self.shuffle
    }

    /// 设置循环模式。
    pub fn set_repeat(&mut self, mode: RepeatMode) {
        self.repeat = mode;
    }

    /// 更新智能随机的艺人 / 偏好提示；如果当前正处于 `ShuffleMode::Smart` 则立即重排后续队列。
    pub fn set_smart_hints(&mut self, hints: HashMap<TrackId, ShuffleHint>) {
        self.smart_hints = hints;
        if self.shuffle == ShuffleMode::Smart {
            let current = self.current_index();
            self.rebuild_order(current);
        }
    }

    /// 仅缓存智能随机的艺人 / 偏好提示，不重排当前播放顺序与游标（用于恢复已保存队列）。
    pub fn seed_smart_hints(&mut self, hints: HashMap<TrackId, ShuffleHint>) {
        self.smart_hints = hints;
    }

    /// 设置随机模式。当前曲目保持不变。
    ///
    /// - `ShuffleMode::Random`：标准 Fisher-Yates 随机；
    /// - `ShuffleMode::Smart`（PLY-09）：按艺人打散避免连播，并按偏好权重轻度提权。
    pub fn set_shuffle(&mut self, mode: ShuffleMode, seed: u64) {
        self.shuffle = mode;
        self.seed = seed;
        let current = self.current_index();
        self.rebuild_order(current);
    }

    fn next_cursor(&self, user_initiated: bool) -> Option<usize> {
        self.next_cursor_from(self.cursor?, user_initiated)
    }

    fn next_cursor_from(&self, cur: usize, user_initiated: bool) -> Option<usize> {
        if self.repeat == RepeatMode::One && !user_initiated {
            return Some(cur);
        }
        if cur + 1 < self.order.len() {
            Some(cur + 1)
        } else if self.repeat != RepeatMode::Off && !self.order.is_empty() {
            Some(0)
        } else {
            None
        }
    }

    /// 重建播放顺序，并把游标放到 `current`（`items` 下标）对应的位置。
    fn rebuild_order(&mut self, current: Option<usize>) {
        self.order = (0..self.items.len()).collect();
        match self.shuffle {
            ShuffleMode::Off => {}
            ShuffleMode::Random => {
                // Fisher–Yates + xorshift，结果由 seed 决定，便于测试和多设备接力时复现。
                let mut state = self.seed | 1;
                for i in (1..self.order.len()).rev() {
                    state = xorshift64(state);
                    let j = (state % (i as u64 + 1)) as usize;
                    self.order.swap(i, j);
                }
                if let Some(cur) = current {
                    if let Some(pos) = self.order.iter().position(|&x| x == cur) {
                        self.order.remove(pos);
                        self.order.insert(0, cur);
                    }
                }
            }
            ShuffleMode::Smart => {
                self.order = self.build_smart_order(current);
            }
        }
        self.cursor = match current {
            Some(cur) if cur < self.items.len() => self.order.iter().position(|&x| x == cur),
            _ if self.items.is_empty() => None,
            _ => Some(0),
        };
    }

    /// PLY-09 智能随机：按艺人分桶并按偏好加权打散，尽量消除同一艺人连续出现。
    fn build_smart_order(&self, current: Option<usize>) -> Vec<usize> {
        let n = self.items.len();
        if n <= 1 {
            return (0..n).collect();
        }
        let mut state = self.seed | 1;
        let mut result = Vec::with_capacity(n);
        let mut last_artist: Option<String> = None;

        if let Some(cur) = current.filter(|&c| c < n) {
            result.push(cur);
            let k = self.artist_bucket_key(cur);
            if !k.starts_with("__anon_") {
                last_artist = Some(k);
            }
        }

        let mut buckets_map: HashMap<String, Vec<(f64, usize)>> = HashMap::new();
        for idx in 0..n {
            if Some(idx) == current {
                continue;
            }
            let key = self.artist_bucket_key(idx);
            let weight = self
                .smart_hints
                .get(&self.items[idx])
                .map(|h| h.weight.clamp(0.25, 4.0))
                .unwrap_or(1.0);
            state = xorshift64(state);
            let u = ((state >> 11) as f64 + 0.5) / ((1u64 << 53) as f64);
            let priority = u.powf(1.0 / f64::from(weight));
            buckets_map.entry(key).or_default().push((priority, idx));
        }

        struct Bucket {
            key: String,
            items: Vec<usize>,
            initial_len: usize,
        }
        let mut buckets: Vec<Bucket> = buckets_map
            .into_iter()
            .map(|(key, mut list)| {
                list.sort_by(|a, b| b.0.total_cmp(&a.0));
                let initial_len = list.len();
                let items = list.into_iter().map(|(_, idx)| idx).collect();
                Bucket {
                    key,
                    items,
                    initial_len,
                }
            })
            .collect();
        buckets.sort_by(|a, b| a.key.cmp(&b.key));

        while result.len() < n {
            let mut best_i: Option<usize> = None;
            let mut best_score = f64::NEG_INFINITY;
            for pass in 0..2 {
                for (i, b) in buckets.iter().enumerate() {
                    if b.items.is_empty() {
                        continue;
                    }
                    if pass == 0 && last_artist.as_deref() == Some(b.key.as_str()) {
                        continue;
                    }
                    state = xorshift64(state);
                    let jitter = ((state >> 11) as f64 / ((1u64 << 53) as f64)) * 0.25;
                    let frac = (b.items.len() as f64) / (b.initial_len.max(1) as f64);
                    let size_bias = (b.items.len() as f64) / (n as f64);
                    let score = frac + size_bias + jitter;
                    if score > best_score {
                        best_score = score;
                        best_i = Some(i);
                    }
                }
                if best_i.is_some() {
                    break;
                }
            }
            let Some(chosen) = best_i else {
                break;
            };
            let idx = buckets[chosen].items.remove(0);
            result.push(idx);
            let k = &buckets[chosen].key;
            last_artist = if k.starts_with("__anon_") {
                None
            } else {
                Some(k.clone())
            };
        }
        result
    }

    fn artist_bucket_key(&self, idx: usize) -> String {
        if let Some(hint) = self.smart_hints.get(&self.items[idx]) {
            let norm = hint.artist_key.trim().to_lowercase();
            if !norm.is_empty() {
                return norm;
            }
        }
        format!("__anon_{idx}")
    }
}

fn xorshift64(mut state: u64) -> u64 {
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    state
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ids(n: i64) -> Vec<TrackId> {
        (1..=n).map(TrackId).collect()
    }

    #[test]
    fn sequential_and_repeat() {
        let mut q = Queue::default();
        q.set(ids(3), 1);
        assert_eq!(q.current(), Some(TrackId(2)));
        assert_eq!(q.peek_next(), Some(TrackId(3)));
        assert_eq!(q.advance(false), Some(TrackId(3)));
        assert_eq!(q.advance(false), None);

        q.set(ids(3), 2);
        q.set_repeat(RepeatMode::All);
        assert_eq!(q.advance(false), Some(TrackId(1)));

        q.set_repeat(RepeatMode::One);
        assert_eq!(q.advance(false), Some(TrackId(1)));
        assert_eq!(q.advance(true), Some(TrackId(2)));
    }

    #[test]
    fn empty_set_clears_queue() {
        let mut q = Queue::default();
        q.set(ids(3), 1);
        q.set(Vec::<TrackId>::new(), 0);
        assert!(q.is_empty());
        assert_eq!(q.current(), None);
        assert_eq!(q.position(), None);
        assert!(q.ordered().is_empty());
    }

    /// 无缝播放要能往后看两首：repeat-one 看到的是自己，列表循环会绕回队首。
    #[test]
    fn peek_next_steps_matches_advance_semantics() {
        let mut q = Queue::default();
        q.set(ids(3), 1); // 当前 2
        assert_eq!(q.peek_next_steps(0), Some(TrackId(2)));
        assert_eq!(q.peek_next_steps(1), Some(TrackId(3)));
        assert_eq!(q.peek_next_steps(2), None, "repeat=off 第三首之后没有");
        assert_eq!(q.current(), Some(TrackId(2)), "peek 不能移动游标");

        q.set_repeat(RepeatMode::All);
        assert_eq!(q.peek_next_steps(2), Some(TrackId(1)), "列表循环要绕回队首");

        q.set_repeat(RepeatMode::One);
        assert_eq!(q.peek_next_steps(1), Some(TrackId(2)));
        assert_eq!(
            q.peek_next_steps(2),
            Some(TrackId(2)),
            "单曲循环看多远都是自己"
        );
    }

    /// 无缝播放的「向后看」必须和将来连续调用 `advance(false)` 的结果完全一致
    /// （随机顺序也一样），否则预装的下一首会和队列推进错位。
    #[test]
    fn peek_next_steps_matches_shuffled_advance_order() {
        let mut q = Queue::default();
        q.set(ids(6), 2);
        q.set_shuffle(ShuffleMode::Random, 42);
        let mut walker = q.clone();
        for step in 1..=6 {
            assert_eq!(
                q.peek_next_steps(step),
                walker.advance(false),
                "第 {step} 首不一致"
            );
        }
    }

    #[test]
    fn shuffle_keeps_current_and_all_items() {
        let mut q = Queue::default();
        q.set(ids(20), 5);
        q.set_shuffle(ShuffleMode::Random, 42);
        assert_eq!(q.current(), Some(TrackId(6)));
        let mut seen = vec![q.current()];
        while let Some(t) = q.advance(false) {
            seen.push(Some(t));
        }
        assert_eq!(seen.len(), 20);
    }

    #[test]
    fn play_next_inserts_after_current() {
        let mut q = Queue::default();
        q.set(ids(3), 0);
        q.play_next(TrackId(99));
        assert_eq!(q.peek_next(), Some(TrackId(99)));
    }

    #[test]
    fn insert_after_current_keeps_shuffled_order() {
        let mut q = Queue::default();
        q.set(ids(10), 3);
        q.set_shuffle(ShuffleMode::Random, 7);
        let before = q.ordered();
        q.insert_after_current(vec![TrackId(100), TrackId(101)]);
        let after = q.ordered();
        assert_eq!(q.current(), Some(TrackId(4)));
        assert_eq!(after[0], TrackId(4));
        assert_eq!(&after[1..3], &[TrackId(100), TrackId(101)]);
        assert_eq!(&after[3..], &before[1..]);
        q.append(vec![TrackId(200)]);
        assert_eq!(q.ordered().last(), Some(&TrackId(200)));
        assert_eq!(q.len(), 13);
    }

    #[test]
    fn remove_and_move_track_the_cursor() {
        let mut q = Queue::default();
        q.set(ids(5), 2); // current = 3
        assert_eq!(q.remove_at(0), Some(TrackId(1)));
        assert_eq!(q.current(), Some(TrackId(3)));
        assert_eq!(
            q.ordered(),
            vec![TrackId(2), TrackId(3), TrackId(4), TrackId(5)]
        );
        // 删当前：落到下一首。
        assert_eq!(q.remove_at(1), Some(TrackId(3)));
        assert_eq!(q.current(), Some(TrackId(4)));
        assert!(q.remove_at(9).is_none());

        // [2, 4, 5]，当前 4：把 5 挪到最前。
        assert!(q.move_item(2, 0));
        assert_eq!(q.ordered(), vec![TrackId(5), TrackId(2), TrackId(4)]);
        assert_eq!(q.current(), Some(TrackId(4)));
        // 挪当前曲目本身。
        assert!(q.move_item(2, 0));
        assert_eq!(q.current(), Some(TrackId(4)));
        assert_eq!(q.position(), Some(0));
        assert!(!q.move_item(0, 3));

        // 删到空。
        q.remove_at(0);
        q.remove_at(0);
        q.remove_at(0);
        assert!(q.is_empty());
        assert_eq!(q.current(), None);
    }

    #[test]
    fn move_in_shuffle_mode_only_changes_play_order() {
        let mut q = Queue::default();
        q.set(ids(6), 0);
        q.set_shuffle(ShuffleMode::Random, 3);
        let before = q.ordered();
        assert!(q.move_item(5, 1));
        let after = q.ordered();
        assert_eq!(after[1], before[5]);
        assert_eq!(q.current(), Some(before[0]));
        assert_eq!(after.len(), 6);
    }

    #[test]
    fn smart_shuffle_spreads_same_artist_tracks() {
        let mut q = Queue::default();
        let tracks = ids(12);
        let mut hints = HashMap::new();
        for (i, id) in tracks.iter().enumerate() {
            let artist = match i / 4 {
                0 => "Artist A",
                1 => "Artist B",
                _ => "Artist C",
            };
            hints.insert(
                *id,
                ShuffleHint {
                    artist_key: artist.to_string(),
                    weight: 1.0,
                },
            );
        }
        q.set(tracks, 0);
        q.set_smart_hints(hints.clone());
        q.set_shuffle(ShuffleMode::Smart, 42);
        let ordered = q.ordered();
        assert_eq!(ordered.len(), 12);
        assert_eq!(ordered[0], TrackId(1));
        for pair in ordered.windows(2) {
            let a = &hints[&pair[0]].artist_key;
            let b = &hints[&pair[1]].artist_key;
            assert_ne!(a, b, "same artist appeared back-to-back in {ordered:?}");
        }
    }

    #[test]
    fn natural_end_preserves_recoverable_cursor_across_modes() {
        // Sequential multi-track: advancing past the tail returns None but preserves the last track.
        let mut q = Queue::default();
        q.set(ids(2), 1);
        assert_eq!(q.advance(false), None);
        assert_eq!(q.position(), Some(1));
        assert_eq!(q.current(), Some(TrackId(2)));
        assert_eq!(q.previous(), Some(TrackId(1)));
        assert_eq!(q.position(), Some(0));

        // Single-track queue: natural end preserves index 0; previous stays at index 0.
        let mut single = Queue::default();
        single.set(ids(1), 0);
        assert_eq!(single.advance(false), None);
        assert_eq!(single.position(), Some(0));
        assert_eq!(single.current(), Some(TrackId(1)));
        assert_eq!(single.previous(), Some(TrackId(1)));
        assert_eq!(single.position(), Some(0));

        // Shuffled queue: advancing to the end preserves the final track in play order,
        // and previous steps back to the second-to-last track in play order.
        let mut shuf = Queue::default();
        shuf.set(ids(5), 0);
        shuf.set_shuffle(ShuffleMode::Random, 99);
        let ordered = shuf.ordered();
        while shuf.advance(false).is_some() {}
        assert_eq!(shuf.position(), Some(4));
        assert_eq!(shuf.current(), Some(ordered[4]));
        assert_eq!(shuf.previous(), Some(ordered[3]));
        assert_eq!(shuf.position(), Some(3));
    }

    #[test]
    fn repeat_one_user_advance_moves_to_different_track() {
        let mut q = Queue::default();
        q.set(ids(3), 0);
        q.set_repeat(RepeatMode::One);
        assert_eq!(q.advance(false), Some(TrackId(1)));
        assert_eq!(q.advance(true), Some(TrackId(2)));
        assert_eq!(q.advance(true), Some(TrackId(3)));
        assert_eq!(q.advance(true), Some(TrackId(1)));
    }

    #[test]
    fn remove_track_evicts_all_occurrences_and_preserves_cursor_semantics() {
        // Non-current track appearing both before and after cursor.
        let mut q = Queue::default();
        q.set(
            vec![TrackId(1), TrackId(2), TrackId(1), TrackId(3), TrackId(1)],
            1,
        ); // current = TrackId(2) at pos 1
        let outcome = q.remove_track(TrackId(1));
        assert_eq!(
            outcome,
            RemoveTrackOutcome {
                removed_count: 3,
                was_current: false,
            }
        );
        assert_eq!(q.ordered(), vec![TrackId(2), TrackId(3)]);
        assert_eq!(q.current(), Some(TrackId(2)));
        assert_eq!(q.position(), Some(0));

        // Removing a non-existent track is a no-op.
        assert_eq!(
            q.remove_track(TrackId(99)),
            RemoveTrackOutcome {
                removed_count: 0,
                was_current: false,
            }
        );

        // Removing current track that appears multiple times advances to next surviving track.
        let mut q2 = Queue::default();
        q2.set(vec![TrackId(10), TrackId(20), TrackId(20), TrackId(30)], 1); // current = TrackId(20) at pos 1
        let outcome = q2.remove_track(TrackId(20));
        assert_eq!(
            outcome,
            RemoveTrackOutcome {
                removed_count: 2,
                was_current: true,
            }
        );
        assert_eq!(q2.ordered(), vec![TrackId(10), TrackId(30)]);
        assert_eq!(q2.current(), Some(TrackId(30)));
        assert_eq!(q2.position(), Some(1));

        // Removing current track at tail falls back to new last surviving track.
        let mut q3 = Queue::default();
        q3.set(vec![TrackId(20), TrackId(10), TrackId(20)], 2);
        let outcome = q3.remove_track(TrackId(20));
        assert_eq!(
            outcome,
            RemoveTrackOutcome {
                removed_count: 2,
                was_current: true,
            }
        );
        assert_eq!(q3.ordered(), vec![TrackId(10)]);
        assert_eq!(q3.current(), Some(TrackId(10)));
        assert_eq!(q3.position(), Some(0));

        // Removing the last remaining track empties the queue and clears cursor.
        let outcome = q3.remove_track(TrackId(10));
        assert_eq!(
            outcome,
            RemoveTrackOutcome {
                removed_count: 1,
                was_current: true,
            }
        );
        assert!(q3.is_empty());
        assert_eq!(q3.current(), None);
        assert_eq!(q3.position(), None);

        // Works cleanly in shuffled mode (order permutation differs from items).
        let mut shuf = Queue::default();
        shuf.set(
            vec![TrackId(1), TrackId(2), TrackId(3), TrackId(2), TrackId(4)],
            0,
        );
        shuf.set_shuffle(ShuffleMode::Random, 77);
        assert_eq!(shuf.current(), Some(TrackId(1)));
        let target = TrackId(2);
        let out = shuf.remove_track(target);
        assert!(!out.was_current);
        assert_eq!(out.removed_count, 2);
        assert_eq!(shuf.current(), Some(TrackId(1)));
        assert!(!shuf.ordered().contains(&target));
    }

    #[test]
    fn restore_ordered_preserves_saved_order_and_cursor_without_reshuffling() {
        let saved = vec![TrackId(5), TrackId(2), TrackId(9), TrackId(1), TrackId(7)];
        let mut q = Queue::default();
        q.restore_ordered(saved.clone(), 2, ShuffleMode::Random, RepeatMode::All);
        assert_eq!(q.ordered(), saved);
        assert_eq!(q.position(), Some(2));
        assert_eq!(q.current_index(), Some(2));
        assert_eq!(q.current(), Some(TrackId(9)));
        assert_eq!(q.shuffle(), ShuffleMode::Random);
        assert_eq!(q.repeat(), RepeatMode::All);

        // Out-of-bounds start clamps to last item; empty queue clears cursor.
        q.restore_ordered(saved.clone(), 99, ShuffleMode::Smart, RepeatMode::One);
        assert_eq!(q.ordered(), saved);
        assert_eq!(q.position(), Some(4));
        assert_eq!(q.current(), Some(TrackId(7)));

        q.restore_ordered(Vec::new(), 0, ShuffleMode::Random, RepeatMode::Off);
        assert!(q.is_empty());
        assert_eq!(q.position(), None);
        assert_eq!(q.current(), None);
    }

    #[test]
    fn seed_smart_hints_preserves_restored_order_and_cursor() {
        let saved = vec![TrackId(5), TrackId(2), TrackId(9), TrackId(1), TrackId(7)];
        let mut q = Queue::default();
        q.restore_ordered(saved.clone(), 2, ShuffleMode::Smart, RepeatMode::All);

        let mut hints = HashMap::new();
        for (idx, &id) in saved.iter().enumerate() {
            hints.insert(
                id,
                ShuffleHint {
                    artist_key: format!("artist-{}", idx % 2),
                    weight: if idx == 0 { 2.0 } else { 1.0 },
                },
            );
        }
        q.seed_smart_hints(hints);

        // seed_smart_hints 绝不能重排已恢复的顺序或把游标重置到 0。
        assert_eq!(q.ordered(), saved);
        assert_eq!(q.position(), Some(2));
        assert_eq!(q.current(), Some(TrackId(9)));
    }

    #[test]
    fn jump_to_preserves_shuffled_order_and_history() {
        let mut q = Queue::default();
        let tracks: Vec<TrackId> = (1..=10).map(TrackId).collect();
        q.set(tracks, 0);
        q.set_shuffle(ShuffleMode::Random, 42);
        let order_before = q.ordered();

        let target = q.jump_to(6);
        assert_eq!(target, Some(order_before[6]));
        assert_eq!(q.ordered(), order_before);
        assert_eq!(q.position(), Some(6));
        assert_eq!(q.current(), Some(order_before[6]));
        assert_eq!(q.shuffle(), ShuffleMode::Random);

        // Out-of-bounds jump leaves cursor intact.
        assert_eq!(q.jump_to(99), None);
        assert_eq!(q.position(), Some(6));
    }

    #[test]
    fn atomic_clear_upcoming_shuffle_upcoming_and_remove_indices() {
        // 1. clear_upcoming in shuffled mode keeps history + current intact.
        let mut q = Queue::default();
        q.set((1..=8).map(TrackId).collect(), 0);
        q.set_shuffle(ShuffleMode::Random, 99);
        q.jump_to(3);
        let before = q.ordered();
        assert_eq!(q.clear_upcoming(), 4);
        assert_eq!(q.ordered(), before[..=3]);
        assert_eq!(q.position(), Some(3));
        assert_eq!(q.current(), Some(before[3]));
        assert_eq!(q.clear_upcoming(), 0);

        // 2. shuffle_upcoming keeps 0..=current intact in both Off and Random modes.
        for mode in [ShuffleMode::Off, ShuffleMode::Random] {
            let mut sq = Queue::default();
            sq.set((1..=12).map(TrackId).collect(), 0);
            if mode == ShuffleMode::Random {
                sq.set_shuffle(ShuffleMode::Random, 17);
            }
            sq.jump_to(2);
            let snapshot = sq.ordered();
            assert_eq!(sq.shuffle_upcoming(12345), 9);
            let after = sq.ordered();
            assert_eq!(after[..=2], snapshot[..=2]);
            assert_eq!(sq.position(), Some(2));
            assert_eq!(sq.current(), Some(snapshot[2]));
            let mut tail_before = snapshot[3..].to_vec();
            let mut tail_after = after[3..].to_vec();
            tail_before.sort_by_key(|t| t.0);
            tail_after.sort_by_key(|t| t.0);
            assert_eq!(tail_after, tail_before);
            assert_ne!(after[3..], snapshot[3..]);
        }

        // 3. remove_indices removes duplicates & out-of-bounds safely and adjusts cursor.
        let mut rq = Queue::default();
        rq.set(
            vec![
                TrackId(10),
                TrackId(20),
                TrackId(10),
                TrackId(30),
                TrackId(20),
            ],
            2,
        );
        // Current is index 2 (TrackId(10)). Remove indices 0 and 4 (plus duplicate 0 and OOB 99).
        let out = rq.remove_indices(&[0, 4, 0, 99]);
        assert_eq!(
            out,
            RemoveIndicesOutcome {
                removed_count: 2,
                removed_current: false,
            }
        );
        assert_eq!(rq.ordered(), vec![TrackId(20), TrackId(10), TrackId(30)]);
        assert_eq!(rq.position(), Some(1));
        assert_eq!(rq.current(), Some(TrackId(10)));

        // Removing the current index shifts cursor to the next surviving item.
        let out2 = rq.remove_indices(&[1]);
        assert_eq!(
            out2,
            RemoveIndicesOutcome {
                removed_count: 1,
                removed_current: true,
            }
        );
        assert_eq!(rq.ordered(), vec![TrackId(20), TrackId(30)]);
        assert_eq!(rq.position(), Some(1));
        assert_eq!(rq.current(), Some(TrackId(30)));
    }
}
