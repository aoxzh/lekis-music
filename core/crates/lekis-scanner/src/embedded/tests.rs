#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::*;
use lofty::config::WriteOptions;
use lofty::id3::v2::{BinaryFrame, ExtendedTextFrame, FrameId, UnsynchronizedTextFrame};
use lofty::picture::{MimeType, Picture};
use lofty::tag::TagExt;
use lofty::TextEncoding;
use std::borrow::Cow;

fn flac_streaminfo_block(last: bool) -> Vec<u8> {
    let mut out = vec![if last { 0x80 } else { 0x00 }, 0, 0, 34];
    let mut info = [0u8; 34];
    info[..4].copy_from_slice(&[0x10, 0, 0x10, 0]);
    info[10..18].copy_from_slice(&[0x0a, 0xc4, 0x42, 0xf0, 0, 0, 0xac, 0x44]);
    out.extend_from_slice(&info);
    out
}

fn flac_block(block_type: u8, last: bool, payload: &[u8]) -> Vec<u8> {
    let len = payload.len();
    assert!(len < (1 << 24));
    let mut out = Vec::with_capacity(4 + len);
    out.push((if last { 0x80 } else { 0x00 }) | (block_type & 0x7f));
    out.push(((len >> 16) & 0xff) as u8);
    out.push(((len >> 8) & 0xff) as u8);
    out.push((len & 0xff) as u8);
    out.extend_from_slice(payload);
    out
}

fn flac_picture_payload(pic_type: u32, mime: &str, data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&pic_type.to_be_bytes());
    out.extend_from_slice(&(mime.len() as u32).to_be_bytes());
    out.extend_from_slice(mime.as_bytes());
    out.extend_from_slice(&0u32.to_be_bytes()); // description
    out.extend_from_slice(&100u32.to_be_bytes()); // width
    out.extend_from_slice(&100u32.to_be_bytes()); // height
    out.extend_from_slice(&24u32.to_be_bytes()); // depth
    out.extend_from_slice(&0u32.to_be_bytes()); // colors
    out.extend_from_slice(&(data.len() as u32).to_be_bytes());
    out.extend_from_slice(data);
    out
}

fn vorbis_comment_payload(entries: &[(&str, &str)]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&0u32.to_le_bytes()); // vendor
    out.extend_from_slice(&(entries.len() as u32).to_le_bytes());
    for (k, v) in entries {
        let pair = format!("{k}={v}");
        out.extend_from_slice(&(pair.len() as u32).to_le_bytes());
        out.extend_from_slice(pair.as_bytes());
    }
    out
}

fn build_flac(blocks: Vec<(u8, Vec<u8>)>, trailing_audio_bytes: usize) -> Vec<u8> {
    let mut flac = b"fLaC".to_vec();
    flac.extend_from_slice(&flac_streaminfo_block(blocks.is_empty()));
    let count = blocks.len();
    for (idx, (ty, payload)) in blocks.into_iter().enumerate() {
        flac.extend_from_slice(&flac_block(ty, idx + 1 == count, &payload));
    }
    flac.extend(std::iter::repeat_n(0xFFu8, trailing_audio_bytes));
    flac
}

fn whole_file(bytes: Vec<u8>) -> PartialFile {
    PartialFile {
        size: bytes.len() as u64,
        head: Bytes::from(bytes),
        tail: Bytes::new(),
    }
}

