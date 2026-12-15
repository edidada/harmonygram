# 路线图

路线图按"能验证"的方式拆分：每一项都写明完成判据，避免出现"看起来做完了"的功能。

## 0.1 — 工程骨架（已完成）

- [x] 1 entry + 9 HAR 的多模块工程与依赖门禁
- [x] HGTP/1 编解码、`msg_id`、`pts/seq` 对账与 reducer（15 个测试文件，行覆盖 93.9%）
- [x] 登录 / 会话列表 / 会话页 / 联系人页 ArkUI 实现（离线示例数据）
- [x] 媒体消息：描述符编解码、数据库 v2 迁移、气泡渲染、照片/文件选择器
- [x] 联系人搜索：归一化 + 评分排序 + 字母分节，ArkTS 与 Swift 同一套向量
- [x] HUKS AES-256-GCM 记录加密封装
- [x] 链式棘轮 secret chat（含 UI 开关与指纹展示）
- [x] 分层 CI（`ubuntu-latest` / `windows-latest` / `macos-latest` 静态门禁 + 单测 + 覆盖率 + 托管 Ubuntu HAP 构建 + Swift 容器与 macOS 构建测试）

## 0.2 — 能连上服务端

- [ ] `SyncWorker`：WebSocket 长连接 + 心跳 + 断线重连（指数退避复用 `RetryPolicy`）
- [ ] `getDifference` 空洞自愈：`pts-gap` → 拉取区间 → 落库 → 重放 reducer
- [ ] `MessageDao` 窗口分页接入会话页（向上翻页、未读定位）
- [ ] 会话列表冷启动从 SQLite 恢复，而不是示例数据
- **判据**：飞行模式下发 20 条消息、重启 App、恢复网络，服务端与本地最终一致，无重复无丢失。

## 0.3 — 多端与媒体

- [x] 文件服务（协议 + 客户端）：偏移量契约的分片上传/下载、断点续传、流式 SHA-256 校验（`files/FileTransfer.ts`、`FileTransfer.swift`、`FileRpcTransport.ets`、`FileServiceClient.swift`）
- [x] 本地已有副本的图片/视频显示真实缩略图（`MediaUris` 按 fileId 索引 + `MessageBubble` 渲染，无副本时仍走占位块）
- [ ] 远端缩略图拉取与懒加载（缩略图仍由发送方本机提供，下载链路未接）
- [ ] 上传进度回显（服务层已就位，UI 仍是 pending/failed 两态）
- [ ] 多端已读与已删除同步
- **判据**：两端同时在线，一端删除，另一端 2 秒内消失且刷新后不复活。

## 0.4 — 群聊与权限

- [ ] 群成员与管理员角色、发言权限
- [ ] 大群（>1000 人）更新压缩与增量成员列表
- **判据**：1000 人群连续 24h 消息注入测试，内存增长与 pts 游标均线性可控。

## 0.5 — 端到端加密

- [x] 对称链棘轮 + 乱序容忍 + 重放拒绝（`commons/core/crypto/ChainRatchet.ts`、`SecretChat.swift`）
- [ ] 真正的握手：X25519 公钥交换、salt 绑定、指纹核对（现在 App 内是明确标注的本地演示会话）
- [x] DH ratchet 步骤与 post-compromise security（`crypto/DoubleRatchet.ts`、`DoubleRatchet.swift`，含快照恢复与 PCS 断言）
- [ ] skipped key 持久化（现在只在内存，重启即失；`exportState()/fromState()` 只提供形状）
- [ ] 群聊 Sender Keys 与密钥轮换
- [ ] 第三方审计
- **判据**：抓包无法还原明文；中间人替换公钥时双端必然出现告警。

## 持续事项

- 覆盖率阈值随代码量提升（当前 85/80，目标 90/85）
- 每个新模块必须自带 `test/` 与清单四件套，否则清单门禁失败
- 每次发布前更新 `CHANGELOG.md` 与协议兼容性说明