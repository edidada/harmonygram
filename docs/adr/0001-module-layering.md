# ADR-0001：模块分层与"内核零平台依赖"

- 状态：已接受
- 日期：2026-12-15

## 背景

鸿蒙工程的常见写法是把网络、数据库、UI 全部放在 entry 模块里，逻辑与 `@ohos.*` API 交织。后果是：

1. 任何逻辑改动都必须先连真机或模拟器才能验证，回归成本极高；
2. CI 只能做"能不能编译"的检查，测不到任何业务规则；
3. 多人并行开发时，entry 模块成为合并冲突热点。

## 决策

1. 工程按 `app → features → commons` 三层切分，依赖单向，禁止反向与环。
2. `commons/core` 只允许纯 TypeScript：不得 import `@ohos.*` / `@kit.*`，由 `scripts/check-arkts-rules.mjs` 的 `core-purity` 规则强制。
3. 平台能力（网络、存储、加密、日志）以**接口 + 实现**的方式提供，核心层只依赖接口。
4. 所有 ViewModel 与协议逻辑写成 `.ts`，由 Node 侧 `tsconfig.node.json` + Vitest 编译执行；`.ets` 只保留 ArkUI 组件与平台调用。

## 代价

- 需要维护两份编译入口（`index.ets` 给 hvigor，`index.ts` 给 Node），并由别名把 `@harmonygram/core` 指到 Node 可读的 barrel。
- 平台调用多一层接口转发，代码量略增。
- 团队必须遵守规则，否则门禁会拦下 PR。

## 收益

- 协议内核、状态机、发送管线在普通 GitHub runner 上即可回归，与设备无关。
- 换实现（例如把 HTTP 换成 QUIC）不影响业务层。
- 新人可以只读 `commons/core` 就理解同步语义，不必先学鸿蒙 API。

## 被否决的方案

**方案 A：所有代码放 entry 模块。** 就是背景里描述的现状，验证成本不可接受。

**方案 B：用 HarmonyOS 模拟器做 CI。** 需要图形加速与华为账号，托管 runner 无法承载；改为把"能测逻辑"和"能验证 UI"分开：协议与状态机在托管 runner 上用 Node 单测覆盖，HAP 在托管 Ubuntu runner 上编译。

**方案 C：把核心逻辑做成 npm 包发布后在 HAR 里消费。** 增加发布耦合，且 ArkTS 消费 npm 包的类型推导不稳定，收益不抵成本。