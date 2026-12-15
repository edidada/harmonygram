# CI 与自托管构建

## 为什么鸿蒙构建不能跑在 GitHub 托管 runner 上

`hvigorw assembleHap` 依赖 DevEco Studio 提供的 HarmonyOS SDK（`ohos-sdk`、`hvigor`、`ohpm`、`hdc`）。该 SDK 需要接受华为的许可协议并登录账号下载，没有可公开分发的免登录镜像，因此无法在 `ubuntu-latest` 上安装。

本仓库的处理方式是**分层**，而不是假装能编译：

| 层 | 跑在哪 | 覆盖什么 |
| --- | --- | --- |
| L1 静态门禁 | GitHub 托管 runner | 模块清单/依赖环/资源引用、ArkTS 规则、Conventional Commits |
| L2 逻辑单测 | GitHub 托管 runner（Node 20 与 22） | 协议内核、传输策略、三个 ViewModel，覆盖率阈值强制 |
| L3 真机/模拟器构建 | 自托管 runner（label `harmonyos`） | `assembleHap`、HAP 产物、`ohosTest` 仪器测试 |

L3 在仓库变量 `HARMONY_SDK_READY` 为 `true` 之前会**显式跳过**并输出 GitHub notice。跳过不等于通过：需要产物的地方（`release.yml`）会退化为"只发布源码"，并在 release 说明里写清楚。

## 配置自托管 runner

1. 准备一台 Linux x64 机器（建议 8 核 / 16 GB，磁盘 ≥ 60 GB）。
2. 安装 DevEco Studio 命令行工具（Command Line Tools），解压后确保 `hvigorw`、`ohpm`、`hdc` 在 `PATH` 内。
3. 导出环境变量（runner 以服务方式启动时写进 systemd unit 的 `Environment=`）：

```bash
export DEVECO_SDK_HOME=/opt/deveco/sdk
export HOS_SDK_HOME=$DEVECO_SDK_HOME
export PATH=$DEVECO_SDK_HOME/toolchains:$PATH
```

4. 注册 runner，标签固定为 `self-hosted,linux,x64,harmonyos`：

```bash
./config.sh --url https://github.com/<owner>/<repo> --token <token> --labels self-hosted,linux,x64,harmonyos
sudo ./svc.sh install && sudo ./svc.sh start
```

5. 在仓库 Settings → Variables 中设置：

| 变量 | 值 | 作用 |
| --- | --- | --- |
| `HARMONY_SDK_READY` | `true` | 打开 `assembleHap` job |
| `HARMONY_DEVICE_READY` | `true` | 打开 `ohosTest` job（需连接真机或模拟器） |

签名证书通过 runner 上的 `~/.ohos/config` 预置，**不要**把 `p12`/`p7b` 提交进仓库（`.gitignore` 已屏蔽）。

## 本地等价校验

提交前跑一遍 CI 的 L1 + L2 等价集：

```bash
npm ci
npm run verify     # typecheck + lint（规则 + 清单）+ test
npm run coverage   # 覆盖率阈值
```

`ci.yml` 在 `main` 与 `feat/**` 的 push 上都跑，加上所有 PR。特性分支上的改动必须在引入它的分支上被验证过，而不是等合并到 `main` 才第一次见到红灯。

两个门禁脚本是零依赖的 Node ESM 文件，改完 `module.json5` / `build-profile.json5` 可以直接单独跑：

```bash
node scripts/check-module-config.mjs
node scripts/check-arkts-rules.mjs
```

## 失败排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `Manifests: FAILED  module X: missing src/main/module.json5` | 新模块没补清单 | 按 `commons/core` 的四件套补齐 |
| `dependency alias @harmonygram/ui resolves to @harmonygram/theme` | `oh-package.json5` 的 name 与依赖别名不一致 | 统一包名 |
| `cycle detected` | HAR 之间互相依赖 | 抽出共享部分到 `commons/core` |
| `core-purity` | `commons/core` 里 import 了 `@ohos.*` | 把平台能力下沉到 `commons/network`/`database`/`crypto`，用接口注入 |
| `HAP build skipped` notice | 未设置 `HARMONY_SDK_READY` | 见上文 runner 配置 |

## iOS 侧：为什么 Swift 单测跑在 Linux 容器里

`swift test` 传统上跑在 `macos-*` runner 上，但本账号没有 macOS 容量。实测（`runner-probe.yml`，可手动重跑）结果：

| 标签 | 结果 |
| --- | --- |
| `ubuntu-latest` | 正常调度 |
| `macos-14` | 立即失败：`The configuration 'macos-14-arm64-us-default' is not supported` |
| `macos-13` / `macos-15` | 一直排队，从未被调度 |

于是把 Swift 侧拆成两半：

| 层 | 跑在哪 | 覆盖什么 |
| --- | --- | --- |
| iOS L1 | `ubuntu-latest` + `container: swift:5.9-jammy` | `HarmonygramCore` / `HarmonygramAPI` 的真实编译与 52 个 XCTest（含跨语言向量一致性） |
| iOS L2 | 同上 | `swiftc -parse ios/App/*.swift`，只做语法检查 |
| iOS L3 | `macos-15`，仅在 `workflow_dispatch` 且勾选 `build_app` 时触发 | XcodeGen 生成工程 + 模拟器构建（需要 macOS SDK） |

L1 能成立的前提是**这两个 target 只依赖 Foundation**：`HttpTransport` 用 `dataTask` + continuation 而不是 `URLSession.data(for:)`，`RetryPolicy` 用循环倍增而不是 `pow()`，`os.Logger` 包在 `#if canImport(os)` 里。这些不是为了迁就 CI 而写的妥协，而是让协议层真的能在任何 Swift 环境里跑起来。

L3 默认不跑，且在 Actions 里显示为 skipped 而不是 success——和鸿蒙侧"缺 SDK 就诚实跳过"是同一条原则。等有 macOS 容量后，勾选 `build_app` 手动跑一次即可验证 App 层。

## 本地等价的 Swift 校验

有 Swift 工具链时（macOS，或 Linux 上的 `swift:5.9` 容器）：

```bash
swift build --package-path ios/Package
swift test  --package-path ios/Package
swiftc -parse ios/App/*.swift      # 语法门禁，不需要 macOS SDK
```