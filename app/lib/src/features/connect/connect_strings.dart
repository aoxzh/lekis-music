// 「在其他设备上播放」（Lekis Connect）的界面文案（中英双语）。

import '../../l10n/app_l10n.dart';
import '../../bridge/dto.dart'
    show MediaViaDto, SpatialPresetDto, SpatialRoleDto;

abstract final class ConnectStrings {
  static String get title => L10n.tr('在其他设备上播放', 'Play on Other Devices');

  // 本机
  static String get thisDevice => L10n.tr('这台设备', 'This Device');
  static String get listening => L10n.tr(
    '正在监听，局域网里的设备可以连过来',
    'Listening — devices on your LAN can connect',
  );
  static String get notListening => L10n.tr('没有在监听', 'Not listening');
  static String get portLabel => L10n.tr('端口', 'Port');
  static String get renamed => L10n.tr('改个名字', 'Rename');
  static String get renameTitle => L10n.tr('这台设备叫什么', 'Device Name');
  static String get renameHint =>
      L10n.tr('别的设备上会显示这个名字', 'Shown on other devices');
  static String get allowControl =>
      L10n.tr('允许其他设备控制这台设备', 'Allow Remote Control');
  static String get allowControlHint => L10n.tr(
    '关掉后会停止广播，并断开已经连上的设备',
    'Turning off stops discovery and disconnects active remotes',
  );
  static String get controlledBy => L10n.tr('正在被控制', 'Controlled Remotely');
  static String get incomingPairing => L10n.tr('配对请求', 'Pairing Request');
  static String get incomingPairingBody =>
      L10n.tr('在下面这台设备上输入这个配对码：', 'Enter this pairing code on the other device:');
  static String get pairingCode => L10n.tr('配对码', 'Pairing Code');
  static String get close => L10n.tr('关闭', 'Close');
  static String get paired => L10n.tr('已配对', 'Paired');

  // 设备
  static String get nearby => L10n.tr('局域网里的设备', 'Devices on LAN');
  static String get nearbyHint => L10n.tr(
    '两台设备都要打开 Lekis，并且连同一个网络',
    'Open Lekis on both devices on the same network',
  );
  static String get noDevices => L10n.tr(
    '还没发现设备。可以先在另一台设备上打开 Lekis，或者按地址添加。',
    'No devices found yet. Open Lekis on another device or add by IP address.',
  );
  static String get searching => L10n.tr('正在查找…', 'Searching…');
  static String get pair => L10n.tr('配对', 'Pair');
  static String get connect => L10n.tr('连接', 'Connect');
  static String get disconnect => L10n.tr('断开', 'Disconnect');
  static String get forget => L10n.tr('忘记', 'Forget');
  static String get connected => L10n.tr('已连接', 'Connected');
  static String get offline => L10n.tr('不在线', 'Offline');
  static String get playHere => L10n.tr('在这台设备上播放', 'Play on This Device');
  static String get remote => L10n.tr('遥控', 'Remote');
  static String get addByAddress => L10n.tr('按地址添加', 'Add by Address');
  static String get addByAddressHint => L10n.tr(
    '组播被路由器挡住时，用手动填 IP 和端口',
    'Enter IP and port manually if multicast is blocked',
  );
  static String get host => L10n.tr('地址', 'Host');
  static String get hostHint => L10n.tr('例如 192.168.1.20', 'e.g. 192.168.1.20');
  static String get port => L10n.tr('端口', 'Port');
  static String get add => L10n.tr('添加', 'Add');
  static String get cancel => L10n.tr('取消', 'Cancel');

