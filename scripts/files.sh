#!/bin/sh
# 生成固件里的首次启动脚本 files/etc/uci-defaults/99-custom
# 环境变量：LAN_IP MIRROR ROOT_PASSWORD WIFI_SSID WIFI_KEY HOSTNAME_SET
# 用法：files.sh <输出目录>
set -e
OUT="$1"
mkdir -p "$OUT/etc/uci-defaults"
# 根目录 files/ 里你自己放的文件也一起打包
[ -d "$(dirname "$0")/../files" ] && cp -a "$(dirname "$0")/../files/." "$OUT/" && rm -f "$OUT/README.txt"

HASH=""
[ -n "$ROOT_PASSWORD" ] && HASH=$(openssl passwd -5 "$ROOT_PASSWORD")
# 单引号转义，写进脚本时当作字面量
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

{
  echo '#!/bin/sh'
  echo '# 首次启动自动执行一次（由 OpenWrt-Build 生成）'
  echo "LAN_IP=$(q "${LAN_IP:-192.168.1.1}")"
  echo "MIRROR=$(q "$MIRROR")"
  echo "PW_HASH=$(q "$HASH")"
  echo "WIFI_SSID=$(q "$WIFI_SSID")"
  echo "WIFI_KEY=$(q "$WIFI_KEY")"
  echo "HOST=$(q "${HOSTNAME_SET}")"
  echo "ACC=$(q "${ACC}")"
  echo "IPTV=$(q "${IPTV}")"
  echo "TURBOACC=$(q "${TURBOACC}")"
  cat <<'EOF'

# LAN 地址：统一写成 CIDR（25.12 默认是 list ipaddr '192.168.1.1/24'，
# 只写 IP 不带掩码会变成 /32，导致 DHCP 不发地址、静态 IP 也连不上）
case "$LAN_IP" in */*) LAN_CIDR="$LAN_IP" ;; *) LAN_CIDR="$LAN_IP/24" ;; esac
uci -q delete network.lan.ipaddr
uci -q delete network.lan.netmask
uci -q set network.lan.ipaddr="$LAN_CIDR"
uci -q commit network

# 时区、中文界面、主机名
uci -q set system.@system[0].zonename='Asia/Shanghai'
uci -q set system.@system[0].timezone='CST-8'
[ -n "$HOST" ] && uci -q set system.@system[0].hostname="$HOST"
uci -q commit system
uci -q set luci.main.lang='zh_cn'
uci -q commit luci

# NTP 换成国内服务器
uci -q delete system.ntp.server
for s in ntp.aliyun.com ntp.tencent.com cn.pool.ntp.org time.apple.com; do uci -q add_list system.ntp.server="$s"; done
uci -q commit system

# 软件源换成国内镜像（opkg 和 apk 两种都处理）
if [ -n "$MIRROR" ]; then
  for f in /etc/opkg/distfeeds.conf /etc/apk/repositories.d/distfeeds.list /etc/apk/repositories; do
    [ -f "$f" ] || continue
    sed -i -e "s#https\?://downloads.openwrt.org#$MIRROR/openwrt#g" \
           -e "s#https\?://downloads.immortalwrt.org#$MIRROR/immortalwrt#g" \
           -e "s#https\?://mirrors.vsean.net/openwrt#$MIRROR/immortalwrt#g" "$f"
  done
fi

# root 密码（只写入哈希，固件里没有明文）
if [ -n "$PW_HASH" ] && grep -q '^root:' /etc/shadow; then
  sed -i "s#^root:[^:]*:#root:$PW_HASH:#" /etc/shadow
fi

# WiFi：填了名称才改，同时打开无线
if [ -n "$WIFI_SSID" ] && [ -f /etc/config/wireless ]; then
  for r in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
    uci -q set wireless."$r".disabled='0'
    uci -q set wireless."$r".country='CN'
  done
  for s in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
    band=$(uci -q get wireless."$(uci -q get wireless."$s".device)".band)
    name="$WIFI_SSID"
    [ "$band" = "5g" ] && name="${WIFI_SSID}_5G"
    uci -q set wireless."$s".ssid="$name"
    if [ -n "$WIFI_KEY" ]; then
      uci -q set wireless."$s".encryption='psk2'
      uci -q set wireless."$s".key="$WIFI_KEY"
    fi
  done
  uci -q commit wireless
fi

# ACC 网络加速：BBR + 软件/硬件流量分载 + 全锥形 NAT（ImmortalWrt 支持 fullcone）
if [ "$ACC" = 1 ]; then
  printf 'net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n' > /etc/sysctl.d/12-bbr.conf
  uci -q set firewall.@defaults[0].flow_offloading='1'
  uci -q set firewall.@defaults[0].flow_offloading_hw='1'
  uci -q set firewall.@defaults[0].fullcone='1'
  uci -q set firewall.@defaults[0].fullcone6='1'
  uci -q commit firewall
fi

# TurboACC：界面里的开关和上面保持一致（turboacc 启动时会按自己的配置改写防火墙）
if [ "$TURBOACC" = 1 ] && [ -f /etc/config/turboacc ]; then
  uci -q set turboacc.config.sw_flow='1'
  uci -q set turboacc.config.hw_flow='1'
  uci -q set turboacc.config.sfe_flow='0'
  uci -q set turboacc.config.bbr_cca='1'
  uci -q set turboacc.config.fullcone_nat='1'
  uci -q set turboacc.config.fullcone6='1'
  uci -q commit turboacc
fi

# IPTV：udpxy 默认监听 4022，组播转 HTTP（需要在界面里把上游接口改成你的 IPTV 口）
if [ "$IPTV" = 1 ] && [ -f /etc/config/udpxy ]; then
  uci -q set udpxy.@udpxy[0].disabled='0'
  uci -q set udpxy.@udpxy[0].port='4022'
  uci -q set udpxy.@udpxy[0].bind='br-lan'
  uci -q set udpxy.@udpxy[0].source='wan'
  uci -q commit udpxy
fi

exit 0
EOF
} > "$OUT/etc/uci-defaults/99-custom"
chmod 0755 "$OUT/etc/uci-defaults/99-custom"
echo "已生成 $OUT/etc/uci-defaults/99-custom"
