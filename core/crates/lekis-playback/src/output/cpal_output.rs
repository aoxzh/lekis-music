//! 基于 cpal 的音频输出后端。
//!
//! Windows 上默认走 WASAPI 共享模式。共享模式的流由 cpal 驱动，f32 样本在这里转成设备格式。
//! 独占 / 比特完美（PLY-05）走 wasapi_exclusive：会话层调用 [`CpalOutput::plan_native`]
//! 协商格式，再调用 [`CpalOutput::start_native`] 打开真正的 WASAPI 独占流；那条链路完全不经过
//! 这个文件的 f32 回调。直接调用 [`AudioOutput::start`] 并传 [`OutputMode::Exclusive`] 时，
//! 因为没有原生样本源，会降级成共享模式并打日志。
//!
//! **实时线程规则**：cpal 的 data callback 里只做两件事——
//! 从 [`SampleSource`]（无锁环形缓冲的读端）`fill` 一块 f32，再逐样本转成设备采样格式。
//! 不分配内存（scratch 缓冲区在 `start()` 时预分配好并按块复用）、不加锁、不做 IO、不写日志。

use super::bitperfect::NativePlan;
use super::{AudioOutput, NativeSampleSource, OutputDevice, OutputMode, SampleSource};
use crate::decode::{NativeSampleFormat, PcmFormat};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, Sample, SampleFormat, SizedSample, SupportedStreamConfig};
use lekis_types::{ErrorCode, LekisError, Result};

/// 默认的 scratch 缓冲区帧数（约 8192 帧 ≈ 170 ms @48k，足够覆盖任何合理的回调块大小）。
const SCRATCH_FRAMES: usize = 8_192;

/// Android USB DAC 直出流（官方 `AAudio` + `setPreferredMixerAttributes`，或底层纯 Rust `usbfs`）。
#[cfg(target_os = "android")]
enum AndroidUsbStream {
    Aaudio(super::aaudio_direct::AaudioDirectStream),
    Usbfs(super::usb_uac::stream::UsbUacStream),
}

/// 绑定活跃 USB 流计数守卫的 Android USB 流包装：
/// 字段按声明顺序析构，`stream` 线程 `join()` 完成后才释放 `_active_guard`。
#[cfg(target_os = "android")]
struct ActiveAndroidUsbStream {
    stream: AndroidUsbStream,
    _active_guard: super::usb_direct::ActiveUsbStreamGuard,
}

#[cfg(target_os = "android")]
impl ActiveAndroidUsbStream {
    fn new(stream: AndroidUsbStream) -> Self {
        Self {
            stream,
            _active_guard: super::usb_direct::ActiveUsbStreamGuard::acquire(),
        }
    }
}

#[cfg(target_os = "android")]
impl AndroidUsbStream {
    fn packing(&self) -> super::NativePacking {
        match self {
            Self::Aaudio(s) => s.packing(),
            Self::Usbfs(s) => s.packing(),
        }
    }

    fn pause(&self) {
        match self {
            Self::Aaudio(s) => s.pause(),
            Self::Usbfs(s) => s.pause(),
        }
    }

    fn resume(&self) {
        match self {
            Self::Aaudio(s) => s.resume(),
            Self::Usbfs(s) => s.resume(),
        }
    }

    fn stop(&mut self) {
        match self {
            Self::Aaudio(s) => s.stop(),
            Self::Usbfs(s) => s.stop(),
        }
    }
}

/// cpal 输出后端。
pub struct CpalOutput {
    host: cpal::Host,
    stream: Option<cpal::Stream>,
    /// Windows 独占流（PLY-05）。COM 对象在它自己的音频线程里。
    #[cfg(windows)]
    wasapi: Option<super::wasapi_exclusive::WasapiExclusiveStream>,
    /// Android USB DAC 直出流（PLY-05：AAudio 混音器直出或纯 Rust `usbfs` UAC1/UAC2 直出）。
    #[cfg(target_os = "android")]
    usb: Option<ActiveAndroidUsbStream>,
    /// macOS CoreAudio 自动采样率切换与 Hog Mode 守卫（退出流时恢复原采样率并释放独占锁）。
    #[cfg(target_os = "macos")]
    coreaudio_rate: Option<super::macos_coreaudio::SampleRateGuard>,
    /// macOS CoreAudio 独占流使用的原生样本打包格式。
    #[cfg(target_os = "macos")]
    coreaudio_packing: Option<super::NativePacking>,
    /// Linux ALSA `hw:` 原生整数直出流（PLY-05）。
    #[cfg(target_os = "linux")]
    alsa: Option<super::linux_alsa::AlsaDirectStream>,
    playing: bool,
    /// 当前流实际使用的格式。
    format: Option<PcmFormat>,
    /// 当前流**实际**使用的模式。请求独占但失败时为 `Shared`。
    mode: OutputMode,
}

impl Default for CpalOutput {
    fn default() -> Self {
        Self::new()
    }
}

impl CpalOutput {
    /// 用默认主机（Windows: WASAPI，Linux: 编译期选择的后端）创建。
    pub fn new() -> Self {
        Self {
            host: cpal::default_host(),
            stream: None,
            #[cfg(windows)]
            wasapi: None,
            #[cfg(target_os = "android")]
            usb: None,
            #[cfg(target_os = "macos")]
            coreaudio_rate: None,
            #[cfg(target_os = "macos")]
            coreaudio_packing: None,
            #[cfg(target_os = "linux")]
            alsa: None,
            playing: false,
            format: None,
            mode: OutputMode::Shared,
        }
    }

