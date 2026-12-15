# 变更日志

本文件格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

### Added

- 媒体消息（两岸同时实现）：
  - `MessageMedia` 描述符编解码（`kind/flags/fileId/size/mime` + 可选尺寸、时长、缩略图），非法 kind、非法 flag 位、半对尺寸一律抛 `ProtocolError`；
  - ArkTS：`ChatViewModel.sendMedia`、`MessageBubble` 媒体块（宽图 168×126 占位 + `1280×720 · 210 KB` 式副标题）、`MessageComposer` 附件入口、`MediaPicker`（photoAccessHelper / DocumentPicker）、`AttachmentController`（mime 推断、kind 分类、2 GB 上限，纯 TS 可单测）；
  - 数据库 schema v2：`media_*` 八列 + 迁移，行里读不出描述符时降级成纯文本而不是让整页崩掉；
  - Swift：`Media.swift`、气泡媒体块、`PhotosPicker` / `fileImporter` 入口。
- 联系人搜索：`normalizeSearchText` 五步归一化 + 十级评分（120/115/110/100/95/80/75/70/60/50）+ 分数→姓名→userId 三级排序；新增 `features/contacts` HAR（`ContactsViewModel` 搜索/分节/多选、`ContactsPage` ArkUI 页），Swift 侧 `ContactsView` 与同一套规则。
- E2E secret chat：`ChainRatchet.ts` / `SecretChat.swift` 对称链棘轮（HKDF 派生 root 与双向链、`MK=HMAC(CK,0x01)`、`CK'=HMAC(CK,0x02)`、AAD 绑定 version/session/counter、`MAX_SKIP=2000` 乱序窗口、重放与跨会话拒绝）；`SecretChatViewModel` + `SecretBanner` 锁条与指纹；`commons/crypto` 增加 cryptoFramework 同步原语与 X25519 助手。文档明确写了"无 DH ratchet、无 post-compromise security、未审计"，App 内会话标注为本地演示。
- `spec/hgtp1-vectors.json` 增加 `media` / `contacts` / `secret` 三段（含 RFC 7748 §6.1 的 X25519 KAT），node 侧用 `node:crypto`、Swift 侧用 swift-crypto 逐字节对拍。
- `.github/workflows/ci.yml` 的 push 触发加上 `feat/**`：ArkTS 侧必须在引入它的分支上被验证，而不是等合并。

### Changed

- `ios/Package/Package.swift` 引入 `swift-crypto`（3.x），`swift:5.9-jammy` 容器内可解析；不引入就只能自己写 AES-GCM。
- `MessageBubble` / `MessageBubbleView` 在没有媒体时不渲染媒体块，媒体消息不再把 `[照片]` 预览重复打印一遍。

### Planned

- 真正的 secret chat 握手（X25519 交换 + 指纹核对）与 skipped key 持久化（见 docs/ROADMAP.md 0.5）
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