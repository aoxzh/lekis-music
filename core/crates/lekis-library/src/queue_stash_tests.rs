use super::*;
use crate::db::test_util::temp_library;
use lekis_types::{ConnectMediaId, PodcastEpisodeId, RadioStationId};

async fn seed_tracks(lib: &Library, ids: &[i64]) -> Result<()> {
    let ids = ids.to_vec();
    lib.write(move |c| {
        for id in ids {
            c.execute(
                "INSERT INTO track (id, uid, title, artist_line, duration_ms, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, 180000, 0, 0)",
                params![
                    id,
                    format!("test:stash:{id}"),
                    format!("Symphony {id}"),
                    format!("Orchestra {id}")
                ],
            )
            .db()?;
        }
        Ok(())
    })
    .await
}

fn write_input(
    queue: &[TrackId],
    current_index: u32,
    position_ms: u64,
    now_ms: i64,
) -> QueueStashWriteInput {
    QueueStashWriteInput {
        queue: queue.to_vec(),
        current_index,
        position_ms,
        shuffle: ShuffleMode::Random,
        repeat: RepeatMode::All,
        now_ms,
    }
}

#[tokio::test]
async fn crud_ordering_and_active_stash_delete_cleanup() -> Result<()> {
    let lib = temp_library("queue-stash-crud")?;
    seed_tracks(&lib, &[1, 2, 3]).await?;

    let first = lib
        .create_queue_stash(
            "  Mahler  ".into(),
            write_input(&[TrackId(1), TrackId(2)], 1, 45_000, 1_000),
        )
        .await?;
    assert_eq!(first.name, "Mahler");
    assert_eq!(first.track_count, 2);
    assert_eq!(first.current_index, 1);
    assert_eq!(first.position_ms, 45_000);
    assert_eq!(first.current_track_id, Some(TrackId(2)));
    assert_eq!(first.current_track_title.as_deref(), Some("Symphony 2"));
    assert_eq!(first.current_track_artist.as_deref(), Some("Orchestra 2"));
    assert_eq!(first.current_track_duration_ms, 180_000);

    let second = lib
        .create_queue_stash("Jazz".into(), write_input(&[TrackId(3)], 0, 12_000, 2_000))
        .await?;
    let listed = lib.list_queue_stashes().await?;
    assert_eq!(listed.len(), 2);
    assert_eq!(listed[0].id, second.id);
    assert_eq!(listed[1].id, first.id);

    // 重命名并自动上浮。
    let renamed = lib
        .rename_queue_stash(first.id, "Mahler No. 5".into(), 3_000)
        .await?;
    assert_eq!(renamed.name, "Mahler No. 5");
    let listed = lib.list_queue_stashes().await?;
    assert_eq!(listed[0].id, first.id);

    // 绑定到 playback_state 后原子同步书签。
    lib.save_playback_state_and_sync_stash(PlaybackStateRow {
        queue: vec![TrackId(1), TrackId(2), TrackId(3)],
        current_index: 2,
        position_ms: 99_000,
        shuffle: ShuffleMode::Smart,
        repeat: RepeatMode::One,
        volume: 0.7,
        updated_at: 4_000,
        active_stash_id: Some(first.id),
    })
    .await?;
    let loaded_state = lib.load_playback_state().await?.expect("state");
    assert_eq!(loaded_state.active_stash_id, Some(first.id));
    let loaded_stash = lib.get_queue_stash(first.id).await?.expect("stash");
    assert_eq!(loaded_stash.queue, vec![TrackId(1), TrackId(2), TrackId(3)]);
    assert_eq!(loaded_stash.current_index, 2);
    assert_eq!(loaded_stash.position_ms, 99_000);
    assert_eq!(loaded_stash.shuffle, ShuffleMode::Smart);
    assert_eq!(loaded_stash.repeat, RepeatMode::One);

    // 删除已绑定的暂存会同步清空 playback_state.active_stash_id。
    lib.delete_queue_stash(first.id).await?;
    let state_after = lib
        .load_playback_state()
        .await?
        .expect("state still present");
    assert_eq!(state_after.active_stash_id, None);
    assert_eq!(lib.get_queue_stash(first.id).await?, None);
    Ok(())
}

