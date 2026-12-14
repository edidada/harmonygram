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