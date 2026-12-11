# 声明式音源规则示例（API 1.3）

本目录演示如何用**单个纯 JSON 文件**（零 JavaScript、零编译打包）接入公开音频 API（示例使用合法的公共领域 / CC 授权档案馆 `archive.org`）。

## 特点

- **零代码执行**：`runtime: "rule"` 在纯 Rust 规则引擎内解释执行，无 JS / WASM 代码、无文件与外部进程权限。
- **最小权限**：所有请求与音频流地址都严格受 `permissions.network`（HTTPS 显式域名白名单）约束。
- **多种导入与社区分发方式**：
  1. 在 App「设置 → 插件 → 导入规则」中直接粘贴该 JSON 或从本地选择 `.json` 文件；
  2. 在插件详情页一键生成 `lekis://rule/<base64url>` 分享码发给社区；
  3. 社区在任意 GitHub 仓库放一个 `index.json`（格式见 `../../schema/rule-catalog.schema.json`），用户在 App「添加插件源」中直接填入 `owner/repo` 或 `https://.../index.json` 即可订阅并一键安装。

## 简写单文件格式

社区规则也可以省略 `apiVersion`、`minAppVersion`、`runtime`、`kinds` 等样板字段，直接写：

```json
{
  "schema": "lekis-rule/1",
  "id": "my-open-source",
  "name": "My Open Audio",
  "version": "1.0.0",
  "author": "Community",
  "baseUrl": "https://api.example.org",
  "allowedHosts": ["cdn.example.org"],
  "search": { "...": "..." },
  "stream": { "...": "..." }
}
```

宿主会自动规范化为 `id: "rule.my-open-source"`、`runtime: "rule"`，并在导入前向用户清晰展示解析出的全部允许访问域名。
