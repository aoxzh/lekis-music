//! 10 段图形均衡器、参数均衡器（PEQ / AutoEQ 导入）与按输出设备自动切换的 EQ 配置模型（PLY-04）。
//!
//! 设置值存在资料库的通用设置表里：
//! - `playback.eq.enabled` / `playback.eq.preamp` / `playback.eq.bands` / `playback.eq.preset`：全局 10 段 GEQ；
//! - `playback.eq.peq`：全局参数均衡器（PEQ）JSON；
//! - `playback.eq.device_profiles`：按输出设备 ID 映射的独立 EQ 配置表 JSON（切换耳机 / DAC 时自动切换）。

use lekis_playback::eq::{
    clamp_peq_gain_db, parse_autoeq_parametric_eq as parse_playback_autoeq, PeqFilter,
    PeqFilterKind, PeqSettings, MAX_PEQ_FILTERS,
};
pub use lekis_playback::EqPresetCategory;
use lekis_playback::{EqPreset, EqSettings, BAND_COUNT, MAX_GAIN_DB, MIN_GAIN_DB};
use lekis_types::Result;

/// 资料库设置键：全局参数均衡器（PEQ）JSON。
pub const SETTING_PEQ: &str = "playback.eq.peq";

/// 资料库设置键：按输出设备 ID 存储的 EQ 配置表 JSON。
pub const SETTING_DEVICE_EQ_PROFILES: &str = "playback.eq.device_profiles";

/// 系统默认输出设备在 `DeviceEqProfile.device_id` 中使用的固定键。
pub const SYSTEM_DEFAULT_DEVICE_EQ_ID: &str = "__system_default__";

/// 把输出设备 ID 规范化成设备专属 EQ 表的查找键：`None` 或空串映射到 [`SYSTEM_DEFAULT_DEVICE_EQ_ID`]。
pub fn normalize_device_eq_id(device_id: Option<&str>) -> &str {
    device_id
        .map(str::trim)
        .filter(|id| !id.is_empty())
        .unwrap_or(SYSTEM_DEFAULT_DEVICE_EQ_ID)
}

/// 10 段图形均衡器设置（给 UI / FFI 用的可序列化模型）。
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct EqualizerSettings {
    /// 是否启用。
    pub enabled: bool,
    /// 全局前级增益（dB，-12..=+12）。
    pub preamp_db: f32,
    /// 10 段增益（dB，顺序见 [`lekis_playback::BAND_FREQUENCIES_HZ`]）。
    pub bands_db: Vec<f32>,
    /// 当前选择的预设 ID；`None` 表示自定义 / 平直。
    pub preset: Option<String>,
}

impl Default for EqualizerSettings {
    fn default() -> Self {
        Self {
            enabled: false,
            preamp_db: 0.0,
            bands_db: vec![0.0; BAND_COUNT],
            preset: None,
        }
    }
}

impl EqualizerSettings {
    /// 钳制所有增益和 preamp，保证频段数正好是 10，并清理空预设 ID。
    pub fn sanitized(mut self) -> Self {
        self.preamp_db = clamp_db(self.preamp_db);
        if !self.preamp_db.is_finite() {
            self.preamp_db = 0.0;
        }
        if self.bands_db.len() > BAND_COUNT {
            self.bands_db.truncate(BAND_COUNT);
        }
        while self.bands_db.len() < BAND_COUNT {
            self.bands_db.push(0.0);
        }
        for gain in &mut self.bands_db {
            *gain = clamp_db(*gain);
        }
        if self
            .preset
            .as_deref()
            .map(|id| id.trim().is_empty())
            .unwrap_or(true)
        {
            self.preset = None;
        } else if let Some(id) = self.preset.as_mut() {
            *id = id.trim().to_string();
        }
        self
    }

    /// 转成播放引擎的 DSP 参数。
    pub fn to_playback(&self) -> EqSettings {
        EqSettings::new(self.enabled, self.preamp_db, &self.bands_db)
    }

