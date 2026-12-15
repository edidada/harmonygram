# CI 与 HAP 构建

`hvigorw assembleHap` 需要成套的 HarmonyOS 工具链（`hvigorw`、`ohpm`、node、`sdk/`）。流水线不依赖自托管机器：HAP 在 `ubuntu-latest` 上真编，Windows 也在矩阵里，但承担的是另外两层。

| 层 | 跑在哪 | 覆盖什么 |
| --- | --- | --- |
| L1 静态门禁 | `ubuntu-latest` + `windows-latest` | 模块清单/依赖边、资源引用、ArkTS 规则、Conventional Commits |
| L2 逻辑单测 | `ubuntu-latest`（Node 20/22）+ `windows-latest`（Node 22） | 协议内核、传输策略、ViewModel、覆盖率阈值 |
| L3 HAP 编译 | `ubuntu-latest` + 可选的自托管 Windows | `ohpm install --all` → `hvigorw assembleHap` → HAP artifact |

## Windows runner：能跑什么，缺什么

`windows-latest` 是真的 Windows Server 实例，L1/L2 全在它上面跑（矩阵里已有）。编 HAP 缺的不是 runner，是**Windows 那一半 SDK**：

1. SDK 里的编译器是按平台分的原生二进制（`es2abc.exe`、`restool.exe`、`ark_disasm.exe` 对 `es2abc`、`restool`、`ark_disasm`），Linux 版包里没有 `.exe`。
2. 华为云公开镜像 `repo.huaweicloud.com/harmonyos/ohpm/` 只发 `commandline-tools-linux-x64-*.zip`（5.0.2 / 5.0.3 / 5.0.5 / 5.1.0 全是 Linux）；Windows 版 Command Line Tools 只在登录墙后的官方下载页。

所以你只要补上"那半个 SDK"，托管 `windows-latest` 就能直接编，不需要自托管机器。`hap-windows-hosted` 这个 job 就是为此准备的，它只在你给出工具链包之后才启用。

### 你需要提供什么

一样东西：**Windows 版工具链的压缩包，以及一个 CI 能匿名（或凭 token）下载的地址。**

包里只要包含这四样，job 会自己 `find` 出来，不关心目录层级：

| 需要的 | 说明 |
| --- | --- |
| `sdk-pkg.json` | 在 `sdk\default\` 下；它所在目录往上两级就是 `DEVECO_SDK_HOME` |
| `hvigorw.bat` | 在 `tools\hvigor\bin\` 下 |
| `ohpm.bat` | 在 `tools\ohpm\bin\` 下（`@ohos/ohpm` 不在任何公共 registry，必须随包给） |
| `node.exe` | 在 `tools\node\` 下 |

两种来源，任选：

- **官方 Command Line Tools（推荐，最小）**：登录下载页取 Windows 版 CLT，解压后 `command-line-tools\` 里就是 `bin\` + `sdk\` + `tool\node\`，直接打包即可。
- **自己机器上的 DevEco Studio**：用仓库里的脚本裁剪打包，会跳过 IDE、previewer 和 2.6 GB 的 native 工具链：

  ```powershell
  .\scripts\pack-win-toolchain.ps1
  # 默认读 D:\Program Files\Huawei\DevEco Studio，输出到桌面，打印 sha256
  ```

  实测各部分体积：`openharmony\{ets 304, js 197, toolchains 177}` + `hms\{ets 115, toolchains 28}` + `hvigor 230` + `ohpm 86` + `node 99`，合计约 **1.2 GB**（原始），zip 后更小；完整的 `sdk\default` 是 6.9 GB，其中 2.8 GB 是 native、0.7 GB 是 previewer，ArkTS 应用用不到。

放哪里都行，只要 URL 能直下。私有 release asset 是许可上最干净的做法（SDK 不允许公开再分发），此时再给一个有 `repo` 权限的 token：

| 仓库设置 | 值 | 作用 |
| --- | --- | --- |
| Variable `HARMONY_WIN_TOOLCHAIN_URL` | `https://api.github.com/repos/<owner>/<private-repo>/releases/assets/<id>` | 工具链包地址；设了它 job 才启用 |
| Variable `HARMONY_WIN_TOOLCHAIN_KEY` | 任意版本串，如 `26.0.1` | `actions/cache` 的 key；换包必须换它，否则命中旧缓存 |
| Variable `HARMONY_WIN_TOOLCHAIN_SHA256` | 64 位十六进制，可留空 | 校验下载包 |
| Secret `HARMONY_WIN_TOOLCHAIN_TOKEN` | PAT（仅私有资产需要） | 下载时带 `Authorization: Bearer` |

产物是 `harmonygram-hap-windows-hosted` artifact。第一次跑要先下载 1 GB 级工具链，之后走缓存；Windows runner 按 2 倍分钟计费。

## 工具链从哪来（Linux 托管 runner）

- `https://developer.huawei.com/consumer/cn/download/` 是登录墙后面的 SPA：真实安装包链接带短期签名票据，`curl` 拿不到，CI 里不可用。
- 官方 Command Line Tools 走华为云公开镜像即可，无需账号、无需协议确认：
  `https://repo.huaweicloud.com/harmonyos/ohpm/<ver>/commandline-tools-linux-x64-<ver>.zip`

`harmony-build.yml` 固定 `CLT_VERSION: 5.0.5.310`，配合同目录的 `.sha256` 做完整性校验，解压后自动定位 `bin/hvigorw`、`bin/ohpm`、`tool/node/bin/node`、`sdk/` 并写进 `DEVECO_SDK_HOME` 与 `PATH`。该版本自带 HarmonyOS 5.0.1 SDK（apiVersion 13），约 3 GB，走 `actions/cache` 之后冷启动约 30 秒。

镜像里没有 26.0.1 的 CLT，所以本地 DevEco Studio 26 与 CI 的 SDK 版本不同。只要不写死 `compileSdkVersion`，两边都能编：hvigor 用各自内置的 SDK，`compatibleSdkVersion` 只决定产物的 `minAPIVersion`。

## 自托管 Windows runner（可选）

`harmony-build.yml` 里有一个 `hap-windows` job，默认休眠（`if: vars.HARMONY_WIN_READY == 'true'`）。要用它：

1. 在装了 DevEco Studio 的 Windows 机器上注册 runner，标签 `self-hosted,windows,x64,harmonyos`：

   ```powershell
   .\config.cmd --url https://github.com/<owner>/harmonygram --token <token> --labels self-hosted,windows,x64,harmonyos
   .\svc.cmd install; .\svc.cmd start
   ```

2. 给机器设一个环境变量，指向 DevEco Studio 安装目录（本机是 `D:\Program Files\Huawei\DevEco Studio`）：

   ```powershell
   [Environment]::SetEnvironmentVariable('DEVECO_HOME', 'D:\Program Files\Huawei\DevEco Studio', 'Machine')
   ```

   job 会自己拼出 `DEVECO_SDK_HOME=<DEVECO_HOME>\sdk`，并把 `tools\hvigor\bin`、`tools\ohpm\bin`、`tools\node` 加进 `PATH`。

3. 仓库 Settings → Variables 里把 `HARMONY_WIN_READY` 设为 `true`，然后手动 `workflow_dispatch` 或让路径白名单触发。

不确定的机器别打开这个开关：`self-hosted` job 在 runner 不上线时会一直排队，而不是失败。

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