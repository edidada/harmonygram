# 架构说明

## 目标

一个能长期演进、能被多人并行开发的鸿蒙 IM 客户端。所谓"工业级"，在这个仓库里落实为四条可验证的约束：

1. **依赖只能单向流动**：`app → features → commons`，HAR 之间不允许反向依赖或环（`scripts/check-module-config.mjs` 检测）。
2. **内核与平台解耦**：`commons/core` 零 `@ohos.*` 依赖，逻辑在 Node 上可测。
3. **状态只有一个真相源**：服务端更新经 `applyUpdate` 归约成不可变 `ChatState`，UI 只做投影。
4. **失败必须显式**：协议层的空洞（`pts-gap` / `seq-gap`）、发送失败、时钟回拨都有具名结果类型，不吞异常。

## 模块职责

| 模块 | 类型 | 职责 | 关键文件 |
| --- | --- | --- | --- |
| `app` | entry HAP | Ability 生命周期、页面路由、日志 sink 安装、Composition Root | `EntryAbility.ets`、`runtime/AppRuntime.ets`、`pages/Index.ets` |
| `commons/core` | HAR | HGTP/1 编解码、`msg_id` 生成、`pts/seq` 对账、会话 reducer、日志门面 | `protocol/Bytes.ts`、`MsgId.ts`、`PtsTracker.ts`、`UpdateReducer.ts` |
| `commons/network` | HAR | 二进制 HTTP / WebSocket 载体、RPC 关联与重试 | `HttpTransport.ets`、`WsTransport.ets`、`RpcClient.ets`、`policy/RetryPolicy.ts` |
| `commons/database` | HAR | `relationalStore` 表结构、版本迁移、消息窗口查询 | `Schema.ts`、`DatabaseHelper.ets`、`MessageDao.ets` |
| `commons/crypto` | HAR | HUKS 托管密钥 + AES-256-GCM 记录加密 | `CryptoProvider.ts`、`OhosCryptoProvider.ets` |
| `commons/ui` | HAR | 设计令牌、可复用展示组件、纯函数格式化 | `Theme.ets`、`MessageBubble.ets`、`format/TimeFormat.ts` |
| `features/auth` | HAR | 登录状态机 + 页面 | `AuthViewModel.ts`、`LoginPage.ets` |
| `features/chatlist` | HAR | 会话列表投影 + 页面 | `ChatListViewModel.ts`、`ChatListPage.ets` |
| `features/chat` | HAR | 会话内消息、乐观发送、重试 | `ChatViewModel.ts`、`ChatPage.ets`、`MessageComposer.ets` |

## 数据流

```
WebSocket 帧
   │  BytesReader
   ▼
UpdatesEnvelope ──► PtsTracker.apply() ──┬─ applied ──► Update[] ──► ChatListViewModel.applyAll()
                                         ├─ duplicate（丢弃）
                                         └─ gap  ──► getDifference(from, to) 重新拉取
                                                        │
                                                        ▼
                                            MessageDao（窗口落库）
                                                        │
                                                        ▼
                                   ChatState（不可变）──► @State / @Prop ──► ArkUI
```

设计要点：

- **`PtsTracker` 在 reducer 之前**。空洞必须在对账层拦住，否则 reducer 会把"缺了一条"的状态当成正常状态渲染出去。
- **UI 组件不持有业务状态**。页面（`@Entry`）持有 ViewModel 与 `@State`，展示组件只接收不可变的 props 和意图回调。这样 `ChatPage`/`ChatListPage` 不需要自定义构造函数（ArkUI 不支持），也避免状态在多层 `@ObjectLink` 里扩散。
- **发送是乐观但可追溯的**。`msg_id` 在网络调用之前铸造，失败重试复用同一 id，服务端据此去重。

## ArkTS 约定

- 显式类型标注，禁止 `any`、`as unknown`、非空断言 `x!`（规则门禁强制）。
- 不使用对象解构与结构类型（ArkTS 严格模式限制），领域对象一律声明为 `interface`。
- 日志统一走 `Logger` 门面：`commons/core` 不能调 `hilog`，由 `EntryAbility` 在启动时注入 sink。
- 事件与回调使用箭头函数成员，禁用 `bind`。

## 错误处理策略

| 层次 | 策略 |
| --- | --- |
| 传输层 | 抛出 `TransportError`，携带 `retryable` 与 `statusCode`；只对 408/425/429/5xx 和网络故障重试 |
| RPC | 重试达上限后向上抛，调用方负责呈现；业务拒绝不重试 |
| 协议层 | `ProtocolError`：截断帧、非法 UTF-8、越界变长整数一律拒绝，绝不"尽力猜" |
| 同步层 | `pts-gap` / `seq-gap` 返回待补区间，交给 `getDifference` |
| UI | 展示组件不捕获异常；ViewModel 把失败转成可渲染状态（`failed` + 可重试） |

## 尚未决策的部分

媒体与文件、群聊权限模型、多端会话漫游、端到端加密的具体协议，都还是开放问题，讨论记录在 `docs/adr/`。新增重大设计前请先提 ADR。