  // 配对（控制端）
  static String get pairTitle => L10n.tr('在这台设备上配对', 'Pair Device');
  static String get pairBody => L10n.tr(
    '对方屏幕上会显示一个 6 位配对码，输进来就完成配对：',
    'Enter the 6-digit pairing code shown on the other device:',
  );
  static String get pairCodeLabel => L10n.tr('配对码', 'Pairing Code');
  static String get pairConfirm => L10n.tr('完成配对', 'Pair');
  static String get pairRetry => L10n.tr('配对码不对，再试一次', 'Wrong code, try again');
  static String get pairFailed => L10n.tr('配对失败', 'Pairing failed');
  static String get unreachable => L10n.tr(
    '连不上这台设备：请在它上面打开 Lekis（手机要在前台或正在播放），并确认两台设备在同一个网络',
    'Unable to reach device: keep Lekis open on the same network',
  );

  // 转移
  static String get transferTitle => L10n.tr('在这台设备上播放', 'Transfer Playback');
  static String get transferBody => L10n.tr(
    '把当前的队列和进度交给它，本机暂停。',
    'Hand off the current queue and position, pausing here.',
  );
  static String get nothingPlaying => L10n.tr('现在没有在播放的歌', 'Nothing playing');
  static String get transferDone =>
      L10n.tr('已经在另一台设备上播放', 'Playing on the other device');
  static String get transferPartial =>
      L10n.tr('部分曲目对方拿不到，已跳过', 'Some tracks were unavailable and skipped');
  static String get transferFailed => L10n.tr('转移失败', 'Transfer failed');
  static String get noDevicesToPlay =>
      L10n.tr('还没有配对好的设备', 'No paired devices yet');

  static String get devices => L10n.tr('设备', 'Devices');

  // 设备选择 / 遥控
  static String get pickerTooltip => L10n.tr('在其他设备上播放', 'Play on Other Devices');
  static String get pickerTitle => L10n.tr('在哪台设备上播放', 'Choose Playback Device');
  static String get pickerHint => L10n.tr(
    '点一台设备，把现在的播放交给它；点右边的遥控按钮只控制它，不转移。',
    'Tap a device to transfer playback, or tap Remote to control it without transferring.',
  );
  static String get pickerEmpty => L10n.tr(
    '局域网里还没发现别的 Lekis。在另一台设备上打开 Lekis（同一个网络），它就会出现在这里。',
    'No other Lekis devices found on your LAN yet.',
  );
  static String get thisDeviceNow =>
      L10n.tr('正在这台设备上播放', 'Playing on This Device');
  static String get backToThisDevice =>
      L10n.tr('回到这台设备', 'Switch Back Here');
  static String get controlOnly => L10n.tr('遥控', 'Remote');
  static String get notPaired => L10n.tr('未配对', 'Not paired');
  static String get playingOn => L10n.tr('正在播放于', 'Playing on');
  static String get nothingOnRemote =>
      L10n.tr('那台设备现在没有在播放', 'Nothing playing on that device');
  static String get upNext => L10n.tr('接下来', 'Up Next');
  static String get volume => L10n.tr('音量', 'Volume');
  static String get stopControlling => L10n.tr('停止遥控', 'Stop Controlling');
  static String get remoteOffline =>
      L10n.tr('和那台设备的连接断开了', 'Disconnected from remote device');
  static String playingOnDevice(String name) =>
      L10n.tr('正在 $name 上播放', 'Playing on $name');
  static String viaLabel(MediaViaDto via) => switch (via) {
    MediaViaDto.library_ => L10n.tr('来自它自己的资料库', 'From its own library'),
    MediaViaDto.sameSource => L10n.tr('来自同一个音源', 'From shared source'),
    MediaViaDto.stream => L10n.tr('由本机局域网串流', 'Streamed over LAN'),
  };