    /// 从播放引擎参数构造（诊断 / 回读用）。
    pub fn from_playback(settings: EqSettings, preset: Option<String>) -> Self {
        Self {
            enabled: settings.enabled,
            preamp_db: settings.preamp_db,
            bands_db: settings.bands_db.to_vec(),
            preset,
        }
    }
}

/// 可序列化的参数均衡器滤波器类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ParametricEqFilterKind {
    /// 峰值滤波器（PK）。
    Peaking,
    /// 低频搁架（LS / LSC）。
    LowShelf,
    /// 高频搁架（HS / HSC）。
    HighShelf,
    /// 低通（LP / LPQ）。
    LowPass,
    /// 高通（HP / HPQ）。
    HighPass,
}

impl From<PeqFilterKind> for ParametricEqFilterKind {
    fn from(k: PeqFilterKind) -> Self {
        match k {
            PeqFilterKind::Peaking => Self::Peaking,
            PeqFilterKind::LowShelf => Self::LowShelf,
            PeqFilterKind::HighShelf => Self::HighShelf,
            PeqFilterKind::LowPass => Self::LowPass,
            PeqFilterKind::HighPass => Self::HighPass,
        }
    }
}

impl From<ParametricEqFilterKind> for PeqFilterKind {
    fn from(k: ParametricEqFilterKind) -> Self {
        match k {
            ParametricEqFilterKind::Peaking => Self::Peaking,
            ParametricEqFilterKind::LowShelf => Self::LowShelf,
            ParametricEqFilterKind::HighShelf => Self::HighShelf,
            ParametricEqFilterKind::LowPass => Self::LowPass,
            ParametricEqFilterKind::HighPass => Self::HighPass,
        }
    }
}

/// 可序列化的单段参数均衡器滤波器。
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct ParametricEqFilter {
    /// 是否启用。
    pub enabled: bool,
    /// 滤波器类型。
    pub kind: ParametricEqFilterKind,
    /// 中心 / 截止频率（Hz）。
    pub frequency_hz: f32,
    /// 增益（dB，-24..=+24）。
    pub gain_db: f32,
    /// 品质因数 Q（0.1..=20.0）。
    pub q: f32,
}

impl ParametricEqFilter {
    /// 转成播放引擎的 PEQ 滤波器。
    pub fn to_playback(&self) -> PeqFilter {
        PeqFilter {
            enabled: self.enabled,
            kind: self.kind.into(),
            frequency_hz: self.frequency_hz,
            gain_db: self.gain_db,
            q: self.q,
        }
        .sanitized()
    }

    /// 从播放引擎的 PEQ 滤波器构造。
    pub fn from_playback(f: PeqFilter) -> Self {
        Self {
            enabled: f.enabled,
            kind: f.kind.into(),
            frequency_hz: f.frequency_hz,
            gain_db: f.gain_db,
            q: f.q,
        }
    }
}

/// 可序列化的参数均衡器（PEQ）配置。
#[derive(Debug, Clone, PartialEq, Default, serde::Serialize, serde::Deserialize)]
pub struct ParametricEqSettings {
    /// 是否启用 PEQ 滤波器组。
    pub enabled: bool,
    /// 前级增益（dB，-24..=+24）。
    pub preamp_db: f32,
    /// 滤波器列表（最多 32 段）。
    pub filters: Vec<ParametricEqFilter>,
    /// 可选配置名（例如导入的 AutoEQ 耳机型号名）。
    pub name: Option<String>,
}

impl ParametricEqSettings {
    /// 钳制所有字段并清理空白名称。
    pub fn sanitized(mut self) -> Self {
        self.preamp_db = clamp_peq_gain_db(self.preamp_db);
        self.filters.truncate(MAX_PEQ_FILTERS);
        for f in &mut self.filters {
            let clean = f.to_playback();
            *f = ParametricEqFilter::from_playback(clean);
        }
        if self
            .name
            .as_deref()
            .map(|s| s.trim().is_empty())
            .unwrap_or(true)
        {
            self.name = None;
        } else if let Some(n) = self.name.as_mut() {
            *n = n.trim().to_string();
        }
        self
    }