#[tokio::test]
async fn ephemeral_and_deleted_tracks_are_handled_safely() -> Result<()> {
    let lib = temp_library("queue-stash-playable-filter")?;
    seed_tracks(&lib, &[10, 20]).await?;
    lib.write(|c| {
        c.execute(
            "INSERT INTO radio_station (id, name, url, country, created_at, updated_at)
             VALUES (7, 'Classic FM', 'https://example.test/radio', 'UK', 0, 0)",
            [],
        )
        .db()?;
        c.execute(
            "INSERT INTO podcast (id, feed_url, title, created_at, updated_at)
             VALUES (3, 'https://example.test/feed.xml', 'Tech Show', 0, 0)",
            [],
        )
        .db()?;
        c.execute(
            "INSERT INTO podcast_episode (id, podcast_id, guid, title, audio_url, duration_ms, created_at, updated_at)
             VALUES (11, 3, 'ep-11', 'Episode 11', 'https://example.test/ep11.mp3', 600000, 0, 0)",
            [],
        )
        .db()?;
        Ok(())
    })
    .await?;

    // 纯临时媒体队列被拒绝并返回 Unsupported。
    let ephemeral = ConnectMediaId(1).track_id();
    let err = lib
        .create_queue_stash(
            "Dropped".into(),
            write_input(&[ephemeral, TrackId(0)], 0, 5_000, 100),
        )
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::Unsupported);

    // 混合队列自动剥离临时项，保留曲库、电台、播客并修正游标。
    let radio = RadioStationId(7).track_id();
    let episode = PodcastEpisodeId(11).track_id();
    let mixed = lib
        .create_queue_stash(
            "Mixed".into(),
            write_input(&[ephemeral, TrackId(10), radio, episode], 3, 25_000, 200),
        )
        .await?;
    assert_eq!(mixed.track_count, 3);
    assert_eq!(mixed.current_index, 2);
    assert_eq!(mixed.position_ms, 25_000);
    assert_eq!(mixed.current_track_id, Some(episode));
    assert_eq!(mixed.current_track_title.as_deref(), Some("Episode 11"));
    assert_eq!(mixed.current_track_artist.as_deref(), Some("Tech Show"));

    // 删除当前曲目后，列表摘要与读取均回退到存活曲目且进度归零。
    let deleted_case = lib
        .create_queue_stash(
            "ToDelete".into(),
            write_input(&[TrackId(10), TrackId(20)], 0, 33_000, 300),
        )
        .await?;
    lib.write(|c| {
        c.execute("DELETE FROM track WHERE id = 10", []).db()?;
        Ok(())
    })
    .await?;
    let summary = lib
        .get_queue_stash_summary(deleted_case.id)
        .await?
        .expect("summary");
    assert_eq!(summary.track_count, 1);
    assert_eq!(summary.current_index, 0);
    assert_eq!(summary.position_ms, 0);
    assert_eq!(summary.current_track_id, Some(TrackId(20)));
    assert_eq!(summary.current_track_title.as_deref(), Some("Symphony 20"));

    let data = lib.get_queue_stash(deleted_case.id).await?.expect("data");
    assert_eq!(data.queue, vec![TrackId(20)]);
    assert_eq!(data.dropped_missing_tracks, 1);
    assert_eq!(data.position_ms, 0);

    // 全部删除后返回空队列而非报错，便于服务层给出清晰提示且不破坏当前队列。
    lib.write(|c| {
        c.execute("DELETE FROM track WHERE id = 20", []).db()?;
        Ok(())
    })
    .await?;
    let empty_data = lib.get_queue_stash(deleted_case.id).await?.expect("data");
    assert!(empty_data.queue.is_empty());
    assert_eq!(empty_data.dropped_missing_tracks, 2);
    Ok(())
}

#[tokio::test]
async fn empty_ephemeral_or_stale_updates_never_overwrite_saved_stash() -> Result<()> {
    let lib = temp_library("queue-stash-no-empty-overwrite")?;
    seed_tracks(&lib, &[1, 2, 3]).await?;

    let saved = lib
        .create_queue_stash(
            "Protected".into(),
            write_input(&[TrackId(3), TrackId(2)], 1, 15_000, 1_000),
        )
        .await?;

    // 1. Empty or ephemeral-only inputs must be ignored.
    let ephemeral = ConnectMediaId(9).track_id();
    assert!(
        !lib.update_queue_stash_state(saved.id, write_input(&[], 0, 0, 2_000))
            .await?
    );
    assert!(
        !lib.update_queue_stash_state(saved.id, write_input(&[ephemeral], 0, 0, 2_500))
            .await?
    );

    lib.save_playback_state_and_sync_stash(PlaybackStateRow {
        queue: Vec::new(),
        current_index: 0,
        position_ms: 0,
        shuffle: ShuffleMode::Off,
        repeat: RepeatMode::Off,
        volume: 0.5,
        updated_at: 3_000,
        active_stash_id: Some(saved.id),
    })
    .await?;
    assert_eq!(lib.load_playback_state().await?, None);

    lib.save_playback_state_and_sync_stash(PlaybackStateRow {
        queue: vec![ephemeral],
        current_index: 0,
        position_ms: 0,
        shuffle: ShuffleMode::Off,
        repeat: RepeatMode::Off,
        volume: 0.5,
        updated_at: 3_500,
        active_stash_id: Some(saved.id),
    })
    .await?;

    // 2. All-dead stale track IDs (e.g. engine snapshot predating a retag/migration) must be
    //    rejected so migrated rows are never overwritten with dead IDs.
    assert!(
        !lib.update_queue_stash_state(
            saved.id,
            write_input(&[TrackId(998), TrackId(999)], 0, 0, 4_000)
        )
        .await?
    );

    // 3. Partially-stale snapshot (`[998 (dead), 2 (live)]` while stored row was migrated to
    //    `[3, 2]`) preserves the migrated queue `[3, 2]` while updating Track 2's bookmark.
    assert!(
        lib.update_queue_stash_state(
            saved.id,
            write_input(&[TrackId(998), TrackId(2)], 1, 22_000, 4_500),
        )
        .await?
    );

    let intact = lib.get_queue_stash(saved.id).await?.expect("stash intact");
    assert_eq!(intact.queue, vec![TrackId(3), TrackId(2)]);
    assert_eq!(intact.current_index, 1);
    assert_eq!(intact.position_ms, 22_000);
    Ok(())
}