#[test]
fn flac_prefers_cover_front_over_back_and_reads_kuwo_and_extended_vorbis_lyrics() {
    let back = flac_picture_payload(4, "image/jpeg", b"back-cover");
    let front = flac_picture_payload(3, "image/jpeg", b"front-cover");
    let kuwo_lrc = "[kuwo:117]\r\n[ver:v1.0]\r\n[ti:白色恋人]\r\n[ar:游鸿明]\r\n[00:00.00]白色恋人";
    let vc = vorbis_comment_payload(&[
        ("TITLE", "白色恋人"),
        ("ARTIST", "游鸿明"),
        ("ALBUM", "诗人的眼泪"),
        ("LYRICS", kuwo_lrc),
    ]);
    let flac = build_flac(vec![(6, back), (6, front), (4, vc)], 64);

    let path = VfsPath::parse("白色恋人 - 游鸿明.flac").unwrap();
    let partial = whole_file(flac.clone());
    assert_eq!(
        read_cover_art(&path, &partial).unwrap().as_deref(),
        Some(b"front-cover".as_slice())
    );
    assert_eq!(
        read_lyrics(&path, &partial).unwrap().as_deref(),
        Some(kuwo_lrc)
    );

    // Extended Vorbis keys (SYNCEDLYRICS / LYRIC / LYRICS:chi) also resolve and prefer synced.
    for (key, value) in [
        ("SYNCEDLYRICS", "[00:05.00]synced line"),
        ("LYRIC", "plain singular lyric"),
        ("LYRICS:chi", "[00:08.50]中文歌词"),
        ("UNSYNCED LYRICS", "spaced unsynced"),
    ] {
        let vc = vorbis_comment_payload(&[("UNSYNCEDLYRICS", "plain fallback"), (key, value)]);
        let flac_ext = build_flac(vec![(4, vc)], 32);
        let got = read_lyrics(&path, &whole_file(flac_ext)).unwrap().unwrap();
        if looks_like_synced_lyrics(value) {
            assert_eq!(got, value, "synced key {key} must beat plain fallback");
        } else {
            assert!(!got.is_empty());
        }
    }
    let vc_only_lyric = vorbis_comment_payload(&[("LYRIC", "only singular lyric")]);
    let flac_lyric = build_flac(vec![(4, vc_only_lyric)], 32);
    assert_eq!(
        read_lyrics(&path, &whole_file(flac_lyric))
            .unwrap()
            .as_deref(),
        Some("only singular lyric")
    );
}

