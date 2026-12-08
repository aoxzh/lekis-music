// 「在其他设备上播放」（Lekis Connect）的界面文案（中英双语）。

import '../../l10n/app_l10n.dart';
import '../../bridge/dto.dart'
    show MediaViaDto, SpatialPresetDto, SpatialRoleDto;

abstract final class ConnectStrings {
  static String get title => L10n.arb.connectTitle;

  // 本机
  static String get thisDevice => L10n.arb.connectThisDevice;
  static String get listening => L10n.arb.connectListening;
  static String get notListening => L10n.arb.connectNotListening;
  static String get portLabel => L10n.arb.connectPortLabel;
  static String get renamed => L10n.arb.connectRenamed;
  static String get renameTitle => L10n.arb.connectRenameTitle;
  static String get renameHint =>
      L10n.arb.connectRenameHint;
  static String get allowControl =>
      L10n.arb.connectAllowControl;
  static String get allowControlHint => L10n.arb.connectAllowControlHint;
  static String get controlledBy => L10n.arb.connectControlledBy;
  static String get incomingPairing => L10n.arb.connectIncomingPairing;
  static String get incomingPairingBody =>
      L10n.arb.connectIncomingPairingBody;
  static String get pairingCode => L10n.arb.connectPairingCode;
  static String get close => L10n.arb.connectClose;
  static String get paired => L10n.arb.connectPaired;

  // 设备
  static String get nearby => L10n.arb.connectNearby;
  static String get nearbyHint => L10n.arb.connectNearbyHint;
  static String get noDevices => L10n.arb.connectNoDevices;
  static String get searching => L10n.arb.connectSearching;
  static String get pair => L10n.arb.connectPair;
  static String get connect => L10n.arb.connectConnect;
  static String get disconnect => L10n.arb.connectDisconnect;
  static String get forget => L10n.arb.connectForget;
  static String get connected => L10n.arb.connectConnected;
  static String get offline => L10n.arb.connectOffline;
  static String get playHere => L10n.arb.connectPlayHere;
  static String get remote => L10n.arb.connectRemote;
  static String get addByAddress => L10n.arb.connectAddByAddress;
  static String get addByAddressHint => L10n.arb.connectAddByAddressHint;
  static String get host => L10n.arb.connectHost;
  static String get hostHint => L10n.arb.connectHostHint;
  static String get port => L10n.arb.connectPort;
  static String get add => L10n.arb.connectAdd;
  static String get cancel => L10n.arb.connectCancel;

  // 配对（控制端）
  static String get pairTitle => L10n.arb.connectPairTitle;
  static String get pairBody => L10n.arb.connectPairBody;
  static String get pairCodeLabel => L10n.arb.connectPairCodeLabel;
  static String get pairConfirm => L10n.arb.connectPairConfirm;
  static String get pairRetry => L10n.arb.connectPairRetry;
  static String get pairFailed => L10n.arb.connectPairFailed;
  static String get unreachable => L10n.arb.connectUnreachable;

  // 转移
  static String get transferTitle => L10n.arb.connectTransferTitle;
  static String get transferBody => L10n.arb.connectTransferBody;
  static String get nothingPlaying => L10n.arb.connectNothingPlaying;
  static String get transferDone =>
      L10n.arb.connectTransferDone;
  static String get transferPartial =>
      L10n.arb.connectTransferPartial;
  static String get transferFailed => L10n.arb.connectTransferFailed;
  static String get noDevicesToPlay =>
      L10n.arb.connectNoDevicesToPlay;

  static String get devices => L10n.arb.connectDevices;

  // 设备选择 / 遥控
  static String get pickerTooltip => L10n.arb.connectPickerTooltip;
  static String get pickerTitle => L10n.arb.connectPickerTitle;
  static String get pickerHint => L10n.arb.connectPickerHint;
  static String get pickerEmpty => L10n.arb.connectPickerEmpty;
  static String get thisDeviceNow =>
      L10n.arb.connectThisDeviceNow;
  static String get backToThisDevice =>
      L10n.arb.connectBackToThisDevice;
  static String get controlOnly => L10n.arb.connectControlOnly;
  static String get notPaired => L10n.arb.connectNotPaired;
  static String get playingOn => L10n.arb.connectPlayingOn;
  static String get nothingOnRemote =>
      L10n.arb.connectNothingOnRemote;
  static String get upNext => L10n.arb.connectUpNext;
  static String get volume => L10n.arb.connectVolume;
  static String get stopControlling => L10n.arb.connectStopControlling;
  static String get remoteOffline =>
      L10n.arb.connectRemoteOffline;
  static String playingOnDevice(String name) =>
      L10n.arb.connectPlayingOnDevice(name);
  static String viaLabel(MediaViaDto via) => switch (via) {
    MediaViaDto.library_ => L10n.tr('来自它自己的资料库', 'From its own library'),
    MediaViaDto.sameSource => L10n.tr('来自同一个音源', 'From shared source'),
    MediaViaDto.stream => L10n.tr('由本机局域网串流', 'Streamed over LAN'),
  };

