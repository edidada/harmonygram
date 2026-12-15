#!/usr/bin/env bash
# 在 windows-latest 的 WSL 里编译 HAP。
#
# 用法（由 harmony-build-windows.yml 调用）：
#   bash build-hap-in-wsl.sh <CLT_URL> <CLT_SHA256> <CLT_ROOT> <BUILD_MODE> <SRC_DIR>
#
# 之所以能在 Windows runner 上编译：windows-latest 是 Windows Server 2025 +
# WSL 3（内核 6.18），装一个 Ubuntu 发行版后就能直接跑 Linux 的 ELF 二进制，
# 于是官方 Linux 版 Command Line Tools 原样可用，不需要 Windows 那一半 SDK。
set -euo pipefail

CLT_URL="${1:?usage: build-hap-in-wsl.sh <url> <sha256> <clt_root> <build_mode> <src>}"
CLT_SHA="${2:?}"
CLT_ROOT="${3:?}"
BUILD_MODE="${4:-debug}"
SRC="${5:?}"

as_root() {
  if [ "$(id -u)" = "0" ]; then "$@"; else sudo -n "$@"; fi
}

echo "== 环境 =="
uname -a
echo "uid=$(id -u)"

echo "== 依赖 =="
if ! command -v unzip >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  as_root env DEBIAN_FRONTEND=noninteractive apt-get update -qq
  as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq unzip curl
fi
command -v unzip curl

echo "== 工具链 =="
mkdir -p "$CLT_ROOT"
HVIGORW=$(find "$CLT_ROOT" -maxdepth 6 -type f -name hvigorw 2>/dev/null | head -n1 || true)
if [ -z "$HVIGORW" ]; then
  echo "downloading $CLT_URL"
  curl -fsSL --retry 3 --retry-delay 5 -o /tmp/clt.zip "$CLT_URL"
  ls -lh /tmp/clt.zip
  echo "$CLT_SHA  /tmp/clt.zip" | sha256sum -c --status \
    || { echo "::error::checksum mismatch for $CLT_URL"; exit 1; }
  echo "checksum ok"
  unzip -q /tmp/clt.zip -d "$CLT_ROOT"
  rm -f /tmp/clt.zip
  HVIGORW=$(find "$CLT_ROOT" -maxdepth 6 -type f -name hvigorw | head -n1)
fi

SDK_PKG=$(find "$CLT_ROOT" -maxdepth 6 -type f -name sdk-pkg.json | head -n1)
OHPM=$(find "$CLT_ROOT" -maxdepth 7 -type f -name ohpm | head -n1 || true)
NODE=$(find "$CLT_ROOT" -maxdepth 7 -type f -name node -perm -u+x | head -n1 || true)

[ -n "$HVIGORW" ] || { echo "::error::hvigorw not found"; exit 1; }
[ -n "$SDK_PKG" ] || { echo "::error::no sdk-pkg.json: the tools shipped without an SDK"; exit 1; }
SDK_HOME=$(dirname "$(dirname "$SDK_PKG")")

chmod +x "$HVIGORW"
export DEVECO_SDK_HOME="$SDK_HOME"
export PATH="$(dirname "$HVIGORW"):$PATH"
[ -n "$OHPM" ] && export PATH="$(dirname "$OHPM"):$PATH"
[ -n "$NODE" ] && export PATH="$(dirname "$NODE"):$PATH"

echo "hvigorw: $HVIGORW"
echo "ohpm:    ${OHPM:-<missing>}"
echo "node:    ${NODE:-<missing>}"
echo "sdk:     $SDK_HOME"
cat "$SDK_PKG"
node --version || true
hvigorw --version

echo "== 依赖安装 =="
cd "$SRC"
ohpm config set registry https://ohpm.openharmony.cn/ohpm/ || true
ohpm install --all || ohpm install

echo "== 编译 =="
hvigorw assembleHap --mode module -p product=default \
  -p buildMode="$BUILD_MODE" --no-daemon

echo "== 产物 =="
find "$SRC/app/build" -name '*.hap' -type f -exec ls -lh {} +