  // Chromecast / DLNA 投放
  static String get castSectionTitle =>
      L10n.tr('Chromecast / DLNA 音箱', 'Chromecast & DLNA Speakers');
  static String get castRefresh => L10n.tr('重新扫描投放设备', 'Scan cast devices');
  static String get castScanning =>
      L10n.tr('正在搜索局域网内的 Chromecast 与 DLNA 设备…', 'Scanning LAN for Chromecast & DLNA devices…');
  static String get castEmpty => L10n.tr(
    '未发现 Chromecast 或 DLNA 音箱/功放，请确认在同一局域网内并点右上角刷新。',
    'No Chromecast or DLNA speakers found on your LAN. Tap refresh to scan again.',
  );
  static String get castChromecast => 'Chromecast';
  static String get castDlna => 'DLNA / UPnP';
  static String castActiveOn(String name) =>
      L10n.tr('正在投放到 $name', 'Casting to $name');
  static String get castStop => L10n.tr('停止投放', 'Stop Casting');
  static String get castNothingPlaying =>
      L10n.tr('请先选择一首歌曲开始播放，再投放到音箱', 'Start playing a track before casting');
  static String get castFailed => L10n.tr('投放失败', 'Casting failed');

  // 多设备空间声场（Spatial Soundfield）
  static String get spatialTitle => L10n.tr('多设备空间声场', 'Multi-Device Spatial Audio');
  static String get spatialBetaBadge => 'Beta';
  static String get spatialBetaNotice => L10n.tr(
    'Beta 测试功能：局域网多设备同步仍在持续优化，若略有回声可用下方延迟滑块微调。',
    'Beta feature: LAN multi-device sync is still being tuned. Use delay sliders below to fine-tune.',
  );
  static String get spatialSubtitle => L10n.tr(
    '把多台设备组合成左右声道、2.1 或空间环绕音箱阵',
    'Combine devices into stereo pairs, 2.1, or surround soundfields',
  );
  static String get spatialStageHint => L10n.tr(
    '拖动节点调整方位，点击节点发定位测试音',
    'Drag nodes to place speakers; tap a node to play a locate chime',
  );
  static String get spatialFront => L10n.tr('前', 'F');
  static String get spatialRear => L10n.tr('后', 'B');
  static String get spatialLeft => L10n.tr('左', 'L');
  static String get spatialRight => L10n.tr('右', 'R');
  static String spatialActiveHost(int count) => L10n.tr(
    '空间声场运行中 · $count 台设备',
    'Spatial soundfield active · $count devices',
  );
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
      L10n.tr('等待主控设备播放…', 'Waiting for host playback…');
  static String get spatialAdjust => L10n.tr('调整声场', 'Configure');
  static String get spatialDisband => L10n.tr('解散声场', 'Stop Group');
  static String get spatialLeave => L10n.tr('退出声场', 'Leave Group');
  static String spatialStartWithCount(int count) =>
      L10n.tr('启动声场（$count 台设备）', 'Start Soundfield ($count)');
  static String get spatialApply => L10n.tr('应用更改', 'Apply');
  static String get spatialLocate => L10n.tr('定位音', 'Locate');
  static String get spatialSyncClick => L10n.tr('同步校准音', 'Sync Click');
  static String get spatialSyncClickHint => L10n.tr(
    '已向全部设备发送同步节拍音，若听到重音可微调下方延迟滑块',
    'Sync click sent to all devices; adjust delay sliders until clicks align',
  );
  static String get spatialGain => L10n.tr('声道音量', 'Gain');
  static String get spatialDelay => L10n.tr('延迟校准', 'Delay Offset');
  static String get spatialDevicesHeader =>
      L10n.tr('参与设备与声道微调', 'Participating Devices');
  static String get spatialEmptyHint => L10n.tr(
    '在另一台设备上打开同一局域网下的 Lekis，即可勾选组建立体声或空间环绕。',
    'Open Lekis on another device on the same LAN to build a stereo or surround group.',
  );
  static String get spatialNeedDevices =>
      L10n.tr('请至少勾选一台设备参与声场', 'Select at least one device');
  static String get spatialFailed =>
      L10n.tr('声场编组操作失败', 'Spatial group action failed');
  static String get spatialConnecting => L10n.tr('连接流中…', 'Connecting…');
  static String get spatialSynced => L10n.tr('已同步', 'Synced');
  static String get spatialRoleLabelTitle => L10n.tr('声道角色', 'Channel Role');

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
