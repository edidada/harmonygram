#!/usr/bin/env bash
# 从本机 macOS 上的 DevEco Studio 裁出一个可以在 GitHub 托管 macos-latest 上
# 编译 HAP 的最小工具链包。
#
#   ./scripts/pack-mac-toolchain.sh [-d /Applications/DevEco-Studio.app/Contents] [-o ~/Desktop/harmony-toolchain-mac.zip]
#
# 保留：sdk-pkg.json、openharmony/{ets,js,toolchains}、hms/{ets,toolchains}、
# tools/{hvigor,ohpm,node}
# 跳过：native（约 2.8 GB，编译 HAP 用不到）、previewer（约 500 MB，预览器）
# 实测 6.9 GB → 约 1.2 GB。
set -euo pipefail

DEVECO_HOME="${DEVECO_HOME:-/Applications/DevEco-Studio.app/Contents}"
OUT="${HOME}/Desktop/harmony-toolchain-mac.zip"

while getopts "d:o:h" opt; do
  case "$opt" in
    d) DEVECO_HOME="$OPTARG" ;;
    o) OUT="$OPTARG" ;;
    h) sed -n '2,12p' "$0"; exit 0 ;;
    *) exit 2 ;;
  esac
done

[ -d "$DEVECO_HOME" ] || { echo "error: $DEVECO_HOME not found" >&2; exit 1; }

SDK_PKG=$(find "$DEVECO_HOME" -maxdepth 5 -name sdk-pkg.json -type f | head -n1)
[ -n "$SDK_PKG" ] || { echo "error: no sdk-pkg.json under $DEVECO_HOME" >&2; exit 1; }
SDK_ROOT=$(cd "$(dirname "$SDK_PKG")/../.." && pwd)
echo "sdk root : $SDK_ROOT"
echo "sdk-pkg  : $SDK_PKG"

TOOLS_ROOT=""
for probe in hvigor/bin/hvigorw ohpm/bin/ohpm; do
  hit=$(find "$DEVECO_HOME" -maxdepth 6 -path "*/tools/$probe" -type f | head -n1)
  if [ -n "$hit" ]; then TOOLS_ROOT=$(cd "$(dirname "$hit")/../.." && pwd); break; fi
done
[ -n "$TOOLS_ROOT" ] || { echo "error: tools/{hvigor,ohpm} not found under $DEVECO_HOME" >&2; exit 1; }
echo "tools    : $TOOLS_ROOT"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/sdk" "$STAGE/tools"
cp "$SDK_PKG" "$STAGE/sdk/default/sdk-pkg.json" 2>/dev/null || {
  mkdir -p "$STAGE/sdk/default"; cp "$SDK_PKG" "$STAGE/sdk/default/"; }

keep() { # keep <src> <dst>
  if [ -e "$1" ]; then
    mkdir -p "$(dirname "$2")"
    rsync -a "$1" "$(dirname "$2")/"
    echo "  kept $(du -sh "$1" | cut -f1)  ${1#"$DEVECO_HOME"/}"
  else
    echo "  skip (absent) ${1#"$DEVECO_HOME"/}"
  fi
}

for flavor in openharmony hms; do
  SRC="$SDK_ROOT/$flavor"
  [ -d "$SRC" ] || continue
  for sub in ets js toolchains; do
    keep "$SRC/$sub" "$STAGE/sdk/default/$flavor/$sub"
  done
done

for t in hvigor ohpm node; do
  keep "$TOOLS_ROOT/$t" "$STAGE/tools/$t"
done

RAW=$(du -sh "$STAGE" | cut -f1)
rm -f "$OUT"
(cd "$STAGE" && zip -qr "$OUT" .)
ZIPPED=$(du -sh "$OUT" | cut -f1)
SUM=$(shasum -a 256 "$OUT" | cut -d' ' -f1)

cat <<EOF

staged : $RAW
zip    : $OUT ($ZIPPED)
sha256 : $SUM

在仓库设置里填：
  HARMONY_MAC_TOOLCHAIN_KEY     = 26.0.1           （换包必须换，否则命中旧缓存）
  HARMONY_MAC_TOOLCHAIN_SHA256  = $SUM
  HARMONY_MAC_TOOLCHAIN_URL     = <私有 release 资产地址>
  secret HARMONY_MAC_TOOLCHAIN_TOKEN = <PAT，仅私有资产需要>
EOF