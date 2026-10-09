#!/bin/bash
# 用官方 ImageBuilder 打包固件（不编译，约 5~10 分钟）
# 用法：imagebuilder.sh <proj> <version> <target> <profile> <files目录> <输出目录>
# 环境变量 PACKAGES：make image 用的软件包列表
set -euo pipefail
PROJ=$1 VER=$2 TARGET=$3 PROFILE=$4 FILES=$5 OUT=$6
BASE="https://downloads.${PROJ}.org/releases/${VER}/targets/${TARGET}"
NAME=$(curl -fsSL "$BASE/sha256sums" | grep -o "[^ *]*imagebuilder[^ ]*\.tar\.\(zst\|xz\)" | head -1)
[ -n "$NAME" ] || { echo "::error::$BASE 没有 ImageBuilder"; exit 1; }
echo ">> 下载 $NAME"
curl -fL --retry 3 -o "$NAME" "$BASE/$NAME"
SUM=$(curl -fsSL "$BASE/sha256sums" | grep " \*\?$NAME\$" | cut -d' ' -f1)
echo "$SUM  $NAME" | sha256sum -c -
mkdir ib
case "$NAME" in
  *.zst) tar --zstd -xf "$NAME" -C ib --strip-components=1 ;;
  *) tar -xJf "$NAME" -C ib --strip-components=1 ;;
esac
rm -f "$NAME"
cd ib
echo ">> 打包 $PROFILE"
echo "   软件包：$PACKAGES"
make image PROFILE="$PROFILE" PACKAGES="$PACKAGES" FILES="$FILES" -j"$(nproc)" 2>&1 | tee ../build.log
mkdir -p "$OUT"
find bin/targets -type f \( -name "*${PROFILE}*" -o -name "*.manifest" \) \
  ! -name "*.json" -exec cp {} "$OUT/" \;
ls -la "$OUT"
ls "$OUT" | grep -q -- "-sysupgrade\." || { echo "::error::没有生成 sysupgrade 固件，看上面的日志"; exit 1; }
