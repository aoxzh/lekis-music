// 音源 / 补全 / 设置三个页面共用的小工具：错误文案映射、窗口尺寸判断、页面边距。

import 'package:material_ui/material_ui.dart';

import '../../layout/window_size.dart';
import '../../rust/api/error.dart';
import '../../theme/tokens.dart';
import 'strings.dart';

/// 从任意异常里取出核心错误类别；不是核心错误时返回 `null`。
ErrorKind? coreErrorKind(Object error) =>
    error is CoreError ? error.kind : null;

/// 把核心错误翻译成给用户看的话（绝不显示 `detail`）。
String describeCoreError(Object error) {
  final kind = coreErrorKind(error);
  if (kind == null) return SourcesStrings.errUnknown;
  return describeErrorKind(kind);
}

/// 优先提取 `CoreError.detail` 给需要具体诊断原因的高级功能（如 AI 翻译 / 本地推理）；
/// 避免直接 `'$e'` 打印出 `Instance of 'CoreError'`。
String describeCoreErrorDetail(Object error) {
  if (error is CoreError) {
    final detail = error.detail.trim();
    if (detail.isNotEmpty) return detail;
    return describeErrorKind(error.kind);
  }
  return '$error';
}

/// 错误类别对应的说明文字。
String describeErrorKind(ErrorKind kind) {
  return switch (kind) {
    ErrorKind.notFound => SourcesStrings.errNotFound,
    ErrorKind.invalidArgument => SourcesStrings.errInvalidArgument,
    ErrorKind.unsupported => SourcesStrings.errUnsupported,
    ErrorKind.notImplemented => SourcesStrings.errNotImplemented,
    ErrorKind.io => SourcesStrings.errIo,
    ErrorKind.network => SourcesStrings.errNetwork,
    ErrorKind.auth => SourcesStrings.errAuth,
    ErrorKind.database => SourcesStrings.errDatabase,
    ErrorKind.decode => SourcesStrings.errDecode,
    ErrorKind.plugin => SourcesStrings.errPlugin,
    ErrorKind.permissionDenied => SourcesStrings.errPermissionDenied,
    ErrorKind.cancelled => SourcesStrings.errCancelled,
    ErrorKind.rateLimited => SourcesStrings.errRateLimited,
    ErrorKind.internal => SourcesStrings.errInternal,
  };
}

extension FeatureLayoutX on BuildContext {
  /// 手机竖屏级别的窄窗口（按窗口尺寸，不按设备类型）。
  bool get isCompactWidth => widthClass == WindowWidthClass.compact;

  /// 页面左右留白：窄窗口用移动端边距，其余用桌面边距。
  double get featureGutter =>
      isCompactWidth ? LekisSpacing.pageGutter : LekisSpacing.pageGutterDesktop;
}

/// 可滚动表单 / 详情页的内边距：四周 [FeatureLayoutX.featureGutter]，底部再让出
/// 浮在内容上的迷你播放器、标签栏和手势区（[MediaQuery] 的底部 padding）。
EdgeInsets featureScrollPadding(BuildContext context) {
  final g = context.featureGutter;
  return EdgeInsets.fromLTRB(g, g, g, g + MediaQuery.paddingOf(context).bottom);
}

/// 显示一条简短提示。
void showFeatureSnack(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 页面内容的最大宽度：超宽窗口里不让表单和列表拉得太长。
const double featureMaxContentWidth = LekisSizes.desktopSidebarWidth * 3;
