//! 局域网遥控（Connect）与媒体投放（Chromecast / DLNA）领域服务（共享基础设施层）。

use crate::cast::{CastDevice, CastPlaybackState, DlnaReceiverStatus};
use crate::connect::{
    ConnectDevice, ConnectListener, ConnectSettings, ConnectStartOptions, Control, PairStart,
    PairedPeer, QueueReport, RemoteState, RemoteTrack,
};
use crate::LekisCore;
use lekis_types::{Result, TrackId};
use std::sync::Arc;

/// 媒体投放（Chromecast / DLNA）与局域网设备互联（Connect）领域服务。
#[derive(Clone, Copy)]
pub struct CastService<'a> {
    core: &'a LekisCore,
}

impl<'a> CastService<'a> {
    pub(crate) fn new(core: &'a LekisCore) -> Self {
        Self { core }
    }

    // ---- Chromecast / DLNA 投放 ----

    /// 扫描局域网里的 Chromecast 与 DLNA / UPnP 音箱、功放。
    pub async fn discover(&self, timeout_ms: u32) -> Result<Vec<CastDevice>> {
        self.core.cast_discover(timeout_ms).await
    }

    /// 把指定曲目投放到 Chromecast 或 DLNA 设备播放，成功后暂停本机播放。
    pub async fn play_track(
        &self,
        device: CastDevice,
        track_id: TrackId,
        position_ms: u64,
    ) -> Result<CastPlaybackState> {
        self.core
            .cast_play_track(device, track_id, position_ms)
            .await
    }

    /// 暂停当前投放播放。
    pub async fn pause(&self) -> Result<()> {
        self.core.cast_pause().await
    }

    /// 恢复当前投放播放。
    pub async fn resume(&self) -> Result<()> {
        self.core.cast_resume().await
    }

    /// 投放进度跳转（毫秒）。
    pub async fn seek(&self, position_ms: u64) -> Result<()> {
        self.core.cast_seek(position_ms).await
    }

    /// 投放队列切到下一首。
    pub async fn next(&self) -> Result<CastPlaybackState> {
        self.core.cast_next().await
    }

    /// 投放队列切到上一首。
    pub async fn previous(&self) -> Result<CastPlaybackState> {
        self.core.cast_previous().await
    }

    /// 设置投放设备音量（`0.0..=1.0`）。
    pub async fn set_volume(&self, volume: f32) -> Result<()> {
        self.core.cast_set_volume(volume).await
    }

    /// 停止并断开当前投放会话。
    pub async fn stop(&self) -> Result<()> {
        self.core.cast_stop().await
    }

    /// 查询当前投放会话状态。
    pub async fn status(&self) -> Result<Option<CastPlaybackState>> {
        self.core.cast_status().await
    }

    /// 启动本机 DLNA MediaRenderer 接收端（CST-04）。
    pub async fn start_dlna_receiver(&self, friendly_name: String) -> Result<DlnaReceiverStatus> {
        self.core.start_dlna_receiver(friendly_name).await
    }

    /// 停止本机 DLNA MediaRenderer 接收端（CST-04）。
    pub async fn stop_dlna_receiver(&self) -> Result<()> {
        self.core.stop_dlna_receiver().await
    }

    /// 查询本机 DLNA MediaRenderer 接收端状态（CST-04）。
    pub async fn dlna_receiver_status(&self) -> Result<DlnaReceiverStatus> {
        self.core.dlna_receiver_status().await
    }

    // ---- Lekis Connect 局域网互联 ----

    /// 注册 Connect 事件监听者。
    pub fn add_connect_listener(&self, listener: Arc<dyn ConnectListener>) {
        self.core.add_connect_listener(listener);
    }

    /// 启动 Connect 局域网服务。
    pub async fn connect_start(&self, options: ConnectStartOptions) -> Result<u16> {
        self.core.connect_start(options).await
    }

    /// 停止 Connect 局域网服务。
    pub async fn connect_stop(&self) -> Result<()> {
        self.core.connect_stop().await
    }

    /// 当前 Connect 监听端口（0 表示未启动）。
    pub fn connect_port(&self) -> u16 {
        self.core.connect_port()
    }