    /// 当前流实际使用的格式。
    pub fn format(&self) -> Option<PcmFormat> {
        self.format
    }

    /// 当前流**实际**使用的模式（独占请求失败后会变成共享）。
    pub fn output_mode(&self) -> OutputMode {
        self.mode
    }

    /// 当前平台默认共享输出后端名称（无活跃流时的信号路径展示用）。
    pub fn default_backend_name() -> &'static str {
        cpal::default_host().id().name()
    }

    /// 当前流实际使用的输出后端名称（用于信号路径遥测）。
    pub fn backend_name(&self) -> &'static str {
        #[cfg(windows)]
        if self.wasapi.is_some() {
            return "WASAPI Exclusive";
        }
        #[cfg(target_os = "linux")]
        if self.alsa.is_some() {
            return "ALSA Direct";
        }
        #[cfg(target_os = "android")]
        if self.usb.is_some() {
            return "USB DAC Direct";
        }
        #[cfg(target_os = "macos")]
        if self.coreaudio_rate.is_some() {
            return "CoreAudio Hog";
        }
        self.host.id().name()
    }

    /// 当前流是否在播放。
    pub fn is_playing(&self) -> bool {
        self.playing
    }

    /// 当前独占流使用的样本容器（共享模式为 `None`）。
    pub fn native_packing(&self) -> Option<super::NativePacking> {
        #[cfg(windows)]
        {
            self.wasapi.as_ref().map(|stream| stream.packing())
        }
        #[cfg(target_os = "android")]
        {
            self.usb.as_ref().map(|active| active.stream.packing())
        }
        #[cfg(target_os = "linux")]
        {
            self.alsa.as_ref().map(|stream| stream.packing())
        }
        #[cfg(target_os = "macos")]
        {
            self.coreaudio_packing
        }
        #[cfg(not(any(
            windows,
            target_os = "android",
            target_os = "linux",
            target_os = "macos"
        )))]
        {
            None
        }
    }

    /// 事先算出「这份请求格式最终会用哪个设备格式」，但不打开流。
    ///
    /// 会话层需要在建环形缓冲**之前**就知道设备格式（缓冲里的样本是转换后的设备格式），
    /// 所以把协商拆出来单独可用。挑设备与协商都和 [`AudioOutput::start`] 走同一条路径，
    /// 因此这里的结果与真正 `start` 时返回的格式一致。
    pub fn plan_format(&self, device_id: Option<&str>, requested: PcmFormat) -> Result<PcmFormat> {
        // 采样率不在 USB 混音器列表里时，先告诉会话层要重采样到哪个整数倍，
        // 环形缓冲必须按这个率建，不能等开流之后才发现。
        #[cfg(target_os = "android")]
        if let Some(locked) = super::usb_direct::shared_lock_format(requested) {
            return Ok(locked);
        }
        let device = self.find_device(device_id)?;
        let cfg = Self::negotiate(&device, requested)?;
        Ok(PcmFormat {
            sample_rate: cfg.sample_rate(),
            channels: cfg.channels(),
        })
    }

    /// 协商 WASAPI 独占格式（PLY-05）。不会打开流，只查驱动。
    ///
    /// 返回 `Ok(None)` 表示本平台没有独占后端；`Err` 表示设备不接受该源格式。
    /// 非 Windows 平台始终返回 `Ok(None)`，调用方据此退回共享模式。
    #[cfg(windows)]
    pub fn plan_native(
        &self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        super::wasapi_exclusive::plan(device_id, requested, native).map(Some)
    }

    /// Android：USB DAC 直出（Android 14+ 比特完美混音器）。没开 / 没 USB 设备时 `Ok(None)`。
    #[cfg(target_os = "android")]
    pub fn plan_native(
        &self,
        _device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        super::usb_direct::plan_global(requested, native).map(|plan| plan.map(|p| p.native_plan()))
    }

    /// Linux：ALSA `hw:` 硬件直出原生整数采样格式协商（非硬件直出设备返回 `Ok(None)`）。
    #[cfg(target_os = "linux")]
    pub fn plan_native(
        &self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        super::linux_alsa::plan(device_id, requested, native)
    }

    /// macOS：CoreAudio Hog Mode + 硬件标称采样率切换独占协商（PLY-05）。
    #[cfg(target_os = "macos")]
    pub fn plan_native(
        &self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        let Some(&packing) = super::packing_candidates(native).first() else {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("CoreAudio exclusive does not support native format {native:?}"),
            ));
        };
        if !super::macos_coreaudio::supports_sample_rate(device_id, requested.sample_rate)? {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!(
                    "CoreAudio output device does not support {} Hz",
                    requested.sample_rate
                ),
            ));
        }
        let device = self.find_device(device_id)?;
        let supports_ch = device
            .supported_output_configs()
            .map(|mut ranges| ranges.any(|r| r.channels() == requested.channels))
            .unwrap_or(false)
            || device
                .default_output_config()
                .map(|cfg| cfg.channels() == requested.channels)
                .unwrap_or(false);
        if !supports_ch {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!(
                    "CoreAudio output device does not support {} channels",
                    requested.channels
                ),
            ));
        }
        Ok(Some(NativePlan {
            format: requested,
            packing,
        }))
    }

    /// 其他平台：没有原生 i32 比特完美后端。
    #[cfg(not(any(
        windows,
        target_os = "android",
        target_os = "linux",
        target_os = "macos"
    )))]
    pub fn plan_native(
        &self,
        _device_id: Option<&str>,
        _requested: PcmFormat,
        _native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        Ok(None)
    }

    /// 打开 WASAPI 独占流（PLY-05）。`source` 必须是左对齐 i32 / f32 位模式。
    #[cfg(windows)]
    pub fn start_native(
        &mut self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
        source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        self.stop()?;
        let stream = super::wasapi_exclusive::WasapiExclusiveStream::start(
            device_id, requested, native, source,
        )?;
        let format = stream.format();
        self.wasapi = Some(stream);
        self.playing = true;
        self.format = Some(format);
        self.mode = OutputMode::Exclusive;
        Ok(format)
    }

    /// Android：按协商结果走纯 Rust `usbfs` UAC1/UAC2 直出，或设置首选混音器属性并开 AAudio 流。
    /// 任何一步失败都清理状态并返回错误，会话层随后退回普通输出。
    #[cfg(target_os = "android")]
    pub fn start_native(
        &mut self,
        _device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
        source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        self.stop()?;
        let plan = super::usb_direct::prepare_global(requested, native)?;
        match plan.transport {
            super::usb_direct::UsbTransport::UsbHost {
                usb_device_id,
                stream_index,
            } => {
                let lease = super::usb_direct::current_uac_session_global()
                    .filter(|l| l.usb_device_id == usb_device_id)
                    .map(Ok)
                    .unwrap_or_else(|| {
                        super::usb_direct::ensure_uac_session_global(usb_device_id)
                    })?;
                let lease_arc: std::sync::Arc<dyn Send + Sync> = lease.clone();
                let started = {
                    let mut guard = lease.session.lock().unwrap_or_else(|p| p.into_inner());
                    guard.start_native(stream_index, plan.format.sample_rate, source, lease_arc)
                };
                match started {
                    Ok(stream) => {
                        let format = stream.format();
                        self.usb =
                            Some(ActiveAndroidUsbStream::new(AndroidUsbStream::Usbfs(stream)));
                        self.playing = true;
                        self.format = Some(format);
                        self.mode = OutputMode::Exclusive;
                        super::usb_direct::mark_active_global();
                        Ok(format)
                    }
                    Err(e) => {
                        super::usb_direct::mark_uac_failed_global(usb_device_id, &e.message);
                        Err(e)
                    }
                }
            }
            super::usb_direct::UsbTransport::AudioMixer => {
                match super::aaudio_direct::AaudioDirectStream::start(
                    plan.device_id,
                    plan.format,
                    plan.packing,
                    source,
                ) {
                    Ok(stream) => {
                        let format = stream.format();
                        self.usb = Some(ActiveAndroidUsbStream::new(AndroidUsbStream::Aaudio(
                            stream,
                        )));
                        self.playing = true;
                        self.format = Some(format);
                        self.mode = OutputMode::Exclusive;
                        super::usb_direct::mark_active_global();
                        Ok(format)
                    }
                    Err(e) => {
                        super::usb_direct::mark_failed_global(&e.message);
                        Err(e)
                    }
                }
            }
        }
    }

    /// Linux：打开 ALSA `hw:` 原生整数直出流（零重采样、零 `unsafe`）。
    #[cfg(target_os = "linux")]
    pub fn start_native(
        &mut self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
        source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        self.stop()?;
        let stream =
            super::linux_alsa::AlsaDirectStream::start(device_id, requested, native, source)?;
        let format = stream.format();
        self.alsa = Some(stream);
        self.playing = true;
        self.format = Some(format);
        self.mode = OutputMode::Exclusive;
        Ok(format)
    }

    /// macOS：获取 CoreAudio Hog Mode、切换硬件标称采样率并打开原生独占流（PLY-05）。
    ///
    /// `SampleRateGuard` 仅在 `stream.play()` 成功后才提交到 `self.coreaudio_rate`，
    /// 任意一步失败都会自动 drop 守卫并立即释放 Hog Mode 与恢复原采样率。
    #[cfg(target_os = "macos")]
    pub fn start_native(
        &mut self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
        source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        let Some(&packing) = super::packing_candidates(native).first() else {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("CoreAudio exclusive does not support native format {native:?}"),
            ));
        };
        self.stop()?;

        let Some(guard) =
            super::macos_coreaudio::acquire_exclusive(device_id, requested.sample_rate)?
        else {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "CoreAudio exclusive mode could not acquire Hog Mode or lock hardware sample rate",
            ));
        };

        let device = self.find_device(device_id)?;
        let cfg = Self::negotiate(&device, requested)?;
        let actual = PcmFormat {
            sample_rate: cfg.sample_rate(),
            channels: cfg.channels(),
        };
        if actual != requested {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!(
                    "CoreAudio stream opened at {} Hz / {} ch instead of requested {} Hz / {} ch",
                    actual.sample_rate, actual.channels, requested.sample_rate, requested.channels
                ),
            ));
        }

        let stream = Self::build_native_stream(&device, &cfg, native, source)?;
        stream
            .play()
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("cannot start stream: {e}")))?;

        tracing::info!(
            target: "playback::coreaudio",
            rate = actual.sample_rate,
            channels = actual.channels,
            sample_format = ?cfg.sample_format(),
            hog_mode = guard.hog_mode_active(),
            "CoreAudio exclusive stream started"
        );
        self.stream = Some(stream);
        self.coreaudio_rate = Some(guard);
        self.coreaudio_packing = Some(packing);
        self.playing = true;
        self.format = Some(actual);
        self.mode = OutputMode::Exclusive;
        Ok(actual)
    }

    /// 其他平台：没有原生 i32 比特完美后端。
    #[cfg(not(any(
        windows,
        target_os = "android",
        target_os = "linux",
        target_os = "macos"
    )))]
    pub fn start_native(
        &mut self,
        _device_id: Option<&str>,
        _requested: PcmFormat,
        _native: NativeSampleFormat,
        _source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        Err(LekisError::new(
            ErrorCode::Unsupported,
            "native exclusive output is not available on this platform",
        ))
    }

    /// 按 ID 找设备；找不到或没给就退回系统默认设备。
    fn find_device(&self, device_id: Option<&str>) -> Result<cpal::Device> {
        if let Some(id) = device_id {
            if let Ok(parsed) = id.parse::<cpal::DeviceId>() {
                if let Some(device) = self.host.device_by_id(&parsed) {
                    return Ok(device);
                }
            }
            tracing::warn!(
                target: "playback::output",
                device = %id,
                "requested output device not found, falling back to default"
            );
        }
        self.host
            .default_output_device()
            .ok_or_else(|| LekisError::new(ErrorCode::Unsupported, "no audio output device"))
    }

    /// 协商出一份流配置：优先满足请求的采样率 + 声道数，其次退到设备默认配置。
    fn negotiate(device: &cpal::Device, requested: PcmFormat) -> Result<SupportedStreamConfig> {
        let ranges = device.supported_output_configs().map_err(|e| {
            LekisError::new(
                ErrorCode::Unsupported,
                format!("cannot query output configs: {e}"),
            )
        })?;

        // 1) 完全匹配：声道数 + 采样率都对得上，优先 f32（免转换），其次 i16。
        let mut best: Option<(u8, SupportedStreamConfig)> = None;
        for range in ranges {
            if range.channels() != requested.channels || !range.contains_rate(requested.sample_rate)
            {
                continue;
            }
            let Some(cfg) = range.try_with_sample_rate(requested.sample_rate) else {
                continue;
            };
            let rank = match cfg.sample_format() {
                SampleFormat::F32 => 0u8,
                SampleFormat::I16 => 1,
                SampleFormat::I32 => 2,
                SampleFormat::U16 => 3,
                _ => 4,
            };
            if best.as_ref().map(|(r, _)| rank < *r).unwrap_or(true) {
                best = Some((rank, cfg));
            }
        }
        if let Some((_, cfg)) = best {
            return Ok(cfg);
        }

        // 2) 退而求其次：设备默认配置（采样率/声道数可能和请求不同，调用方需要重采样）。
        let cfg = device.default_output_config().map_err(|e| {
            LekisError::new(
                ErrorCode::Unsupported,
                format!("cannot get default output config: {e}"),
            )
        })?;
        tracing::warn!(
            target: "playback::output",
            requested_rate = requested.sample_rate,
            requested_channels = requested.channels,
            actual_rate = cfg.sample_rate(),
            actual_channels = cfg.channels(),
            "no exact output config match, using device default (resampling required)"
        );
        Ok(cfg)
    }

    /// 按配置建立并启动 cpal 流。
    fn build_stream(
        device: &cpal::Device,
        cfg: &SupportedStreamConfig,
        source: Box<dyn SampleSource>,
    ) -> Result<cpal::Stream> {
        let channels = usize::from(cfg.channels());
        let stream_cfg = cfg.config();
        // scratch 在实时线程之外分配好；回调里按块复用（不够就分多次 fill，绝不 realloc）。
        let mut scratch = vec![0.0f32; SCRATCH_FRAMES * channels];

        let format = cfg.sample_format();
        let result = match format {
            SampleFormat::F32 => build_typed::<f32>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::I16 => build_typed::<i16>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::I32 => build_typed::<i32>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::I8 => build_typed::<i8>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::U8 => build_typed::<u8>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::U16 => build_typed::<u16>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::U32 => build_typed::<u32>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            SampleFormat::F64 => build_typed::<f64>(
                device,
                &stream_cfg,
                source,
                std::mem::take(&mut scratch),
                channels,
            ),
            other => Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("unsupported sample format: {other:?}"),
            )),
        };
        result
    }

    /// macOS CoreAudio 独占链路：直接从左对齐 `i32` / `f32` 位模式源拉取样本写入 CoreAudio 流。
    #[cfg(target_os = "macos")]
    fn build_native_stream(
        device: &cpal::Device,
        cfg: &SupportedStreamConfig,
        native: NativeSampleFormat,
        mut source: Box<dyn NativeSampleSource>,
    ) -> Result<cpal::Stream> {
        let channels = usize::from(cfg.channels());
        let stream_cfg = cfg.config();
        let mut scratch = vec![0i32; SCRATCH_FRAMES * channels];
        let chunk = scratch.len().max(channels);

        match cfg.sample_format() {
            SampleFormat::F32 => device
                .build_output_stream(
                    stream_cfg,
                    move |data: &mut [f32], _info: &cpal::OutputCallbackInfo| {
                        let mut offset = 0usize;
                        while offset < data.len() {
                            let end = (offset + chunk).min(data.len());
                            let target = &mut scratch[..end - offset];
                            let filled = source.fill(target);
                            if filled < target.len() {
                                target[filled..].fill(0);
                            }
                            for (dst, &raw) in data[offset..end].iter_mut().zip(target.iter()) {
                                *dst = native_i32_to_f32(raw, native);
                            }
                            offset = end;
                        }
                    },
                    move |err| {
                        tracing::warn!(target: "playback::coreaudio", error = %err, "exclusive output stream error");
                    },
                    None,
                )
                .map_err(|e| {
                    LekisError::new(ErrorCode::Unsupported, format!("cannot open stream: {e}"))
                }),
            SampleFormat::I32 => device
                .build_output_stream(
                    stream_cfg,
                    move |data: &mut [i32], _info: &cpal::OutputCallbackInfo| {
                        let mut offset = 0usize;
                        while offset < data.len() {
                            let end = (offset + chunk).min(data.len());
                            let target = &mut scratch[..end - offset];
                            let filled = source.fill(target);
                            if filled < target.len() {
                                target[filled..].fill(0);
                            }
                            match native {
                                NativeSampleFormat::Int { .. } => {
                                    data[offset..end].copy_from_slice(target);
                                }
                                NativeSampleFormat::Float32 => {
                                    for (dst, &raw) in
                                        data[offset..end].iter_mut().zip(target.iter())
                                    {
                                        *dst = i32::from_sample(sanitize_output_sample(
                                            f32::from_bits(raw as u32),
                                        ));
                                    }
                                }
                            }
                            offset = end;
                        }
                    },
                    move |err| {
                        tracing::warn!(target: "playback::coreaudio", error = %err, "exclusive output stream error");
                    },
                    None,
                )
                .map_err(|e| {
                    LekisError::new(ErrorCode::Unsupported, format!("cannot open stream: {e}"))
                }),
            SampleFormat::I16 => device
                .build_output_stream(
                    stream_cfg,
                    move |data: &mut [i16], _info: &cpal::OutputCallbackInfo| {
                        let mut offset = 0usize;
                        while offset < data.len() {
                            let end = (offset + chunk).min(data.len());
                            let target = &mut scratch[..end - offset];
                            let filled = source.fill(target);
                            if filled < target.len() {
                                target[filled..].fill(0);
                            }
                            match native {
                                NativeSampleFormat::Int { .. } => {
                                    for (dst, &raw) in
                                        data[offset..end].iter_mut().zip(target.iter())
                                    {
                                        *dst = (raw >> 16) as i16;
                                    }
                                }
                                NativeSampleFormat::Float32 => {
                                    for (dst, &raw) in
                                        data[offset..end].iter_mut().zip(target.iter())
                                    {
                                        *dst = i16::from_sample(sanitize_output_sample(
                                            f32::from_bits(raw as u32),
                                        ));
                                    }
                                }
                            }
                            offset = end;
                        }
                    },
                    move |err| {
                        tracing::warn!(target: "playback::coreaudio", error = %err, "exclusive output stream error");
                    },
                    None,
                )
                .map_err(|e| {
                    LekisError::new(ErrorCode::Unsupported, format!("cannot open stream: {e}"))
                }),
            SampleFormat::F64 => device
                .build_output_stream(
                    stream_cfg,
                    move |data: &mut [f64], _info: &cpal::OutputCallbackInfo| {
                        let mut offset = 0usize;
                        while offset < data.len() {
                            let end = (offset + chunk).min(data.len());
                            let target = &mut scratch[..end - offset];
                            let filled = source.fill(target);
                            if filled < target.len() {
                                target[filled..].fill(0);
                            }
                            for (dst, &raw) in data[offset..end].iter_mut().zip(target.iter()) {
                                *dst = match native {
                                    NativeSampleFormat::Int { .. } => {
                                        f64::from(raw) / 2_147_483_648.0
                                    }
                                    NativeSampleFormat::Float32 => {
                                        f64::from(native_i32_to_f32(raw, native))
                                    }
                                };
                            }
                            offset = end;
                        }
                    },
                    move |err| {
                        tracing::warn!(target: "playback::coreaudio", error = %err, "exclusive output stream error");
                    },
                    None,
                )
                .map_err(|e| {
                    LekisError::new(ErrorCode::Unsupported, format!("cannot open stream: {e}"))
                }),
            other => Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("unsupported CoreAudio native sample format: {other:?}"),
            )),
        }
    }
}

