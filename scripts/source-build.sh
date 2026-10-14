#!/bin/bash
# 源码编译（在 Ubuntu 容器里以普通用户运行）
# 环境变量：PROJ GIT REF TARGET PROFILE DEFCONFIG（hanwckf 用）  工作目录 /work
#   /work/packages.list  一行一个包，-pkg 表示不装
#   /work/feeds.list     额外 feeds（可空）
#   /work/files/         打包进固件的文件
# 输出：/work/out/
set -euo pipefail
cd /work
T=${TARGET%/*} S=${TARGET#*/}

echo ">> 拉取源码 $GIT ($REF)"
git clone --depth 1 -b "$REF" "$GIT" src
cd src
# Q30 PRO 官方源码加 factory.bin/sysupgrade.bin 输出（对接 hanwckf U-Boot 网页刷机，内核为新版）
# 精确定位 jcg_q30-pro 定义块修改，不用 patch 文件（避免上下文误匹配到其他设备）
if [ "$PROFILE" = "jcg_q30-pro" ]; then
  echo ">> 给 jcg_q30-pro 加 factory.bin/sysupgrade.bin 输出"
  python3 - << 'PYEOF'
import re
p = "target/linux/mediatek/image/filogic.mk"
s = open(p).read()
# 只改 jcg_q30-pro 定义块内的 IMAGES 行
def repl(m):
    blk = m.group(0)
    assert "IMAGES := sysupgrade.itb" in blk, "jcg_q30-pro 定义块格式变了"
    blk = blk.replace(
        "  IMAGES := sysupgrade.itb",
        "  IMAGE_SIZE := 114816k\n"
        "  IMAGES := sysupgrade.itb factory.bin sysupgrade.bin\n"
        "  IMAGE/factory.bin := append-ubi | check-size $$(IMAGE_SIZE)\n"
        "  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata"
    )
    return blk
s2, n = re.subn(r"(?ms)^define Device/jcg_q30-pro\n.*?^endef", repl, s)
assert n == 1, f"jcg_q30-pro 定义块找到 {n} 个，预期 1 个"
open(p, "w").write(s2)
print(">> filogic.mk 已修改")
PYEOF
fi
[ -s ../feeds.list ] && cat ../feeds.list >> feeds.conf.default
./scripts/feeds update -a
./scripts/feeds install -a

# TurboACC（luci-app-turboacc）
#   immortalwrt / hanwckf 源码树：内核和 firewall4 已自带全锥形 NAT、流量分载，只需要加界面包
#   纯官方 OpenWrt 源码树：用 chenmozhijin/turboacc 脚本打补丁（不带 SFE，MT7621/MT7981 用硬件分载更快）
if [ -f ../turboacc.flag ]; then
  ./scripts/feeds list > ../feeds-all.txt 2>/dev/null || true
  if grep -q '^luci-app-turboacc[[:space:]]' ../feeds-all.txt || [ -d package/turboacc ]; then
    echo ">> 源码里已有 luci-app-turboacc"
  elif grep -rqs "KernelPackage/nft-fullcone" package/ 2>/dev/null; then
    echo ">> immortalwrt 源码树：只添加 luci-app-turboacc 界面"
    git clone --depth 1 https://github.com/chenmozhijin/turboacc ../turboacc-src
    mkdir -p package/turboacc
    cp -r ../turboacc-src/luci-app-turboacc package/turboacc/
  else
    echo ">> 官方 OpenWrt 源码树：运行 add_turboacc.sh --no-sfe"
    curl -fsSL --retry 3 https://raw.githubusercontent.com/chenmozhijin/turboacc/luci/add_turboacc.sh -o add_turboacc.sh
    bash add_turboacc.sh --no-sfe || echo "- TurboACC 补丁失败，已跳过（内核版本不支持）" >> ../warnings-src.md
  fi
fi

if [ -n "${DEFCONFIG:-}" ] && [ -f "$DEFCONFIG" ]; then
  # hanwckf：用自带的 defconfig，只保留目标设备
  grep -v "^CONFIG_TARGET_DEVICE_\(PACKAGES_\)\?${T}_${S}_DEVICE_" "$DEFCONFIG" > .config
  {
    echo "CONFIG_TARGET_DEVICE_${T}_${S}_DEVICE_${PROFILE}=y"
    echo "CONFIG_TARGET_DEVICE_PACKAGES_${T}_${S}_DEVICE_${PROFILE}=\"\""
  } >> .config
else
  {
    echo "CONFIG_TARGET_${T}=y"
    echo "CONFIG_TARGET_${T}_${S}=y"
    echo "CONFIG_TARGET_${T}_${S}_DEVICE_${PROFILE}=y"
  } > .config
fi
{
  echo "CONFIG_LUCI_LANG_zh_Hans=y"
  echo "CONFIG_LUCI_LANG_zh-cn=y"
  echo "CONFIG_CCACHE=n"
  while read -r p; do
    [ -z "$p" ] && continue
    case "$p" in -*) echo "# CONFIG_PACKAGE_${p#-} is not set" ;; *) echo "CONFIG_PACKAGE_${p}=y" ;; esac
  done < ../packages.list
} >> .config
make defconfig

# 检查哪些包没进配置（源里没有或依赖不满足）
touch ../warnings-src.md
while read -r p; do
  case "$p" in ""|-*) continue ;; esac
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || echo "- \`$p\` 在 ${PROJ} 源码里不存在或依赖不满足，已跳过" >> ../warnings-src.md
done < ../packages.list
cat ../warnings-src.md
cp .config ../out-config

cp -a ../files files
echo ">> 下载源码包"
make download -j8 || make download -j1 V=s
find dl -size -1024c -exec rm -f {} \; 2>/dev/null || true
echo ">> 编译（$(nproc) 线程，日志较长只在失败时输出）"
( while sleep 300; do echo "[$(date +%H:%M)] $(tail -n1 ../build.log 2>/dev/null | cut -c1-150)"; done ) &
TICK=$!
set +e
make -j"$(nproc)" > ../build.log 2>&1
rc=$?
set -e
kill "$TICK" 2>/dev/null || true
if [ "$rc" != 0 ]; then
  tail -n 80 ../build.log
  echo ">> 多线程编译失败，单线程重试并输出详细日志"
  make -j1 V=s 2>&1 | tee ../build.log
fi
mkdir -p ../out
find bin/targets/"$T"/"$S" -maxdepth 1 -type f \( -name "*${PROFILE}*" -o -name "*.manifest" \) ! -name "*.json" -exec cp {} ../out/ \;
cp ../out-config ../out/"${PROFILE}.config"
ls -la ../out
ls ../out | grep -q -- "-sysupgrade\." || { echo "::error::没有生成 sysupgrade 固件"; exit 1; }