    /// 获取 Connect 设置。
    pub async fn connect_settings(&self) -> Result<ConnectSettings> {
        self.core.connect_settings().await
    }

    /// 保存 Connect 设置。
    pub async fn connect_set_settings(&self, settings: ConnectSettings) -> Result<()> {
        self.core.connect_set_settings(settings).await
    }

    /// 当前发现的局域网设备列表。
    pub fn connect_devices(&self) -> Vec<ConnectDevice> {
        self.core.connect_devices()
    }

    /// 已配对设备列表。
    pub fn connect_paired_devices(&self) -> Vec<PairedPeer> {
        self.core.connect_paired_devices()
    }

    /// 手动按主机与端口添加设备。
    pub async fn connect_add_device(&self, host: String, port: u16) -> Result<ConnectDevice> {
        self.core.connect_add_device(host, port).await
    }

    /// 发起与目标设备的配对。
    pub async fn connect_pair(&self, device_id: String) -> Result<PairStart> {
        self.core.connect_pair(device_id).await
    }

    /// 提交 6 位配对码完成配对。
    pub async fn connect_pair_confirm(&self, device_id: String, code: String) -> Result<()> {
        self.core.connect_pair_confirm(device_id, code).await
    }

    /// 取消进行中的配对。
    pub async fn connect_pair_cancel(&self, device_id: String) {
        self.core.connect_pair_cancel(device_id);
    }

    /// 忘记已配对设备。
    pub async fn connect_forget(&self, device_id: String) -> Result<()> {
        self.core.connect_forget(device_id).await
    }

    /// 断开与远端设备的控制连接。
    pub async fn connect_disconnect(&self, device_id: String) -> Result<()> {
        self.core.connect_disconnect(device_id).await
    }

    /// 查询远端设备播放状态。
    pub async fn connect_remote_state(&self, device_id: String) -> Result<RemoteState> {
        self.core.connect_remote_state(device_id).await
    }

    /// 向远端设备发送播放控制指令。
    pub async fn connect_control(&self, device_id: String, action: Control) -> Result<()> {
        self.core.connect_control(device_id, action).await
    }

    /// 查询远端设备播放队列。
    pub async fn connect_remote_queue(
        &self,
        device_id: String,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<RemoteTrack>> {
        self.core
            .connect_remote_queue(device_id, offset, limit)
            .await
    }

    /// 获取远端设备当前曲目的封面。
    pub async fn connect_remote_artwork(
        &self,
        device_id: String,
        track_id: i64,
        uid: Option<String>,
    ) -> Result<Option<Vec<u8>>> {
        self.core
            .connect_remote_artwork(device_id, track_id, uid)
            .await
    }

    /// 把当前队列与播放进度转移到目标设备。
    pub async fn connect_transfer(
        &self,
        device_id: String,
        pause_local: bool,
    ) -> Result<QueueReport> {
        self.core.connect_transfer(device_id, pause_local).await
    }

    /// 在目标设备上播放指定曲目列表。
    pub async fn connect_play_on(
        &self,
        device_id: String,
        tracks: Vec<TrackId>,
        start: u32,
        position_ms: u64,
        play: bool,
    ) -> Result<QueueReport> {
        self.core
            .connect_play_on(device_id, tracks, start, position_ms, play)
            .await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};

    #[tokio::test]
    async fn cast_idle_session_controls_return_not_found_and_connect_settings_roundtrip(
    ) -> Result<()> {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-cast-svc-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        std::fs::create_dir_all(&dir).expect("mkdir");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let cast = core.cast();

        assert!(cast.status().await?.is_none());
        assert_eq!(
            cast.next().await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );
        assert_eq!(
            cast.previous().await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );
        assert_eq!(
            cast.pause().await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );
        assert_eq!(
            cast.resume().await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );
        assert_eq!(
            cast.seek(5_000).await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );

        cast.connect_set_settings(ConnectSettings {
            device_name: "Studio Mac".into(),
            allow_control: false,
        })
        .await?;
        let loaded = cast.connect_settings().await?;
        assert_eq!(loaded.device_name, "Studio Mac");
        assert!(!loaded.allow_control);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