/// 拦截 `NaN` / `±Inf` 并限幅到整数转换安全范围，防止非有限样本毒化 CoreAudio / WASAPI APO 混音器。
#[inline]
fn sanitize_output_sample(src: f32) -> f32 {
    if src.is_finite() {
        src.clamp(-1.0, 0.999_969)
    } else {
        0.0
    }
}

/// 将比特完美左对齐 `i32` / `f32` 位模式无损映射到 `f32`（16/24-bit 整数在 IEEE-754 f32 24 位尾数中精确表示）。
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
#[inline]
fn native_i32_to_f32(raw: i32, native: NativeSampleFormat) -> f32 {
    match native {
        NativeSampleFormat::Float32 => {
            let s = f32::from_bits(raw as u32);
            if s.is_finite() {
                s.clamp(-1.0, 1.0)
            } else {
                0.0
            }
        }
        NativeSampleFormat::Int { .. } => (f64::from(raw) / 2_147_483_648.0) as f32,
    }
}

/// 用具体的采样类型建流。回调里只做 fill + 逐样本转换。
fn build_typed<T>(
    device: &cpal::Device,
    config: &cpal::StreamConfig,
    mut source: Box<dyn SampleSource>,
    mut scratch: Vec<f32>,
    channels: usize,
) -> Result<cpal::Stream>
where
    T: SizedSample + FromSample<f32>,
{
    let chunk = scratch.len().max(channels);
    device
        .build_output_stream(
            *config,
            move |data: &mut [T], _info: &cpal::OutputCallbackInfo| {
                // 实时线程：不分配、不加锁、不 IO、不打日志。
                let mut offset = 0usize;
                while offset < data.len() {
                    let end = (offset + chunk).min(data.len());
                    let frames_slice = end - offset;
                    let target: &mut [f32] = &mut scratch[..frames_slice];
                    let filled = source.fill(target);
                    // fill 承诺补齐静音，但万一没补齐，这里兜底清零，避免设备播到旧数据。
                    if filled < target.len() {
                        for s in &mut target[filled..] {
                            *s = 0.0;
                        }
                    }
                    for (dst, src) in data[offset..end].iter_mut().zip(target.iter()) {
                        // 浮点 → 整型转换要求 |x| < 1.0，同时拦截 NaN / Inf 避免污染 OS 混音器。
                        let v = sanitize_output_sample(*src);
                        *dst = T::from_sample(v);
                    }
                    offset = end;
                }
            },
            move |err| {
                // 错误回调不在实时音频路径上，可以打日志。
                tracing::warn!(target: "playback::output", error = %err, "output stream error");
            },
            None,
        )
        .map_err(|e| LekisError::new(ErrorCode::Unsupported, format!("cannot open stream: {e}")))
}