  // Chromecast / DLNA 投放
  static String get castSectionTitle =>
      L10n.arb.connectCastSectionTitle;
  static String get castRefresh => L10n.arb.connectCastRefresh;
  static String get castScanning =>
      L10n.arb.connectCastScanning;
  static String get castEmpty => L10n.arb.connectCastEmpty;
  static String get castChromecast => 'Chromecast';
  static String get castDlna => 'DLNA / UPnP';
  static String castActiveOn(String name) =>
      L10n.arb.connectCastActiveOn(name);
  static String get castStop => L10n.arb.connectCastStop;
  static String get castNothingPlaying =>
      L10n.arb.connectCastNothingPlaying;
  static String get castFailed => L10n.arb.connectCastFailed;

  // 多设备空间声场（Spatial Soundfield）
  static String get spatialTitle => L10n.arb.connectSpatialTitle;
  static String get spatialBetaBadge => 'Beta';
  static String get spatialBetaNotice => L10n.arb.connectSpatialBetaNotice;
  static String get spatialSubtitle => L10n.arb.connectSpatialSubtitle;
  static String get spatialStageHint => L10n.arb.connectSpatialStageHint;
  static String get spatialFront => L10n.arb.connectSpatialFront;
  static String get spatialRear => L10n.arb.connectSpatialRear;
  static String get spatialLeft => L10n.arb.connectSpatialLeft;
  static String get spatialRight => L10n.arb.connectSpatialRight;
  static String spatialActiveHost(int count) => L10n.arb.connectSpatialActiveHost(count);
  static String spatialActiveMember(String hostName, SpatialRoleDto role) =>
      L10n.tr(
        '正在作为「${spatialRoleLabel(role)}」参与 $hostName 的声场',
        'Playing ${spatialRoleLabel(role)} in $hostName\'s soundfield',
      );
  static String spatialMemberFollowing(String hostName, SpatialRoleDto role) =>
      L10n.tr(
        '${spatialRoleLabel(role)} · 跟随 $hostName 同步播放',
        '${spatialRoleLabel(role)} · Synced to $hostName',
      );
  static String get spatialMemberWaiting =>
      L10n.arb.connectSpatialMemberWaiting;
  static String get spatialAdjust => L10n.arb.connectSpatialAdjust;
  static String get spatialDisband => L10n.arb.connectSpatialDisband;
  static String get spatialLeave => L10n.arb.connectSpatialLeave;
  static String spatialStartWithCount(int count) =>
      L10n.arb.connectSpatialStartWithCount(count);
  static String get spatialApply => L10n.arb.connectSpatialApply;
  static String get spatialLocate => L10n.arb.connectSpatialLocate;
  static String get spatialSyncClick => L10n.arb.connectSpatialSyncClick;
  static String get spatialSyncClickHint => L10n.arb.connectSpatialSyncClickHint;
  static String get spatialGain => L10n.arb.connectSpatialGain;
  static String get spatialDelay => L10n.arb.connectSpatialDelay;
  static String get spatialDevicesHeader =>
      L10n.arb.connectSpatialDevicesHeader;
  static String get spatialEmptyHint => L10n.arb.connectSpatialEmptyHint;
  static String get spatialNeedDevices =>
      L10n.arb.connectSpatialNeedDevices;
  static String get spatialFailed =>
      L10n.arb.connectSpatialFailed;
  static String get spatialConnecting => L10n.arb.connectSpatialConnecting;
  static String get spatialSynced => L10n.arb.connectSpatialSynced;
  static String get spatialRoleLabelTitle => L10n.arb.connectSpatialRoleLabelTitle;

  static String spatialPresetLabel(SpatialPresetDto preset) => switch (preset) {
    SpatialPresetDto.stereoPair => L10n.tr('立体声 2.0', 'Stereo 2.0'),
    SpatialPresetDto.surround21 => L10n.tr('2.1 低音', '2.1 Sub'),
    SpatialPresetDto.surround30 => L10n.tr('3.0 声场', '3.0 Stage'),
    SpatialPresetDto.surround40 => L10n.tr('4.0 环绕', '4.0 Quad'),
    SpatialPresetDto.surround51 => L10n.tr('5.1 空间', '5.1 Spatial'),
    SpatialPresetDto.fullSync => L10n.tr('全屋同步', 'Full Sync'),
    SpatialPresetDto.custom => L10n.tr('自由摆位', 'Custom 2D'),
  };

  static String spatialRoleLabel(SpatialRoleDto role) => switch (role) {
    SpatialRoleDto.fullStereo => L10n.tr('全频立体声', 'Full Stereo'),
    SpatialRoleDto.left => L10n.tr('左声道', 'Left (FL)'),
    SpatialRoleDto.right => L10n.tr('右声道', 'Right (FR)'),
    SpatialRoleDto.center => L10n.tr('中置人声', 'Center (C)'),
    SpatialRoleDto.subwoofer => L10n.tr('低音炮', 'Subwoofer'),
    SpatialRoleDto.surroundLeft => L10n.tr('后左环绕', 'Rear Left'),
    SpatialRoleDto.surroundRight => L10n.tr('后右环绕', 'Rear Right'),
    SpatialRoleDto.customPosition => L10n.tr('自由方位', '2D Position'),
  };

  static String spatialRoleShort(SpatialRoleDto role) => switch (role) {
    SpatialRoleDto.fullStereo => '2.0',
    SpatialRoleDto.left => 'L',
    SpatialRoleDto.right => 'R',
    SpatialRoleDto.center => 'C',
    SpatialRoleDto.subwoofer => 'LFE',
    SpatialRoleDto.surroundLeft => 'SL',
    SpatialRoleDto.surroundRight => 'SR',
    SpatialRoleDto.customPosition => '3D',
  };
}
