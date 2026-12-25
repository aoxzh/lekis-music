# 设计 Token

[`tokens.json`](tokens.json) 是颜色、圆角、间距、字号、动效参数的**唯一来源**。

| 平台 | 对应文件 |
|---|---|
| Flutter（Android / Windows / Linux / macOS） | [`app/lib/src/theme/tokens.dart`](../app/lib/src/theme/tokens.dart) |

一致性由自动化测试 [`app/test/theme/design_tokens_parity_test.dart`](../app/test/theme/design_tokens_parity_test.dart) 守护：修改 `tokens.json` 或 `tokens.dart` 时必须保持同步，否则 CI 的 `flutter test` 会失败。

视觉方向：月夜靛紫 + 月光金，内容第一。
