// 多设备空间声场编组 UI 测试：入口卡片、2D 声场画布、预设切换、启停与定位校准音。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/connect/connect_gateway.dart';
import 'package:lekis/src/features/connect/device_picker.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_connect_gateway.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 1,
    durationMs: 180000,
    queueLength: 2,
    queueIndex: 0,
  );
}

Future<void> _pumpHost(WidgetTester tester, FakeConnectGateway gateway) async {
  tester.view.physicalSize = const Size(480, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      coreEventSourceProvider.overrideWithValue(const Stream.empty()),
      connectGatewayProvider.overrideWithValue(gateway),
      playbackProvider.overrideWith(_FakePlayback.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: lekisDarkTheme(),
        home: const Scaffold(
          body: Center(child: ConnectDeviceButton(alwaysShow: true)),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets(
    'opens spatial sheet, starts stereo/surround group, locates, sync clicks and stops',
    (tester) async {
      final gateway = FakeConnectGateway(
        devices: [
          fakeDevice(id: 'pc', name: '书房电脑'),
          fakeDevice(id: 'pad', name: '客厅平板', platform: 'android'),
        ],
      );
      await _pumpHost(tester, gateway);

      // 1. 打开设备选择器 -> 点击多设备空间声场入口（带 Beta 标记）
      await tester.tap(find.byKey(ConnectDeviceButton.buttonKey));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('connect.pick.spatial')),
        findsOneWidget,
      );
      expect(find.text('Beta'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('connect.pick.spatial')));
      await tester.pumpAndSettle();

      // 2. 2D 声场画布与 Beta 徽标渲染出本机 + 两台已配对局域网设备
      expect(find.byKey(const ValueKey('spatial.beta-badge')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('spatial.stage-canvas')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('spatial.node.self')), findsOneWidget);
      expect(find.byKey(const ValueKey('spatial.node.pc')), findsOneWidget);
      expect(find.byKey(const ValueKey('spatial.node.pad')), findsOneWidget);

      // 3. 点击节点触发定位音
      await tester.tap(find.byKey(const ValueKey('spatial.node.pc')));
      await tester.pump();
      expect(gateway.calls, contains('spatialLocate:pc'));

      // 4. 切换为 3.0 声场预设并启动编组
      await tester.tap(find.byKey(const ValueKey('spatial.preset.surround30')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('spatial.start-button')));
      await tester.pumpAndSettle();

      expect(gateway.calls, contains('spatialStart:3:surround30'));
      expect(find.byKey(const ValueKey('spatial.stop-button')), findsOneWidget);

      // 5. 触发同步校准节拍音
      await tester.tap(find.byKey(const ValueKey('spatial.sync-click')));
      await tester.pump();
      expect(gateway.calls, contains('spatialSyncClick'));

      // 6. 解散声场
      await tester.tap(find.byKey(const ValueKey('spatial.stop-button')));
      await tester.pumpAndSettle();
      expect(gateway.calls, contains('spatialStop'));
    },
  );

  testWidgets(
    'member device displays active member banner and can leave group',
    (tester) async {
      final gateway = FakeConnectGateway(devices: const []);
      await _pumpHost(tester, gateway);

      gateway.emit(
        const ConnectSpatialGroupChanged(
          SpatialGroupStateDto(
            mode: SpatialGroupModeDto.member,
            groupId: 'grp-1',
            hostName: 'MacBook Pro',
            preset: SpatialPresetDto.stereoPair,
            localRole: SpatialRoleDto.right,
            nowPlayingTitle: '初恋',
            nowPlayingArtist: '宇多田光',
            members: [],
          ),
        ),
      );
      await tester.pump();

      // 打开设备选择器可见活跃成员卡片，点调整进入成员视图并可退出
      await tester.tap(find.byKey(ConnectDeviceButton.buttonKey));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('connect.pick.spatial.active')),
        findsOneWidget,
      );

      await tester.tap(find.text('调整声场'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('spatial.leave-button')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('spatial.leave-button')));
      await tester.pumpAndSettle();
      expect(gateway.calls, contains('spatialStop'));
    },
  );
}