    /// 转成播放引擎的 [`PeqSettings`]。
    pub fn to_playback(&self) -> PeqSettings {
        PeqSettings {
            enabled: self.enabled,
            preamp_db: self.preamp_db,
            filters: self
                .filters
                .iter()
                .map(ParametricEqFilter::to_playback)
                .collect(),
        }
        .sanitized()
    }

    /// 从播放引擎的 [`PeqSettings`] 构造。
    pub fn from_playback(settings: PeqSettings, name: Option<String>) -> Self {
        Self {
            enabled: settings.enabled,
            preamp_db: settings.preamp_db,
            filters: settings
                .filters
                .into_iter()
                .map(ParametricEqFilter::from_playback)
                .collect(),
            name,
        }
        .sanitized()
    }
}

/// 绑定到特定输出设备 ID（如某副 USB DAC / 蓝牙耳机）的独立均衡器配置。
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct DeviceEqProfile {
    /// 输出设备稳定 ID（与 [`lekis_playback::OutputDevice::id`] 对应）。
    pub device_id: String,
    /// 设备显示名（仅用于设置页展示）。
    pub device_name: String,
    /// 该设备的 10 段图形均衡器设置。
    #[serde(default)]
    pub graphic: EqualizerSettings,
    /// 该设备的参数均衡器（PEQ / AutoEQ）设置。
    #[serde(default)]
    pub parametric: ParametricEqSettings,
}

impl DeviceEqProfile {
    /// 清理空白并钳制所有增益参数。
    pub fn sanitized(mut self) -> Self {
        self.device_id = self.device_id.trim().to_string();
        self.device_name = self.device_name.trim().to_string();
        self.graphic = self.graphic.sanitized();
        self.parametric = self.parametric.sanitized();
        self
    }
}

/// 解析 AutoEQ / EqualizerAPO `ParametricEQ.txt` 文本为 [`ParametricEqSettings`]。
pub fn parse_autoeq_parametric_eq(
    text: &str,
    name: Option<String>,
) -> Result<ParametricEqSettings> {
    let peq = parse_playback_autoeq(text)?;
    Ok(ParametricEqSettings::from_playback(peq, name))
}

/// 从设置 JSON 还原 [`ParametricEqSettings`]，损坏时回落默认关闭状态。
pub fn peq_from_json(raw: Option<&str>) -> ParametricEqSettings {
    raw.and_then(|s| serde_json::from_str::<ParametricEqSettings>(s).ok())
        .map(ParametricEqSettings::sanitized)
        .unwrap_or_default()
}

/// 从设置 JSON 还原所有按设备映射的 EQ 配置列表。
pub fn device_profiles_from_json(raw: Option<&str>) -> Vec<DeviceEqProfile> {
    raw.and_then(|s| serde_json::from_str::<Vec<DeviceEqProfile>>(s).ok())
        .map(|list| {
            list.into_iter()
                .map(DeviceEqProfile::sanitized)
                .filter(|p| !p.device_id.is_empty())
                .collect()
        })
        .unwrap_or_default()
}

fn clamp_db(value: f32) -> f32 {
    if value.is_finite() {
        value.clamp(MIN_GAIN_DB, MAX_GAIN_DB)
    } else {
        0.0
    }
}

/// 内置预设（音乐风格预设与 AutoEQ 风格耳机预设）。
pub fn presets() -> &'static [EqPreset] {
    lekis_playback::EQ_PRESETS
}

/// 按分类筛选内置预设。
pub fn presets_by_category(category: EqPresetCategory) -> Vec<&'static EqPreset> {
    lekis_playback::EQ_PRESETS
        .iter()
        .filter(|preset| preset.category == category)
        .collect()
}