#[tokio::test]
async fn large_flac_picture_before_vorbis_comment_expands_vfs_window_for_cover_and_lyrics() {
    let big_cover = vec![0xABu8; 2_600_000];
    let pic = flac_picture_payload(3, "image/jpeg", &big_cover);
    let lrc = "[00:01.00]After big picture block";
    let vc = vorbis_comment_payload(&[("TITLE", "BigCover"), ("LYRICS", lrc)]);
    let flac = build_flac(vec![(6, pic), (4, vc)], 2_000_000);

    let dir = std::env::temp_dir().join(format!(
        "lekis-big-flac-embedded-{}-{}",
        std::process::id(),
        lekis_types::now_ms()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let disk_path = dir.join("big.flac");
    std::fs::write(&disk_path, &flac).unwrap();

    // 1. Direct local path reads cleanly without truncation.
    assert_eq!(
        read_cover_art_from_path(&disk_path).unwrap().as_deref(),
        Some(big_cover.as_slice())
    );
    assert_eq!(
        read_lyrics_from_path(&disk_path).unwrap().as_deref(),
        Some(lrc)
    );

    // 2. VFS read starting with a tiny 512 KiB head/tail window auto-expands via wanted_window.
    let vfs = lekis_vfs::local::LocalVfs::new(&dir).unwrap();
    let vfs_path = VfsPath::parse("big.flac").unwrap();
    let got_lyrics = read_vfs_lyrics(
        &vfs,
        &vfs_path,
        512 * 1024,
        256 * 1024,
        MAX_HEAD,
        None,
        None,
    )
    .await
    .unwrap();
    assert_eq!(got_lyrics.as_deref(), Some(lrc));

    let got_cover = read_vfs_cover_art(
        &vfs,
        &vfs_path,
        512 * 1024,
        256 * 1024,
        MAX_HEAD,
        None,
        None,
    )
    .await
    .unwrap();
    assert_eq!(got_cover.as_deref(), Some(big_cover.as_slice()));

    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn mp3_reads_sylt_txxx_and_skips_empty_uslt_and_dsf_reads_embedded_lyrics() {
    let mut mp3_frame = vec![0u8; 417];
    mp3_frame[..4].copy_from_slice(&[0xFF, 0xFB, 0x90, 0x00]);

    // MP3 with SYLT (millisecond timestamps) + plain USLT -> prefers SYLT LRC.
    let mut id3 = Id3v2Tag::default();
    let sylt = SynchronizedTextFrame::new(
        TextEncoding::UTF8,
        *b"eng",
        TimestampFormat::MS,
        SyncTextContentType::Lyrics,
        None,
        vec![
            (1_500, "First line".to_string()),
            (65_250, "Second line".to_string()),
        ],
    );
    let sylt_bytes = sylt.as_bytes(WriteOptions::new()).unwrap();
    id3.insert(Frame::Binary(BinaryFrame::new(
        FrameId::Valid(Cow::Borrowed("SYLT")),
        sylt_bytes,
    )));
    id3.insert(Frame::UnsynchronizedText(UnsynchronizedTextFrame::new(
        TextEncoding::UTF8,
        *b"eng",
        Cow::Borrowed(""),
        Cow::Borrowed("Plain fallback"),
    )));
    let mut mp3 = Vec::new();
    id3.dump_to(&mut mp3, WriteOptions::new()).unwrap();
    for _ in 0..3 {
        mp3.extend_from_slice(&mp3_frame);
    }
    let mp3_path = VfsPath::parse("song.mp3").unwrap();
    assert_eq!(
        read_lyrics(&mp3_path, &whole_file(mp3)).unwrap().as_deref(),
        Some("[00:01.50]First line\n[01:05.25]Second line")
    );

    // MP3 with empty USLT + TXXX:LYRICS -> reads TXXX:LYRICS.
    let mut id3_txxx = Id3v2Tag::default();
    id3_txxx.insert(Frame::UnsynchronizedText(UnsynchronizedTextFrame::new(
        TextEncoding::UTF8,
        *b"eng",
        Cow::Borrowed("empty"),
        Cow::Borrowed("   "),
    )));
    id3_txxx.insert(Frame::UserText(ExtendedTextFrame::new(
        TextEncoding::UTF8,
        Cow::Borrowed("LYRICS"),
        Cow::Borrowed("[00:02.00]From TXXX"),
    )));
    let mut mp3_txxx = Vec::new();
    id3_txxx
        .dump_to(&mut mp3_txxx, WriteOptions::new())
        .unwrap();
    for _ in 0..3 {
        mp3_txxx.extend_from_slice(&mp3_frame);
    }
    assert_eq!(
        read_lyrics(&mp3_path, &whole_file(mp3_txxx))
            .unwrap()
            .as_deref(),
        Some("[00:02.00]From TXXX")
    );

    // DSF with trailing ID3v2 APIC + USLT.
    let mut dsf_tag = Tag::new(TagType::Id3v2);
    dsf_tag.insert_text(ItemKey::UnsyncLyrics, "[00:03.00]DSF lyrics".into());
    dsf_tag.push_picture(
        Picture::unchecked(b"dsf-front".to_vec())
            .pic_type(PictureType::CoverFront)
            .mime_type(MimeType::Jpeg)
            .build(),
    );
    let mut id3_bytes = Vec::new();
    dsf_tag
        .dump_to(&mut id3_bytes, WriteOptions::new())
        .unwrap();
    let meta_offset: u64 = 92;
    let total_size = meta_offset + id3_bytes.len() as u64;
    let mut dsf = Vec::new();
    dsf.extend_from_slice(b"DSD ");
    dsf.extend_from_slice(&28u64.to_le_bytes());
    dsf.extend_from_slice(&total_size.to_le_bytes());
    dsf.extend_from_slice(&meta_offset.to_le_bytes());
    dsf.extend_from_slice(b"fmt ");
    dsf.extend_from_slice(&52u64.to_le_bytes());
    dsf.extend_from_slice(&1u32.to_le_bytes());
    dsf.extend_from_slice(&0u32.to_le_bytes());
    dsf.extend_from_slice(&2u32.to_le_bytes());
    dsf.extend_from_slice(&2u32.to_le_bytes());
    dsf.extend_from_slice(&2_822_400u32.to_le_bytes());
    dsf.extend_from_slice(&1u32.to_le_bytes());
    dsf.extend_from_slice(&2_822_400u64.to_le_bytes());
    dsf.extend_from_slice(&4096u32.to_le_bytes());
    dsf.extend_from_slice(&0u32.to_le_bytes());
    dsf.extend_from_slice(b"data");
    dsf.extend_from_slice(&12u64.to_le_bytes());
    assert_eq!(dsf.len() as u64, meta_offset);
    dsf.extend_from_slice(&id3_bytes);

    let dsf_path = VfsPath::parse("hi.dsf").unwrap();
    let dsf_partial = whole_file(dsf);
    assert_eq!(
        read_lyrics(&dsf_path, &dsf_partial).unwrap().as_deref(),
        Some("[00:03.00]DSF lyrics")
    );
    assert_eq!(
        read_cover_art(&dsf_path, &dsf_partial).unwrap().as_deref(),
        Some(b"dsf-front".as_slice())
    );

    // MP4/M4A with trailing `moov` containing `covr` + `©lyr` (via lofty Ilst).
    fn mp4_box(fourcc: &[u8; 4], body: &[u8]) -> Vec<u8> {
        let mut out = Vec::with_capacity(8 + body.len());
        out.extend_from_slice(&((8 + body.len()) as u32).to_be_bytes());
        out.extend_from_slice(fourcc);
        out.extend_from_slice(body);
        out
    }
    let mut lyr_data = vec![0, 0, 0, 1, 0, 0, 0, 0]; // UTF-8 data atom
    lyr_data.extend_from_slice(b"[00:07.00]MP4 embedded lyrics");
    let lyr_atom = mp4_box(b"\xa9lyr", &mp4_box(b"data", &lyr_data));
    let mut covr_data = vec![0, 0, 0, 13, 0, 0, 0, 0]; // JPEG data atom (type 13)
    covr_data.extend_from_slice(&[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
    let covr_atom = mp4_box(b"covr", &mp4_box(b"data", &covr_data));
    let mut ilst_body = Vec::new();
    ilst_body.extend_from_slice(&lyr_atom);
    ilst_body.extend_from_slice(&covr_atom);
    let ilst = mp4_box(b"ilst", &ilst_body);
    let mut meta_body = vec![0, 0, 0, 0]; // FullBox version/flags
    meta_body.extend_from_slice(&mp4_box(
        b"hdlr",
        &[
            0, 0, 0, 0, 0, 0, 0, 0, b'm', b'd', b'i', b'r', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        ],
    ));
    meta_body.extend_from_slice(&ilst);
    let moov = mp4_box(b"moov", &mp4_box(b"udta", &mp4_box(b"meta", &meta_body)));
    let mut mp4 = mp4_box(b"ftyp", b"M4A \x00\x00\x00\x00M4A mp42isom");
    mp4.extend_from_slice(&mp4_box(b"mdat", &vec![0u8; 256]));
    mp4.extend_from_slice(&moov);
    let m4a_path = VfsPath::parse("song.m4a").unwrap();
    let m4a_partial = whole_file(mp4);
    assert_eq!(
        read_lyrics(&m4a_path, &m4a_partial).unwrap().as_deref(),
        Some("[00:07.00]MP4 embedded lyrics")
    );
    assert_eq!(
        read_cover_art(&m4a_path, &m4a_partial).unwrap().as_deref(),
        Some([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10].as_slice())
    );
}