impl AudioOutput for CpalOutput {
    fn devices(&self) -> Result<Vec<OutputDevice>> {
        if !cpal::Host::is_available() {
            tracing::debug!(target: "playback::output", "no audio host available");
            return Ok(Vec::new());
        }
        // 列出设备失败（headless / 服务里没有音频会话）不算错误：返回空列表让上层优雅降级。
        let default_id = self
            .host
            .default_output_device()
            .and_then(|d| d.id().ok())
            .map(|id| id.to_string());

        let devices = match self.host.output_devices() {
            Ok(devices) => devices,
            Err(e) => {
                tracing::debug!(target: "playback::output", error = %e, "cannot enumerate output devices");
                return Ok(Vec::new());
            }
        };

        let mut out = Vec::new();
        // Windows 上还要探测哪些 endpoint 能开独占（PLY-05）。raw_ids 与 out 一一对应。
        #[cfg(windows)]
        let mut raw_ids = Vec::new();
        for device in devices {
            let id = match device.id() {
                Ok(id) => id.to_string(),
                Err(e) => {
                    tracing::debug!(target: "playback::output", error = %e, "device has no id");
                    continue;
                }
            };
            let name = match device.description() {
                Ok(desc) => desc.name().to_string(),
                Err(_) => id.clone(),
            };
            #[cfg(windows)]
            raw_ids.push(super::wasapi_exclusive::raw_device_id(&id));
            out.push(OutputDevice {
                is_default: default_id.as_deref() == Some(id.as_str()),
                #[cfg(target_os = "linux")]
                supports_exclusive: super::linux_alsa::is_hw_direct_device(&id, &name),
                #[cfg(target_os = "macos")]
                supports_exclusive: true,
                #[cfg(not(any(target_os = "linux", target_os = "macos")))]
                supports_exclusive: false,
                id,
                name,
            });
        }

        #[cfg(windows)]
        {
            let supported = super::wasapi_exclusive::probe_exclusive_support(&raw_ids);
            for (device, exclusive) in out.iter_mut().zip(supported) {
                device.supports_exclusive = exclusive;
            }
        }

        Ok(out)
    }

