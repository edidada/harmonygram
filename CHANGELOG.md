# 变更日志

本文件格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

### Added

- iOS 客户端（`ios/`）：Swift 包 `HarmonygramCore` / `HarmonygramAPI` + SwiftUI `App/`，模块切分对标 Telegram-iOS。
  - `HarmonygramCore`：HGTP/1 编解码、`msg_id` 生成（时钟回拨保护、时差学习）、`PtsTracker`（pts/seq/qts 对账）、不可变会话 reducer、日志。
  - `HarmonygramAPI`：帧封装、`URLSession` 二进制载体、指数退避 + 抖动重试、一元 RPC。
  - `App/`：登录、会话列表、会话页、消息气泡，含离线演示数据源。
- `spec/hgtp1-vectors.json`：由 ArkTS 实现生成的跨语言线格式向量，Swift 测试逐字节校验（`npm run vectors` / `npm run vectors:check`）。
- `.github/workflows/ios.yml`：Swift 单测 + 向量一致性在 `ubuntu-latest` 的 `swift:5.9-jammy` 容器里真跑（52 个 XCTest），SwiftUI 层做 `swiftc -parse` 语法门禁，XcodeGen + 模拟器构建放在手动 `workflow_dispatch` 输入后（本账号无 macOS runner）。

### Planned

- `SyncWorker`：WebSocket 长连接、心跳与空洞自愈（见 docs/ROADMAP.md 0.2）

## [0.1.0] - 2026-12-15

### Added

- 多模块工程：1 个 entry HAP + 8 个 HAR（core / network / database / crypto / ui / auth / chatlist / chat）。
- `commons/core` 协议内核：HGTP/1 二进制编解码、严格 UTF-8、`msg_id` 生成器（时钟回拨保护、时差学习）、`PtsTracker`（pts/seq/qts 对账与空洞检测）、不可变会话 reducer。
- `commons/network`：二进制 HTTP 与 WebSocket 载体、RPC 关联、指数退避 + 抖动重试策略。
- `commons/database`：`relationalStore` 表结构、版本迁移框架、消息窗口分页 DAO。
- `commons/crypto`：HUKS 托管的 AES-256-GCM 记录加密。
- `commons/ui`：设计令牌、Avatar / MessageBubble / ChatListItem 组件、时间与首字母格式化纯函数。
- `features/auth`、`features/chatlist`、`features/chat`：登录状态机、会话列表投影、乐观发送与失败重试。
- `app`：EntryAbility、路由、Composition Root、离线示例数据通道。
- CI：`ci.yml`（清单门禁 + ArkTS 规则门禁 + Node 20/22 单测与覆盖率 + PR 标题校验）、`harmony-build.yml`（自托管 runner 上 `assembleHap` 与 `ohosTest`，未配置 SDK 时显式跳过）、`release.yml`、`codeql.yml`。
- 工具链门禁：`scripts/check-module-config.mjs`（模块图、依赖环、资源引用、版本一致性）、`scripts/check-arkts-rules.mjs`（禁止 `any`/`as unknown`/`!`/`var`/`console`，强制内核零平台依赖）。
- 文档：架构说明、HGTP/1 协议、CI 与自托管 runner、路线图、ADR-0001。

### Tests

- 97 个单测：编解码边界、UTF-8 严格性、`msg_id` 单调性与时钟回拨、pts/seq 空洞与重复、reducer 乱序插入与墓碑、退避策略、登录状态机、发送重试复用同一 `msg_id`。

[Unreleased]: https://github.com/harmonygram/harmonygram/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/harmonygram/harmonygram/releases/tag/v0.1.0