<div align="center">

# HarmonyGram

**开源即时通讯客户端 · HarmonyOS NEXT（ArkTS/ArkUI）+ iOS（Swift/SwiftUI）双端**

</div>

一个按"工业级"标准搭起来的 IM 客户端工程：清晰的分层与模块边界、可被 CI 真实执行的协议核心单测、多模块清单门禁，以及一条**诚实地报告"没跑"而不是"跑绿"**的鸿蒙构建流水线。iOS 端用同一份协议规格，靠跨语言向量文件保证两端字节一致。

> 工程结构对标开源 Telegram 客户端（TDLib + Telegram for Android）的组织方式：协议/状态机内核与 UI 彻底分离、按 feature 切模块、同步状态用 `pts/seq/qts` 单调对账。
> **本仓库与 Telegram 无任何关联，也不与其线上协议互通**，只借鉴其公开的架构思想。

## 当前状态

`0.1.0` 是一个**可构建、可测试、可扩展的骨架**，不是功能完备的产品：

| 能力 | 状态 |
| --- | --- |
| 多模块工程（1 entry + 9 HAR） | 已完成 |
| HGTP/1 协议内核：msg_id、二进制编解码、pts/seq 对账 | 已完成，18 个测试文件覆盖，行覆盖 92.9% |
| 聊天列表 / 会话 / 登录 / 联系人 ArkUI 页面 | 已完成（离线示例数据，可直接跑起来） |
| 媒体消息（照片/视频/语音/文件描述符 + 气泡渲染 + 选择器） | 已完成；缩略图与上传进度回显待接线 |
| 文件服务（分片上传/下载、断点续传、流式 SHA-256 校验） | 协议与服务客户端已完成（两岸）；UI 仍走占位块 |
| 联系人搜索（跨端一致的评分排序 + 分节浏览） | 已完成，ArkTS 与 Swift 共用同一套规则与向量 |
| E2E secret chat（Double Ratchet + AES-256-GCM + 乱序容忍 + **PCS**） | 密码学已完成且有 PCS 断言；**无握手、无 header 加密、未审计** |
| 本地持久化（relationalStore + v2 媒体列迁移）、HUKS 加密 | 接口与实现已就位，随同步层一起接 |
| 服务端、真实网络会话 | 未实现，见 [docs/ROADMAP.md](docs/ROADMAP.md) |

## iOS 客户端

`ios/` 下是同一后端的 Swift 客户端，分层照搬 Telegram-iOS 的切法（`TelegramCore`/`Postbox` → `HarmonygramCore`，`MtProtoKit`/`TelegramApi` → `HarmonygramAPI`，`TelegramUI` → `App/`），协议仍是本仓库的 HGTP/1，**不与 Telegram 服务端互通**。

```bash
swift test --package-path ios/Package     # 库 + 测试，不需要 Xcode
cd ios && brew install xcodegen && xcodegen generate --spec project.yml
```

两端共用 `spec/hgtp1-vectors.json`：由 ArkTS 实现生成，Swift 侧 `VectorConformanceTests` 逐字节复现。任一侧改了编码格式，另一侧的测试就会红。详见 [ios/README.md](ios/README.md)。

本账号没有 macOS runner（`macos-14` 直接被拒、`macos-13/15` 排队不调度），所以 `ios.yml` 的 Swift 单测跑在 `swift:5.9-jammy` 容器里——`HarmonygramCore`/`HarmonygramAPI` 只依赖 Foundation，这是设计约束不是巧合；SwiftUI 层只做 `swiftc -parse` 语法门禁，模拟器构建放在手动 `workflow_dispatch` 输入后面，缺 runner 时显示 skipped 而不是绿。细节见 [docs/CI.md](docs/CI.md)。

## 架构总览

```
app (entry HAP)          能力入口、页面路由、Composition Root
├── features/auth        手机号登录与验证码状态机
├── features/chatlist    会话列表投影（搜索、置顶、未读）
├── features/chat        会话内消息、附件、乐观发送与失败重试、secret chat 状态
├── features/contacts    联系人与 @用户名搜索（评分排序 + 字母分节 + 多选）
└── commons
    ├── core             纯 TS：HGTP 编解码 / msg_id / pts 对账 / 会话 reducer / 媒体描述符 / 联系人评分 / SHA-256 / 文件传输 / 双棘轮（零 @ohos 依赖）
    ├── network          HTTP + WebSocket 传输、RPC 关联、文件分片传输、指数退避重试
    ├── database         relationalStore 表结构、迁移、消息 DAO
    ├── crypto           HUKS 托管的 AES-256-GCM 记录加密、cryptoFramework 棘轮原语、X25519
    └── ui               设计令牌与复用组件（Avatar / MessageBubble / ChatListItem）
```