    fn start(
        &mut self,
        device_id: Option<&str>,
        requested: PcmFormat,
        mode: OutputMode,
        source: Box<dyn SampleSource>,
    ) -> Result<PcmFormat> {
        if requested.sample_rate == 0 || requested.channels == 0 {
            return Err(LekisError::invalid("invalid requested pcm format"));
        }
        // 换设备/换歌时先干净地关掉旧流。
        self.stop()?;
        let mut source = source;

        // 这个入口只接收 f32 样本源，没有原生格式可直送；独占请求在这里没有意义。
        // 会话层会在有原生格式时先走 `start_native`。走到这里说明必须降级。
        #[cfg(target_os = "macos")]
        let mut coreaudio_guard = if mode == OutputMode::Exclusive {
            match super::macos_coreaudio::acquire_exclusive(device_id, requested.sample_rate) {
                Ok(guard) => guard,
                Err(err) => {
                    tracing::warn!(
                        target: "playback::coreaudio",
                        error = %err,
                        "CoreAudio exclusive/sample-rate switch failed; using shared mode"
                    );
                    None
                }
            }
        } else {
            None
        };
        #[cfg(target_os = "linux")]
        let actual_mode = if mode == OutputMode::Exclusive {
            let is_hw = device_id
                .map(|id| super::linux_alsa::is_hw_direct_device(id, id))
                .unwrap_or(false);
            if is_hw {
                OutputMode::Exclusive
            } else {
                OutputMode::Shared
            }
        } else {
            mode
        };
        #[cfg(not(any(target_os = "macos", target_os = "linux")))]
        let actual_mode = if mode == OutputMode::Exclusive {
            tracing::warn!(
                target: "playback::output",
                "no native sample source for exclusive output, falling back to shared mode"
            );
            OutputMode::Shared
        } else {
            mode
        };

        // Android：文件采样率不在混音器列表里时，锁到最小整数倍并自己开 AAudio，
        // 避免 HAL 把 DAC 开到它的最高采样率。若某个容器（如 PCM_I32）被 AAudio 拒绝，
        // 在同一锁定采样率上顺次重试更窄容器，全部失败才清掉首选属性走普通共享流。
        #[cfg(target_os = "android")]
        {
            let candidates = super::usb_direct::shared_lock_candidates_global(requested);
            if candidates.is_empty() {
                super::usb_direct::on_shared_output_global();
            } else {
                let mut last_error: Option<LekisError> = None;
                for plan in candidates {
                    if let Err(err) =
                        super::usb_direct::activate_shared_lock_global(requested, &plan)
                    {
                        last_error = Some(err);
                        continue;
                    }
                    let opened = match plan.transport {
                        super::usb_direct::UsbTransport::UsbHost {
                            usb_device_id,
                            stream_index,
                        } => {
                            let lease_res = super::usb_direct::current_uac_session_global()
                                .filter(|l| l.usb_device_id == usb_device_id)
                                .map(Ok)
                                .unwrap_or_else(|| {
                                    super::usb_direct::ensure_uac_session_global(usb_device_id)
                                });
                            match lease_res {
                                Ok(lease) => {
                                    let lease_arc: std::sync::Arc<dyn Send + Sync> = lease.clone();
                                    let mut guard =
                                        lease.session.lock().unwrap_or_else(|p| p.into_inner());
                                    guard
                                        .start_f32(
                                            stream_index,
                                            plan.format.sample_rate,
                                            source,
                                            lease_arc,
                                        )
                                        .map(|s| (s.format(), AndroidUsbStream::Usbfs(s)))
                                }
                                Err(error) => Err(super::aaudio_direct::RateLockError {
                                    error,
                                    source: Some(source),
                                }),
                            }
                        }
                        super::usb_direct::UsbTransport::AudioMixer => {
                            super::aaudio_direct::AaudioDirectStream::start_f32(
                                plan.device_id,
                                plan.format,
                                plan.packing,
                                source,
                            )
                            .map(|s| (s.format(), AndroidUsbStream::Aaudio(s)))
                        }
                    };
                    match opened {
                        Ok((format, stream)) => {
                            self.usb = Some(ActiveAndroidUsbStream::new(stream));
                            self.playing = true;
                            self.format = Some(format);
                            self.mode = OutputMode::Shared;
                            super::usb_direct::mark_active_global();
                            return Ok(format);
                        }
                        Err(failure) => {
                            if let super::usb_direct::UsbTransport::UsbHost {
                                usb_device_id, ..
                            } = plan.transport
                            {
                                super::usb_direct::mark_uac_failed_global(
                                    usb_device_id,
                                    &failure.error.message,
                                );
                            }
                            tracing::warn!(
                                target: "playback::usb",
                                rate = plan.format.sample_rate,
                                packing = ?plan.packing,
                                error = %failure.error,
                                "USB sample-rate lock container rejected; trying next candidate"
                            );
                            last_error = Some(failure.error);
                            match failure.source {
                                Some(recovered) => source = recovered,
                                None => {
                                    let err = last_error.unwrap_or_else(|| {
                                        LekisError::internal("USB rate-lock dropped sample source")
                                    });
                                    super::usb_direct::mark_failed_global(&err.message);
                                    return Err(err);
                                }
                            }
                        }
                    }
                }
                if let Some(err) = last_error {
                    tracing::warn!(
                        target: "playback::usb",
                        error = %err,
                        "all USB sample-rate lock containers rejected; opening normal shared stream"
                    );
                    super::usb_direct::mark_failed_global(&err.message);
                }
            }
        }

        let device = self.find_device(device_id)?;
        let cfg = Self::negotiate(&device, requested)?;
        let actual = PcmFormat {
            sample_rate: cfg.sample_rate(),
            channels: cfg.channels(),
        };
        #[cfg(target_os = "macos")]
        let actual_mode = if coreaudio_guard.as_ref().is_some_and(|g| g.is_exclusive())
            && actual.sample_rate == requested.sample_rate
        {
            OutputMode::Exclusive
        } else {
            coreaudio_guard = None;
            OutputMode::Shared
        };
        // 若实际协商出的格式与规划格式不同（例如 Android USB 锁频回退或 macOS 率切换后），
        // 同步更新 RingSource 的采样率与声道数（FadeRamp / SpectrumTap / playout_origin_us）。
        source.update_format(actual);
        let stream = Self::build_stream(&device, &cfg, source)?;
        stream
            .play()
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("cannot start stream: {e}")))?;

        tracing::debug!(
            target: "playback::output",
            rate = actual.sample_rate,
            channels = actual.channels,
            sample_format = ?cfg.sample_format(),
            mode = ?actual_mode,
            "output stream started"
        );
        self.stream = Some(stream);
        #[cfg(target_os = "macos")]
        {
            self.coreaudio_rate = coreaudio_guard;
            self.coreaudio_packing = None;
        }
        self.playing = true;
        self.format = Some(actual);
        self.mode = actual_mode;
        Ok(actual)
    }

    fn start_native(
        &mut self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
        source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        // 显式调用固有方法：它负责真正的 WASAPI 独占流；trait 方法只是让
        // `Box<dyn AudioOutput>` / 测试工厂也能走同一条入口。
        CpalOutput::start_native(self, device_id, requested, native, source)
    }

    fn output_mode(&self) -> OutputMode {
        CpalOutput::output_mode(self)
    }

    fn backend_name(&self) -> &'static str {
        CpalOutput::backend_name(self)
    }

    fn pause(&mut self) -> Result<()> {
        #[cfg(windows)]
        if let Some(stream) = self.wasapi.as_ref() {
            if self.playing {
                stream.pause();
                self.playing = false;
            }
            return Ok(());
        }
        #[cfg(target_os = "android")]
        if let Some(active) = self.usb.as_ref() {
            if self.playing {
                active.stream.pause();
                self.playing = false;
            }
            return Ok(());
        }
        #[cfg(target_os = "linux")]
        if let Some(stream) = self.alsa.as_ref() {
            if self.playing {
                stream.pause();
                self.playing = false;
            }
            return Ok(());
        }
        if let Some(stream) = &self.stream {
            if self.playing {
                stream.pause().map_err(|e| {
                    LekisError::new(ErrorCode::Io, format!("cannot pause stream: {e}"))
                })?;
                self.playing = false;
            }
        }
        Ok(())
    }

    fn resume(&mut self) -> Result<()> {
        #[cfg(windows)]
        if let Some(stream) = self.wasapi.as_ref() {
            if !self.playing {
                stream.resume();
                self.playing = true;
            }
            return Ok(());
        }
        #[cfg(target_os = "android")]
        if let Some(active) = self.usb.as_ref() {
            if !self.playing {
                active.stream.resume();
                self.playing = true;
            }
            return Ok(());
        }
        #[cfg(target_os = "linux")]
        if let Some(stream) = self.alsa.as_ref() {
            if !self.playing {
                stream.resume();
                self.playing = true;
            }
            return Ok(());
        }
        if let Some(stream) = &self.stream {
            if !self.playing {
                stream.play().map_err(|e| {
                    LekisError::new(ErrorCode::Io, format!("cannot resume stream: {e}"))
                })?;
                self.playing = true;
            }
        }
        Ok(())
    }

    fn stop(&mut self) -> Result<()> {
        // cpal 没有 stop()：丢掉 Stream 就停掉并释放设备。
        if let Some(stream) = self.stream.take() {
            let _ = stream.pause();
            drop(stream);
        }
        #[cfg(windows)]
        if let Some(mut stream) = self.wasapi.take() {
            stream.stop();
        }
        // 只关流；首选混音器属性与 usbfs 会话留着，下一首可直接切换采样率（关闭开关 / 改走普通输出时才归还）。
        #[cfg(target_os = "android")]
        if let Some(mut active) = self.usb.take() {
            active.stream.stop();
        }
        #[cfg(target_os = "macos")]
        {
            self.coreaudio_rate = None;
            self.coreaudio_packing = None;
        }
        #[cfg(target_os = "linux")]
        if let Some(mut stream) = self.alsa.take() {
            stream.stop();
        }
        self.playing = false;
        self.format = None;
        self.mode = OutputMode::Shared;
        Ok(())
    }
}

