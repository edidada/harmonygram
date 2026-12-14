# 安全策略

## 报告漏洞

请通过 GitHub 的私有渠道报告：

1. 打开仓库的 **Security** 标签页 → **Advisories** → **Report a vulnerability**；
2. 或发邮件至 `security@harmonygram.example`（PGP 公钥见仓库主页）。

请**不要**在公开 issue 中披露细节。我们会在 3 个工作日内确认收到，并在 30 天内给出修复计划或说明。

## 支持范围

只对最新 release 与 `main` 分支提供安全修复。

## 我们的安全模型（当前）

| 层 | 现状 |
| --- | --- |
| 传输 | HTTPS / WSS，依赖系统 TLS；不做证书钉扎 |
| 本地存储 | `relationalStore` 开启加密；消息正文加密由 `commons/crypto` 负责 |
| 密钥 | HUKS 托管，密钥材料不出 TEE；签名/加密在会话内完成 |
| 认证 | 手机号 + 5 位验证码，登录态由服务端下发 token |
| 端到端加密 | **尚未实现**，不要把它当作已具备的能力 |

## 已知的非目标

- 不防御已取得设备 root 权限的攻击者读取解密后的内存。
- 不做屏幕录制/截图防护（后续可能在敏感会话中作为可选项）。
- 不承诺对元数据（在线状态、发送时间）的隐藏。

## 依赖安全

- Dependabot 每周检查 npm 与 GitHub Actions 依赖。
- CodeQL 对 JavaScript/TypeScript 执行 `security-and-quality` 查询，PR 与每周定时各跑一次。
- CI 使用最小权限 `permissions: contents: read`，仅 release 需要 `contents: write`。