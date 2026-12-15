# CI 与 HAP 构建

流水线全部跑在 GitHub 默认提供的托管 runner 上（`ubuntu-latest`、`windows-latest`、`macos-latest`）。`hvigorw assembleHap` 需要成套的 HarmonyOS 工具链（`hvigorw`、`ohpm`、node、`sdk/`），公开镜像只提供 Linux 版 Command Line Tools，所以 HAP 固定在 `ubuntu-latest` 上编译；另外两个 OS 承担静态门禁、Node 单测以及 macOS 上的 Swift/Xcode 构建与测试。

| 层 | 跑在哪 | 覆盖什么 |
| --- | --- | --- |
| L1 静态门禁 | `ubuntu-latest` + `windows-latest` + `macos-latest` | 模块清单/依赖边、资源引用、ArkTS 规则、Conventional Commits |
| L2 Node 逻辑单测 | `ubuntu-latest`（Node 20/22）+ `windows-latest`（Node 22）+ `macos-latest`（Node 20/22） | 协议内核、传输策略、ViewModel、覆盖率阈值 |
| L3 HAP 编译 | `ubuntu-latest` | `ohpm install --all` → `hvigorw assembleHap` → HAP artifact |
| iOS 构建与测试 | `ubuntu-latest`（Swift 容器）+ `macos-latest` | Swift 包单测、跨端协议向量、XcodeGen → `xcodebuild` 模拟器构建 |

## 工具链从哪来（托管 Linux runner）

- `https://developer.huawei.com/consumer/cn/download/` 是登录墙后面的 SPA：真实安装包链接带短期签名票据，`curl` 拿不到，CI 里不可用。
- 官方 Command Line Tools 走华为云公开镜像即可，无需账号、无需协议确认：
  `https://repo.huaweicloud.com/harmonyos/ohpm/<ver>/commandline-tools-linux-x64-<ver>.zip`

`harmony-build.yml` 固定 `CLT_VERSION: 5.0.5.310`，配合同目录的 `.sha256` 做完整性校验，解压后自动定位 `bin/hvigorw`、`bin/ohpm`、`tool/node/bin/node`、`sdk/` 并写进 `DEVECO_SDK_HOME` 与 `PATH`。该版本自带 HarmonyOS 5.0.1 SDK（apiVersion 13），约 3 GB，走 `actions/cache` 之后冷启动约 30 秒。

镜像里没有 26.0.1 的 CLT，所以本地 DevEco Studio 26 与 CI 的 SDK 版本不同。只要不写死 `compileSdkVersion`，两边都能编：hvigor 用各自内置的 SDK，`compatibleSdkVersion` 只决定产物的 `minAPIVersion`。

## 编译对工程结构的硬要求

这几条是 ArkTS 编译器特有的，Node 侧单测永远发现不了，只有真的编译一次才会暴露：

1. `AppScope/app.json5` 必须存在（bundleName、版本、icon、label）。缺了它 hvigor 5 会抛 `Cannot read properties of undefined (reading 'app')`，错误信息和真实原因完全对不上。
2. `.ts` 文件不能 import 以 `.ets` 为入口的包。所以 `@harmonygram/core` 的 `main` 指向 `index.ts`——同一份 barrel 供 ArkTS 与 Node 两边用，不会漂移。
3. 自定义组件的属性名不能和 `CustomComponent` 的内置 attribute 撞名：`size`、`onAttach` 这类都已被占用，改成 `diameter`、`onAttachTap`。
4. `@Entry` 组件的 `build()` 只能有一个根节点，且必须是容器组件；直接以 HAR 里的自定义组件作根不合法。
5. `ForEach` 只收可变数组，`ReadonlyArray` 要 `.slice()` 一次。

## 本机等价校验

```bash
npm ci
npm run verify     # typecheck + lint（规则 + 清单）+ test + 协议向量自检
npm run coverage   # 覆盖率阈值
```

本机（Windows + DevEco Studio）要出 HAP：

```powershell
$env:DEVECO_SDK_HOME = "D:\Program Files\Huawei\DevEco Studio\sdk"
& "D:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin\ohpm.bat" install --all
& "D:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

产物在 `app/build/default/outputs/default/app-default-unsigned.hap`。

## 签名

CI 产出的是 **unsigned HAP**，可以装机调试，不能走 AGC 上架。要签名得准备 AGC 的 `.p12` / `.cer` / `.p7b`、keystore 密码与 alias，通过仓库 Secrets 注入并在 `build-profile.json5` 的 `signingConfigs` 里引用——这些材料**不要**提交进仓库（`.gitignore` 已屏蔽 `*.p12` / `*.p7b` / `*.cer` / `*.jks`）。

## 失败排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `Manifests: FAILED  module X: missing src/main/module.json5` | 新模块没补清单 | 按 `commons/core` 的四件套补齐 |
| `dependency alias @harmonygram/ui resolves to @harmonygram/theme` | `oh-package.json5` 的 name 与依赖别名不一致 | 统一包名 |
| `cycle detected` | HAR 之间互相依赖 | 抽出共享部分到 `commons/core` |
| `core-purity` | `commons/core` 里 import 了 `@ohos.*` | 把平台能力下沉到 `commons/network`/`database`/`crypto`，用接口注入 |
| `Cannot read properties of undefined (reading 'app')` | 缺 `AppScope/app.json5` | 补 app 级清单与 `$media:app_icon` / `$string:app_name` |
| `Importing ArkTS files in JS and TS files is forbidden` | `.ts` 引用了 `.ets` 入口 | 把包入口改成 `.ts`，或把消费方改成 `.ets` |
| `Structural typing is not supported` | 跨 `.ts`/`.ets` 边界把自定义错误类当 `Error` 传 | 形参直接用该错误类型，别退化成 `Error` |
| `Property 'X' is not assignable to the same property in base type 'CustomComponent'` | 组件属性名撞了内置 attribute | 换名（`size` → `diameter`，`onAttach` → `onAttachTap`） |
| `HUKS_TAG_KEY_PURPOSE` 不存在 / `HuksReturnResult` 报错 | 用错了标签名与可选 `outData` | 标签是 `HUKS_TAG_PURPOSE`；`outData` 判空后再 `new Uint8Array` |
| `HKDFSpec` 缺 `key`、`generateSecretSync` 参数个数不对 | API 12 起密钥材料在 spec 里、只传 spec | `{ algName: 'HKDF', key, salt, info, keySize }` + `generateSecretSync(spec)` |
