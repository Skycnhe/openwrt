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
# 第三方 .apk（如 Vantage 主题）：从项目最新 Release 下载放进 packages/，ImageBuilder 会自动建索引
if [ -s ../local.list ]; then
  mkdir -p packages
  while read -r line; do
    [ -n "$line" ] || continue
    repo=$(echo "$line" | python3 -c 'import json,sys;print(json.load(sys.stdin)["repo"])')
    files=$(echo "$line" | python3 -c 'import json,sys;print(" ".join(json.load(sys.stdin)["files"]))')
    echo ">> 下载 $repo 最新 Release：$files"
    api=$(curl -fsSL --retry 3 ${GH_TOKEN:+-H "Authorization: Bearer $GH_TOKEN"} "https://api.github.com/repos/$repo/releases/latest") || {
      echo "- \`$repo\` 的 Release 下载失败，已跳过 $files" >> ../warnings.md; continue; }
    tmp=$(mktemp -d)
    urls=$(echo "$api" | python3 -c 'import json,sys;[print(a["browser_download_url"]) for a in json.load(sys.stdin).get("assets",[])]')
    for u in $urls; do
      n=$(basename "$u")
      case "$n" in SHA256SUMS) curl -fsSL --retry 3 -o "$tmp/$n" "$u" ;; esac
      for f in $files; do
        case "$n" in "$f"-[0-9]*.apk) curl -fsSL --retry 3 -o "$tmp/$n" "$u" ;; esac
      done
    done
    if [ -f "$tmp/SHA256SUMS" ]; then
      (cd "$tmp" && sha256sum -c --ignore-missing SHA256SUMS) || { echo "::error::$repo 校验失败"; exit 1; }
    fi
    cp "$tmp"/*.apk packages/ 2>/dev/null || echo "- \`$repo\` 的 Release 里没有找到 .apk，已跳过" >> ../warnings.md
    rm -rf "$tmp"
  done < ../local.list
  ls -la packages
  # 下载失败的包从 PACKAGES 里去掉，免得打包报错
  for f in $(cat ../local.list | python3 -c 'import json,sys;[print(x) for l in sys.stdin if l.strip() for x in json.loads(l)["files"]]'); do
    ls packages/"$f"-[0-9]*.apk >/dev/null 2>&1 || PACKAGES=$(echo " $PACKAGES " | sed "s# $f # #g")
  done
fi
echo ">> 打包 $PROFILE"
echo "   软件包：$PACKAGES"
make image PROFILE="$PROFILE" PACKAGES="$PACKAGES" FILES="$FILES" -j"$(nproc)" 2>&1 | tee ../build.log
mkdir -p "$OUT"
find bin/targets -type f \( -name "*${PROFILE}*" -o -name "*.manifest" \) \
  ! -name "*.json" -exec cp {} "$OUT/" \;
ls -la "$OUT"
ls "$OUT" | grep -q -- "-sysupgrade\." || { echo "::error::没有生成 sysupgrade 固件，看上面的日志"; exit 1; }