关键取舍：**`commons/core` 不允许 import `@ohos.*` 或 `@kit.*`**（由 `scripts/check-arkts-rules.mjs` 强制）。好处是协议与状态机的全部逻辑可以在普通 GitHub 托管 runner 上用 Node.js + Vitest 真跑，而不是"要连真机才知道错没错"。

详见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 与 [ADR-0001](docs/adr/0001-module-layering.md)。

## 快速开始

需要 DevEco Studio 5.0（API 12）及以上。

```bash
git clone https://github.com/edidada/harmonygram.git
cd harmonygram
# 用 DevEco Studio 打开工程根目录，等待 hvigor 同步完成（hvigorw 由 IDE 首次同步生成）
# 然后在 IDE 里选择签名配置，运行 app 模块
```

不装 DevEco 也能跑的部分（这就是 CI 每天在做的事）：

```bash
npm ci
npm run typecheck    # 协议核心 + 传输策略 + 三个 feature 的 ViewModel
npm run lint         # ArkTS 规则门禁 + 多模块清单门禁
npm test             # 97 个单测
npm run coverage     # 覆盖率阈值：行/函数/语句 85%，分支 80%
```

Demo 构建使用离线回声通道（`EchoSendChannel`），登录时输入任意 11 位手机号与 5 位验证码即可进入会话列表；接真实后端只需替换 `AppRuntime` 里的 `SendChannel` 与 `PhoneAuthService`。

## CI 流水线

| Workflow | 触发 | 内容 | 需要鸿蒙 SDK |
| --- | --- | --- | --- |
| `ci.yml` | PR / push main | 模块清单门禁、ArkTS 规则门禁、单测与覆盖率（`ubuntu-latest` 的 Node 20/22 + `windows-latest` 的 Node 22）、Conventional Commits 校验 | 否 |
| `harmony-build.yml` | PR（改动代码）/ push main / 手动 / release 调用 | 下载公开镜像的 Command Line Tools → `ohpm install` → `hvigorw assembleHap` → HAP artifact；另有休眠的自托管 Windows job（`HARMONY_WIN_READY`） | 否（托管 runner 自取工具链） |
| `release.yml` | `v*.*.*` tag | 版本一致性校验、复用 `harmony-build` 出 HAP、发布 GitHub Release 并附上产物 | 否 |
| `codeql.yml` | PR / 每周 | JavaScript/TypeScript 静态安全分析 | 否 |

鸿蒙工具链本身可以从华为云公开镜像拉到托管 runner 上（`repo.huaweicloud.com/harmonyos/ohpm/`），所以 `assembleHap` 就在 `ubuntu-latest` 上真跑，产物是 `harmonygram-hap` artifact。`windows-latest` 承担静态门禁与单测——它能跑 Node 侧的一切，但装不出 Windows 版 ark 编译器（公开镜像只发 Linux 版 Command Line Tools），HAP 在 Windows 上只能靠带 DevEco Studio 的自托管机器。首次编译才暴露的那些 ArkTS 硬约束记在 [docs/CI.md](docs/CI.md)。

## 质量门槛

- 协议内核：变长整数/64 位 id 的编解码边界、UTF-8 严格性、`msg_id` 单调性与时钟回拨、`pts/seq` 乱序与空洞检测、reducer 的乱序插入与去重。
- 传输策略：指数退避上限、抖动区间、可重试状态码分类。
- 业务状态机：登录阶段迁移、发送失败重试复用同一 `msg_id`。
- 清单门禁：模块图、依赖环、资源引用、路由页文件、版本一致性，任一不合规直接 fail。

## 文档

- [架构说明](docs/ARCHITECTURE.md) · [协议 HGTP/1](docs/PROTOCOL.md) · [CI 与 HAP 构建](docs/CI.md) · [路线图](docs/ROADMAP.md)
- [贡献指南](CONTRIBUTING.md) · [安全策略](SECURITY.md) · [变更日志](CHANGELOG.md)

## 许可证

Apache License 2.0，见 [LICENSE](LICENSE)。