impl CpalOutput {
    /// 判断某个采样格式能否被本后端打开（供测试/诊断用）。
    pub fn is_supported_format(format: SampleFormat) -> bool {
        matches!(
            format,
            SampleFormat::F32
                | SampleFormat::F64
                | SampleFormat::I8
                | SampleFormat::I16
                | SampleFormat::I32
                | SampleFormat::U8
                | SampleFormat::U16
                | SampleFormat::U32
        )
    }
}

/// 编译期确认 `cpal::Sample` 的 `EQUILIBRIUM` 可用（用于文档/测试里的静音值）。
#[allow(dead_code)]
fn silence<T: Sample>() -> T {
    T::EQUILIBRIUM
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    /// headless / CI 环境：`devices()` 必须返回 `Ok`（空列表），绝不能 panic。
    /// 真机上 `supports_exclusive` 由驱动探测决定，不能再硬编码 false。
    #[test]
    fn devices_never_panics() {
        let out = CpalOutput::new();
        match out.devices() {
            Ok(list) => {
                for d in list {
                    assert!(!d.id.is_empty());
                    assert!(!d.name.is_empty());
                }
            }
            Err(e) => panic!("devices() 不应该返回错误：{e}"),
        }
    }

    /// 没有设备时 `start()` 必须返回 Unsupported，而不是 panic。
    #[test]
    fn start_without_device_is_unsupported() {
        let mut out = CpalOutput::new();
        if !out.devices().map(|d| d.is_empty()).unwrap_or(true) {
            // 机器有设备，这个用例不适用（真的开流会有声音，测试里不启动）。
            return;
        }
        let source: Box<dyn SampleSource> =
            Box::new(super::super::ring_source::ring_buffer(4096, 2).1);
        let err = out
            .start(
                None,
                PcmFormat {
                    sample_rate: 44_100,
                    channels: 2,
                },
                OutputMode::Shared,
                source,
            )
            .expect_err("没有设备时必须报错");
        assert_eq!(err.code, ErrorCode::Unsupported);
    }

    #[test]
    fn clamps_and_converts_f32_to_i16() {
        // 与 build_typed 里同样的转换路径：1.0 不能溢出成负数，NaN / Inf 必须被归零。
        let v = sanitize_output_sample(1.0f32);
        let s: i16 = i16::from_sample(v);
        assert!(s > 32_000, "i16 = {s}");
        let v = sanitize_output_sample(-1.0f32);
        let s: i16 = i16::from_sample(v);
        assert!(s <= -32_000, "i16 = {s}");

        assert_eq!(sanitize_output_sample(f32::NAN), 0.0);
        assert_eq!(sanitize_output_sample(f32::INFINITY), 0.0);
        assert_eq!(sanitize_output_sample(f32::NEG_INFINITY), 0.0);
        assert_eq!(
            native_i32_to_f32(f32::NAN.to_bits() as i32, NativeSampleFormat::Float32),
            0.0
        );
        // 24-bit integer left-aligned in i32 converts losslessly to f32.
        let sample_24 = 0x0040_0000i32 << 8; // +0.5 full scale
        assert!(
            (native_i32_to_f32(sample_24, NativeSampleFormat::Int { bits: 24 }) - 0.5).abs() < 1e-7
        );
    }
}
