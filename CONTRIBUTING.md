# 为 HarmonyGram 贡献

## 环境

- DevEco Studio 5.0（API 12）及以上，Node.js 20 或 22。
- 只改非 UI 代码时不需要鸿蒙 SDK：`npm run verify` 在纯 Node 环境即可完成。

## 提交前自检

```bash
npm ci
npm run verify      # typecheck + ArkTS 规则 + 模块清单 + 单测
npm run coverage    # 覆盖率阈值（行/函数/语句 85%，分支 80%）
```

改动 ArkUI 或 `@kit.*` 调用时，必须在真机或模拟器上跑通一次并附截图，CI 无法替代这一步。

## 分支与提交

- 主分支 `main` 受保护：需要 PR、需要 CI 全绿、需要 1 个 review。
- PR 标题遵循 Conventional Commits：`feat(chat): optimistic send pipeline`、`fix(sync): stop dropping pts gaps`。
- 提交粒度按"可回滚的最小改动"切，不要一个 PR 混合重构与功能。

## 代码约定

| 规则 | 说明 |
| --- | --- |
| 显式类型 | 禁止 `any`、`as unknown`、非空断言 `x!`；门禁会拦 |
| 文件名 | `.ets` 组件用 PascalCase；barrel 固定 `index.ets` / `index.ts` |
| 日志 | 用 `Logger`，禁止 `console.*`；`commons/core` 不得直接调 `hilog` |
| 平台隔离 | `commons/core` 不允许 import `@ohos.*` / `@kit.*` |
| 错误 | 不用空 catch；协议错误用 `ProtocolError`，传输错误用 `TransportError` |
| 注释 | 只解释"为什么"，不复述代码 |

## 新增一个模块

1. 复制 `commons/core` 的清单四件套：`oh-package.json5`、`build-profile.json5`、`hvigorfile.ts`、`src/main/module.json5`。
2. 在根 `build-profile.json5` 的 `modules` 中登记，并在消费方的 `oh-package.json5` 里加 `file:` 依赖。
3. 保证 `npm run lint` 通过（会检查依赖环、资源引用、包名一致性）。
4. 纯逻辑放 `.ts` 并补 `test/` 用例；`@kit.*` 调用留在 `.ets`。

## 文档

架构或协议层面的改动，先提 ADR（`docs/adr/NNNN-title.md`），再改代码。ADR 需要写清背景、决策、代价与被否决的方案。

## 报告问题

- 缺陷：用 Bug report 模板，附版本号与 `hdc hilog` 日志。
- 安全问题：**不要**开公开 issue，见 [SECURITY.md](SECURITY.md)。