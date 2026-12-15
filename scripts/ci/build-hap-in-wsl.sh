#!/usr/bin/env bash
# 在 windows-latest 的 WSL 里分阶段准备工具链并编译 HAP。
#
#   bash build-hap-in-wsl.sh toolchain <clt_zip> <clt_root> <src>
#   bash build-hap-in-wsl.sh deps      <clt_zip> <clt_root> <src>
#   bash build-hap-in-wsl.sh build     <clt_zip> <clt_root> <src> <build_mode>
#
# 之所以能在 Windows runner 上编译：windows-latest 是 Windows Server 2025 +
# WSL 3（内核 6.18），装一个 Ubuntu 发行版后就能跑 Linux 的 ELF 二进制，于是
# 官方 Linux 版 Command Line Tools 原样可用，不需要 Windows 那一半 SDK。
#
# 关键性能点：<clt_root> 必须落在 WSL 自己的 ext4 上（如 /opt/harmony-clt），
# 不能在 /mnt/d/...（drvfs/9p，写入慢一个数量级，解压 1 GB 会卡半小时）。
set -euo pipefail

STAGE="${1:?usage: build-hap-in-wsl.sh <toolchain|deps|build> <clt_zip> <clt_root> <src> [build_mode]}"
CLT_ZIP="${2:?}"
CLT_ROOT="${3:?}"
SRC="${4:?}"
BUILD_MODE="${5:-debug}"

locate() {
  HVIGORW=$(find "$CLT_ROOT" -maxdepth 6 -type f -name hvigorw 2>/dev/null | head -n1 || true)
  SDK_PKG=$(find "$CLT_ROOT" -maxdepth 6 -type f -name sdk-pkg.json 2>/dev/null | head -n1 || true)
  OHPM=$(find "$CLT_ROOT" -maxdepth 7 -type f -name ohpm 2>/dev/null | head -n1 || true)
  NODE=$(find "$CLT_ROOT" -maxdepth 7 -type f -name node -perm -u+x 2>/dev/null | head -n1 || true)
  [ -n "$HVIGORW" ] || { echo "::error::hvigorw not found under $CLT_ROOT"; exit 1; }
  [ -n "$SDK_PKG" ] || { echo "::error::no sdk-pkg.json: the tools shipped without an SDK"; exit 1; }
  chmod +x "$HVIGORW"
  export DEVECO_SDK_HOME
  DEVECO_SDK_HOME=$(dirname "$(dirname "$SDK_PKG")")
  export PATH="$(dirname "$HVIGORW"):$PATH"
  [ -n "$OHPM" ] && export PATH="$(dirname "$OHPM"):$PATH"
  [ -n "$NODE" ] && export PATH="$(dirname "$NODE"):$PATH"
}

case "$STAGE" in
  toolchain)
    if ! find "$CLT_ROOT" -maxdepth 6 -type f -name hvigorw 2>/dev/null | head -n1 | grep -q .; then
      echo "unpacking $CLT_ZIP into $CLT_ROOT"
      mkdir -p "$CLT_ROOT"
      unzip -q "$CLT_ZIP" -d "$CLT_ROOT"
    fi
    locate
    echo "hvigorw: $HVIGORW"
    echo "ohpm:    ${OHPM:-<missing>}"
    echo "node:    ${NODE:-<missing>}"
    echo "sdk:     $DEVECO_SDK_HOME"
    cat "$SDK_PKG"
    node --version || true
    hvigorw --version
    ;;

  deps)
    locate
    cd "$SRC"
    ohpm config set registry https://ohpm.openharmony.cn/ohpm/ || true
    ohpm install --all || ohpm install
    ;;

  build)
    locate
    cd "$SRC"
    hvigorw assembleHap --mode module -p product=default \
      -p buildMode="$BUILD_MODE" --no-daemon
    find "$SRC/app/build" -name '*.hap' -type f -exec ls -lh {} +
    ;;

  *)
    echo "::error::unknown stage $STAGE"
    exit 2
    ;;
esac