/// 按 ID 查找预设。
pub fn preset(id: &str) -> Option<&'static EqPreset> {
    lekis_playback::eq_preset(id)
}

/// 从资料库的原始设置值构造一份安全的 10 段图形均衡器设置。
pub fn from_values(
    enabled: Option<&str>,
    preamp: Option<&str>,
    bands_json: Option<&str>,
    preset: Option<&str>,
) -> EqualizerSettings {
    let enabled = enabled
        .map(|value| value.trim() != "false" && value.trim() != "0")
        .unwrap_or(false);
    let preamp_db = preamp
        .and_then(|value| value.trim().parse::<f32>().ok())
        .unwrap_or(0.0);
    let bands_db = bands_json
        .and_then(|value| serde_json::from_str::<Vec<f32>>(value).ok())
        .unwrap_or_else(|| vec![0.0; BAND_COUNT]);
    EqualizerSettings {
        enabled,
        preamp_db,
        bands_db,
        preset: preset.map(str::to_string),
    }
    .sanitized()
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_clamps_and_fixes_band_count() {
        let settings = EqualizerSettings {
            enabled: true,
            preamp_db: 40.0,
            bands_db: vec![-40.0, 40.0, f32::NAN, f32::INFINITY],
            preset: Some("  ".into()),
        }
        .sanitized();
        assert_eq!(settings.preamp_db, MAX_GAIN_DB);
        assert_eq!(settings.bands_db.len(), BAND_COUNT);
        assert_eq!(settings.bands_db[0], MIN_GAIN_DB);
        assert_eq!(settings.bands_db[1], MAX_GAIN_DB);
        assert_eq!(settings.bands_db[2], 0.0);
        assert_eq!(settings.bands_db[3], 0.0);
        assert_eq!(settings.bands_db[4], 0.0);
        assert_eq!(settings.preset, None);
    }

    #[test]
    fn from_values_is_tolerant_of_bad_json_and_numbers() {
        let settings = from_values(
            Some("true"),
            Some("not-a-number"),
            Some("[1, 2, 3]"),
            Some("sennheiser-hd-600"),
        );
        assert!(settings.enabled);
        assert_eq!(settings.preamp_db, 0.0);
        assert_eq!(
            settings.bands_db,
            vec![1.0, 2.0, 3.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        );
        assert_eq!(settings.preset.as_deref(), Some("sennheiser-hd-600"));
    }

    #[test]
    fn at_least_eight_presets_are_available() {
        assert!(presets().len() >= 19);
        assert!(presets_by_category(EqPresetCategory::Style).len() >= 9);
        assert!(presets_by_category(EqPresetCategory::Headphone).len() >= 10);
        assert!(preset("style-pop").is_some());
        assert!(preset("apple-airpods-pro-2").is_some());
        assert!(preset("does-not-exist").is_none());
    }

    #[test]
    fn autoeq_import_and_device_profiles_roundtrip() {
        let peq = parse_autoeq_parametric_eq(
            "Preamp: -4.5 dB\nFilter 1: ON PK Fc 1000 Hz Gain 3.2 dB Q 1.5\nFilter 2: ON LSC Fc 105 Hz Gain 4.0 dB Q 0.71",
            Some("HD 650".into()),
        )
        .unwrap();
        assert!(peq.enabled);
        assert_eq!(peq.filters.len(), 2);
        assert_eq!(peq.name.as_deref(), Some("HD 650"));

        let profiles = vec![DeviceEqProfile {
            device_id: "wasapi:dac-01".into(),
            device_name: "USB DAC".into(),
            graphic: EqualizerSettings::default(),
            parametric: peq.clone(),
        }];
        let json = serde_json::to_string(&profiles).unwrap();
        let parsed = device_profiles_from_json(Some(&json));
        assert_eq!(parsed.len(), 1);
        assert_eq!(parsed[0].device_id, "wasapi:dac-01");
        assert_eq!(parsed[0].parametric, peq);
    }
}
