# HGTP/1 — HarmonyGram Transport Protocol

一个**自研**的二进制应用层协议。设计目标只有三个：帧小、可严格校验、乱序可对账。

> 与 Telegram 的 MTProto **不兼容、不互通**。本文件借鉴其公开的 `msg_id` / `pts` / `seq` 思想，用于解决同样的问题：在不可靠网络上，客户端如何确认"我到底漏没漏消息"。

## 帧格式

所有整数小端序（little-endian），长度前缀为 LEB128 变长整数。

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `msg_id.hi` | u32 | 秒级时间戳 |
| `msg_id.lo` | u32 | 同一秒内的序号 × 4 |
| `method` | string | 方法名，如 `messages.sendMessage` |
| `payload` | bytes | 方法参数（由各方法自行定义） |

`string` 与 `bytes` 均为 `varUint length || data`。字符串强制 UTF-8，解码端拒绝过长编码、代理对截断与孤立代理。

## msg_id

```
msg_id = (unix_seconds << 32) | (counter * 4)
```

- 客户端生成的 id 低两位恒为 0，为将来的路由标志位留空间。
- `MsgIdGenerator` 保证**严格单调**：同秒递增 counter，跨秒重置 counter。
- 时钟回拨直接抛 `ClockSkewError`，不做"补偿性猜测"——错误的 id 会让服务端永久拒收。
- 从网络观察到的 id 通过 `observe()` 折入生成器，并学习 `server - local` 时差（窗口 ±300s），使时钟漂移设备仍能产出合法 id。
- 64 位 id 在 ArkTS 侧用 `{ hi, lo }` 两个 u32 表示，不用 `bigint`：数据库绑定、索引、序列化都更直接。

## 更新对账：pts / seq / qts

服务端为每个账号维护三条单调序列：

| 序列 | 单调性 | 用途 |
| --- | --- | --- |
| `pts` | 逐条消息 +1，一批 +`pts_count` | 会话内容（新消息、编辑、删除） |
| `seq` | 每个 updates 容器 +1 | 容器顺序，`0/1` 表示无内容容器 |
| `qts` | 单调 | 私密聊天等旁路序列 |

客户端保存三元组，批量应用时按以下顺序判定（`PtsTracker.apply`）：

1. **seq 断裂** → `seq-gap`，回退到 `updates.getDifference`。
2. `pts > local.pts` 且 `pts - pts_count > local.pts` → `pts-gap`，返回待补区间 `[local.pts+1, pts-pts_count]`。
3. `pts - pts_count < local.pts` → 重叠批次，按 `duplicate` 丢弃（幂等）。
4. 其他可应用情况 → `applied`，同时推进 `date`（取最大值，保证服务端时间单调）。

不可协商的规则：**空洞必须显式返回给调用方**。静默跳过空洞的客户端，用户表现出的症状是"偶尔丢消息"，且永不自愈。

## 幂等性

- 消息以 `(chat_id, msg_id)` 为唯一键，重复投递不会产生第二条。
- reducer 对已存在的 `msg_id` 直接返回原状态（引用相等），便于 UI 层做无变化短路。
- 删除产生墓碑（`deleted = true`，正文清空）而不是移除行：索引稳定，游标不会错位。

## 版本化

- 方法名带命名空间（`auth.*`、`messages.*`、`updates.*`），新增方法不影响旧客户端。
- 破坏性变更通过 `method` 后缀升版本（如 `messages.sendMessage.2`），并在 `docs/CHANGELOG` 记录弃用时间点。
- 帧头暂未包含协议版本号：先用方法级版本化，等出现跨版本协商需求再引入，避免过早设计。

## 传输安全

- 传输层使用 TLS（`https` / `wss`）。
- 本地记录加密用 HUKS 托管的 AES-256-GCM，密钥不出 TEE；`nonce || ciphertext || tag` 结构见 `commons/crypto`。

## 媒体描述符

消息可以不携带正文而携带一个附件描述符。编码顺序固定（`u8 kind | u8 flags | u32 fileId | u32 size | string mime | 可选字段`），flags 的第 0/1/2 位分别表示存在尺寸、时长、缩略图：

```
kind      1=照片 2=文件 3=语音 4=视频（只增不改，未知值直接拒绝）
flags     bit0 尺寸(宽+高)  bit1 时长(ms)  bit2 缩略图 fileId
mime      1..128 字节，空串或超长都是协议错误
```

不可协商的规则：

1. **未知 kind 或未知 flag 位一律抛错**，不猜、不忽略。老客户端遇到新类型应当明确显示"需要升级"，而不是把语音渲染成空白。
2. 宽高必须成对出现且为正数；只给一半属于编码错误。
3. 正文仍然填一行预览（`[照片]` / `[文件] application/pdf`），让会话列表、搜索和读屏在没有解码媒体时也能工作。

字节向量见 `spec/hgtp1-vectors.json` 的 `media` 段，两端逐字节对拍。

## 联系人搜索

评分是纯函数，两端必须给出同一顺序（否则用户换设备会看到列表跳动）。查询归一化固定五步：NFD → 去掉 U+0300..U+036F → 小写 → trim → 折叠空白。

| 命中方式 | 分数 |
| --- | --- |
| 姓名完全相等 | 120 |
| @用户名完全相等 | 115 |
| 姓名前缀 | 110 |
| 词首前缀 | 100 |
| 用户名前缀 | 95 |
| 姓名子串 | 80 |
| 用户名子串 | 75 |
| 姓名首字母（CJK 取首字） | 70 |
| 号码包含（≥3 位） | 60 |
| 模糊子序列 | 50 |

排序：分数降序 → 归一化姓名升序 → userId 升序。末尾两个兜底键不是装饰：缺了它们，同分联系人在连续按键之间会互换位置。

