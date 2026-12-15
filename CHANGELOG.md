# 变更日志

本文件格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

### Added

- 媒体缩略图：`MediaUris`（按 `fileId` 索引本机副本）+ `MessageBubble` 真实渲染——已发送/已选中的照片与视频显示图片本身，没有副本时仍退回带标签的占位块，不会出现裂图。
- CI：`ubuntu-latest` 上用公开镜像的 Command Line Tools 真编 HAP（含 `sha256` 校验与缓存），`windows-latest` 承担清单门禁、ArkTS 规则与单测；`release.yml` 复用同一条构建，不再需要自托管机器才附产物。
- 可选的自托管 Windows 构建 job（`HARMONY_WIN_READY`）：公开镜像只有 Linux 版工具链，Windows 出 HAP 必须有装了 DevEco Studio 的机器。
- 托管 `windows-latest` 也能编 HAP：`HARMONY_WIN_TOOLCHAIN_URL` 指向一个含 `sdk/`、`hvigorw.bat`、`ohpm.bat`、`node.exe` 的包即可，`scripts/pack-win-toolchain.ps1` 负责从本机 DevEco 裁剪打包（约 1.2 GB，跳过 native 与 previewer）。

### Fixed

- HAP 第一次真正编译暴露的问题：缺 `AppScope/app.json5`；`.ts` 引用 `.ets` 入口（`@harmonygram/core` 改为单一 `.ts` barrel）；`TransportError` 跨 `.ts`/`.ets` 当 `Error` 传；`Avatar.size`、`onAttach` 撞内置 attribute；`@Entry` 根节点不是容器；`ForEach` 收到 `ReadonlyArray`。
- HUKS：`HUKS_TAG_KEY_PURPOSE` 不存在（应为 `HUKS_TAG_PURPOSE`），`HUKS_TAG_AE_TAG_LEN` 在 API 13 上没有，`updateSession` 收 `Uint8Array` 而非 `ArrayBuffer`，`outData` 是可选的。
- HKDF/GCM：输入密钥材料自 API 12 起在 `HKDFSpec.key` 里、`generateSecretSync` 只收 spec；`GcmParamsSpec` 必填 `algName`。

### Added

- 文件服务（两岸同时实现）：以**偏移量**为契约的分片断点续传。
  - `commons/core/files/FileTransfer.ts` 与 `FileTransfer.swift`：`FileUploader`（allocate → 循环分片 → 以服务端 `committed` 为进度，无进展按 250ms 起步、上限 8s 退避重试，超 `maxAttempts` 抛错而不是假装成功）、`FileDownloader`（窗口下载 + SHA-256 校验）、`hashSource` 流式摘要；
  - `Sha256.ts` / `Checksum.swift`：增量 SHA-256（FIPS 180-4），2 GB 视频不入内存；
  - HTTP 绑定：`FileRpcTransport.ets`（`@kit.NetworkKit`）与 `FileServiceClient.swift`（URLSession），5xx/408/429 可重试、4xx 不可重试；
  - 默认分片 256 KiB，`TransferOptions` 的 `sleep` 可注入，测试不真睡。
- Double Ratchet（两岸同时实现）：`DoubleRatchet.ts` / `DoubleRatchet.swift` 完整 DH 棘轮——root KDF、头字段全部绑进 AAD、`RATCHET_MAX_SKIP=2000` 乱序窗口、`RATCHET_MAX_STORED_KEYS=1000` 存储上限、`exportState()/fromState()` 快照。
  - **post-compromise security**：攻击者拿到完整状态后能读窃取前后的在途消息，但读不了受害方棘轮之后发出的消息；这条写成了可执行断言（两岸各一份）。
- `spec/hgtp1-vectors.json` 增加 `sha256`（含 55/56/64 字节填充边界）与 `ratchet`（4 次发送共 8 步，逐字节头与密文）两段，Swift 侧 `FeatureVectorTests` 复现。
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
- `commons/core/index.ets` 补齐导出：媒体、联系人、棘轮、SHA-256、文件传输。此前该 barrel 只导出了协议核心，App 侧拿不到这些类型，而 Node 侧走 `index.ts`（`export *`）所以测试一直是绿的——这种"只有 HAP 构建会炸"的漂移不再留着。
- AEAD 解密失败在棘轮里统一转成 `ProtocolError`：平台原生错误（Node 的 `Unsupported state...`、CryptoKit 的 `authenticationFailure`）不该泄漏到调用方，否则两个客户端对同一段坏数据报出不同异常。

### Planned

- 真正的 secret chat 握手（X25519 交换 + 指纹核对）与 skipped key 持久化（见 docs/ROADMAP.md 0.5）
- `SyncWorker`：WebSocket 长连接、心跳与空洞自愈（见 docs/ROADMAP.md 0.2）
- 文件服务的 UI 接线：上传进度回显、下载落盘与本地缓存（协议与服务层已就位，见 ROADMAP 0.3）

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