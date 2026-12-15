<div align="center">

# HarmonyGram

**面向 HarmonyOS NEXT 的开源即时通讯客户端 · ArkTS / ArkUI / Stage 模型**

</div>

一个按"工业级"标准搭起来的 IM 客户端工程：清晰的分层与模块边界、可被 CI 真实执行的协议核心单测、多模块清单门禁，以及一条**诚实地报告"没跑"而不是"跑绿"**的鸿蒙构建流水线。

> 工程结构对标开源 Telegram 客户端（TDLib + Telegram for Android）的组织方式：协议/状态机内核与 UI 彻底分离、按 feature 切模块、同步状态用 `pts/seq/qts` 单调对账。
> **本仓库与 Telegram 无任何关联，也不与其线上协议互通**，只借鉴其公开的架构思想。

## 当前状态

`0.1.0` 是一个**可构建、可测试、可扩展的骨架**，不是功能完备的产品：

| 能力 | 状态 |
| --- | --- |
| 多模块工程（1 entry + 8 HAR） | 已完成 |
| HGTP/1 协议内核：msg_id、二进制编解码、pts/seq 对账 | 已完成，97 个单测覆盖 |
| 聊天列表 / 会话 / 登录 ArkUI 页面 | 已完成（离线示例数据，可直接跑起来） |
| 本地持久化（relationalStore + 迁移框架）、HUKS 加密 | 接口与实现已就位，随同步层一起接 |
| 服务端、真实网络会话、媒体、端到端加密 | 未实现，见 [docs/ROADMAP.md](docs/ROADMAP.md) |

## 架构总览

```
app (entry HAP)          能力入口、页面路由、Composition Root
├── features/auth        手机号登录与验证码状态机
├── features/chatlist    会话列表投影（搜索、置顶、未读）
├── features/chat        会话内消息、乐观发送与失败重试
└── commons
    ├── core             纯 TS：HGTP 编解码 / msg_id / pts 对账 / 会话 reducer（零 @ohos 依赖）
    ├── network          HTTP + WebSocket 传输、RPC 关联、指数退避重试
    ├── database         relationalStore 表结构、迁移、消息 DAO
    ├── crypto           HUKS 托管的 AES-256-GCM 记录加密
    └── ui               设计令牌与复用组件（Avatar / MessageBubble / ChatListItem）
```

关键取舍：**`commons/core` 不允许 import `@ohos.*` 或 `@kit.*`**（由 `scripts/check-arkts-rules.mjs` 强制）。好处是协议与状态机的全部逻辑可以在普通 GitHub 托管 runner 上用 Node.js + Vitest 真跑，而不是"要连真机才知道错没错"。

详见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 与 [ADR-0001](docs/adr/0001-module-layering.md)。

## 快速开始

需要 DevEco Studio 5.0（API 12）及以上。

```bash
git clone https://github.com/harmonygram/harmonygram.git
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
| `ci.yml` | PR / push main | 模块清单门禁、ArkTS 规则门禁、Node 20+22 双版本单测与覆盖率、Conventional Commits 校验 | 否 |
| `harmony-build.yml` | PR（改动代码）/ push main / 手动 | 下载公开镜像的 Command Line Tools → `ohpm install` → `hvigorw assembleHap` → HAP artifact | 否（托管 runner 自取工具链） |
| `release.yml` | `v*.*.*` tag | 版本一致性校验、构建、发布 GitHub Release 并附带 HAP | 否（缺 SDK 时只发布源码） |
| `codeql.yml` | PR / 每周 | JavaScript/TypeScript 静态安全分析 | 否 |

鸿蒙工具链本身可以从华为云公开镜像拉到托管 runner 上（`repo.huaweicloud.com/harmonyos/ohpm/`），所以 `assembleHap` 就在 `ubuntu-latest` 上真跑，产物是 `harmonygram-hap` artifact。首次编译才暴露的那些 ArkTS 硬约束（缺 `AppScope`、`.ts` 不能引 `.ets` 入口等）记在 [docs/CI.md](docs/CI.md)。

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