## Secret chats

已实现的是**对称链棘轮**，即 Signal Double Ratchet 的对称半边：

```
root   = HKDF-SHA256(X25519 共享密钥, salt, "hgtp1-secret-root-v1")
i2r    = HKDF-SHA256(root, salt, "hgtp1-secret-i2r-v1")
r2i    = HKDF-SHA256(root, salt, "hgtp1-secret-r2i-v1")
MK     = HMAC-SHA256(CK, 0x01)      CK' = HMAC-SHA256(CK, 0x02)
nonce  = sessionId(LE4) || counter(LE4) || 0^4
AAD    = version(u8) || sessionId(LE4) || counter(LE4)
帧体   = AES-256-GCM(MK, nonce, plaintext, AAD)
```

`salt` 由双方公钥按规范顺序哈希得到，绑定握手；不绑定的话，一侧的 DH 输出可以被反射回另一侧的方向。

诚实范围（写进代码注释也写在这里）：

- **没有 DH ratchet**，所以没有 post-compromise security：长期密钥泄露后，攻击者可以解后续消息。
- skipped key 只在内存里，进程重启即失，需要调用方持久化。
- **没有经过审计**，不要用于真实敏感通信。
- 握手（X25519 + 指纹核对）在密钥交换层完成，客户端不会为"对端不在场"的会话伪造一个绿锁；离线演示模式的会话在 UI 上明确标注"未与对端协商"。

拒绝条件：重放（counter 已过窗口）、超前超过 `MAX_SKIP=2000`、跨 sessionId、GCM tag 校验失败。每次解密失败都会把原因暴露给调用方并记在会话状态里，而不是静默丢包。

## 文件服务：以偏移量为契约

文件传输不按"块"定义，而按**偏移量**定义。这条规则是整个断点续传的地基：

| 方法 | 请求 | 响应 |
| --- | --- | --- |
| `files.allocate` | size、sha256、mime | 文件 id（同一摘要幂等） |
| `files.uploadChunk` | fileId、offset、bytes | 服务端**已落盘**的偏移量 |
| `files.downloadRange` | fileId、offset、length | 该区间的字节，仅 EOF 可短读 |

客户端从不相信自己的进度：上传循环读 `committed`，只要它比上次大就从那里继续，相等即视为"服务端没存住"、按退避重试，超过 `maxAttempts` 直接抛错。进程被杀、socket 断开、网络切换之后，重连只要再问一次偏移量即可继续——这也是为什么不把"发送第 N 块"当作状态。

失败分类：`committed` 落在 `[offset, offset+len]` 之外是协议违例（不可重试），区间返回空是暂时性故障（可重试），5xx/408/429 可重试、4xx 不可重试。下载结束前必须校验 SHA-256：偏移算术可以自洽，而服务端上的字节完全可能属于另一个版本的文件。

HTTP 绑定（`commons/network/FileRpcTransport.ets` 与 `ios/Package/.../FileServiceClient.swift`）：

```
POST /files                     X-File-Size / X-File-Sha256 / X-File-Mime -> 十进制 fileId
PUT  /files/{id}?offset=N       body = 分片            -> 十进制已落盘偏移量
GET  /files/{id}?offset=N&length=M                     -> 字节
```

摘要算法是增量 SHA-256（FIPS 180-4），按流计算，2 GB 视频不会被读进内存。切片默认 256 KiB：这是"单请求开销"与"续传粒度"的折中。

## Double Ratchet 与 post-compromise security

链棘轮能保证前向安全，但保证不了**被攻破之后**的安全：长期密钥或完整状态一旦泄露，后续消息全部可读。DH 棘轮补的就是这一段。

```
RK0    = HKDF-SHA256(sharedSecret, sessionSalt(sessionId), "hgtp1-double-ratchet-root-v1", 32)
RK',CK = HKDF-SHA256(X25519(自身私钥, 对端棘轮公钥), salt=RK, info 同上, 64)  → 拆 32/32
MK     = HMAC-SHA256(CK, 0x01)      CK' = HMAC-SHA256(CK, 0x02)
nonce  = sessionId(LE4) || counter(LE4) || 0^4
```

头布局（同时是 AAD，逐字段绑定）：`version(u8) || sessionId(LE4) || previousChainLength(LE4) || counter(LE4) || block(ratchetPub, 32)`。头被改写一位，GCM 校验就失败——投递方无法把消息"搬"到另一条链上。

一次棘轮步骤（收到新的对端公钥时）：

1. 先用 `previousChainLength` 把旧接收链上"对端已经跳过"的消息密钥全部存下（`chainTag:counter` → MK），否则在途消息会永久不可解。
2. 用旧自身私钥 × 新对端公钥推进 root，得到接收链。
3. 生成新的自身密钥对，再用它 × 同一对端公钥推进 root，得到发送链。

第 3 步是 PCS 的来源：攻击者手里的 root 已经被第 2 步作废，而第 3 步需要的私钥是在窃取**之后**才生成的。测试里把这句写成了可执行断言：偷走完整快照的攻击者能读窃取前后的在途消息（这部分损失是暂时的、也是定义的一部分），但读不了受害者棘轮之后发出的消息。

边界，明确写下来：

- 无 header encryption，无 X3DH prekey bundle（初始共享密钥由调用方提供）；没有这两样，元数据仍然可见，首次会话建立也不抗中间人。
- skipped key 只在内存，`exportState()`/`fromState()` 提供了持久化形状，但落盘加密要调用方负责。
- 上限：`RATCHET_MAX_SKIP=2000` 窗口、`RATCHET_MAX_STORED_KEYS=1000` 存储上限，超限即抛错而不是静默丢消息。
- 未审计。