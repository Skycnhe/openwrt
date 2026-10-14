# OpenWrt-Build

用 GitHub Actions 在线编译 **JCG Q30 PRO** 和 **红米 AC2100** 的 OpenWrt / ImmortalWrt 固件，编译完自动发布到 Releases。

## 怎么用

1. 打开仓库的 **Actions → 编译 OpenWrt 固件 → Run workflow**
2. 选设备、源码版本、编译方式，勾选要的插件，点 **Run workflow**
3. 编译完在 **Releases** 下载固件，刷机方法写在每个版本的说明里

## 可选项

| 选项 | 说明 |
|---|---|
| 设备 | 全部 / JCG Q30 PRO / 红米 AC2100（两台并行编译） |
| 源码 / 版本 | ImmortalWrt 24.10、25.12，OpenWrt 24.10、25.12（自动用该分支最新正式版）；hanwckf MT798x 21.02（仅 Q30 PRO） |
| 编译方式 | **快速打包**：用官方 ImageBuilder 组装，约 10 分钟，插件只能用软件源里有的；**源码编译**：完整编译，约 2~3 小时，可以加第三方源 |
| 插件 | OpenClash、PassWall、HomeProxy、SmartDNS、DDNS-Go、frp、ZeroTier、ttyd、UPnP、SQM、mwan3 多线、定时重启、微信推送；自动加中文语言包 |
| 主题 | 下拉选择：Argon / Vantage / Argon + Vantage / 默认 Bootstrap。**Vantage**（主题 + 实时网络仪表板）只支持 25.12：快速打包自动从 [anothaDev/luci-theme-vantage](https://github.com/anothaDev/luci-theme-vantage) 最新 Release 下载 .apk（校验 SHA256），源码编译自动添加它的源；24.10 / hanwckf 自动跳过 |
| HomeProxy | ImmortalWrt 快速打包、源码编译都可以（OpenWrt 源码编译用的是 immortalwrt 仓库）；官方 OpenWrt 快速打包没有 |
| IPTV | udpxy、msd_lite、rtp2httpd、omcproxy 各自单独勾选；勾了 udpxy 首次启动自动开启在 4022 端口 |
| 选项上限 | GitHub 最多 25 个选项，网络唤醒、流量统计等没列出的插件填到「其他软件包」，如 `luci-app-wol luci-app-nlbwmon` |
| 网络加速 | 下拉选择：**内置 ACC**（BBR + 软件 / 硬件流量分载 + 全锥形 NAT，首次启动自动开启，全锥形需要 ImmortalWrt）/ **TurboACC 插件**（luci-app-turboacc，后台「网络 → Turbo ACC」有开关界面）/ 关闭。TurboACC 只能源码编译：ImmortalWrt / hanwckf 源码树已自带全锥形和分载，只加界面包；纯官方 OpenWrt 源码树会运行 chenmozhijin/turboacc 脚本打补丁（不带 SFE）。快速打包选 TurboACC 会自动改用内置 ACC |
| 其他软件包 | 空格分隔，例如 `luci-app-frpc kmod-tun`；`-包名` 表示移除 |
| 固件内软件源 | 中科大 USTC / 南京大学 NJU / 官方源（刷好后 opkg、apk 装软件走这里） |
| LAN IP | 后台地址，默认 192.168.1.1 |

找不到的包不会让编译失败：自动跳过，并写在 Release 说明「已跳过的软件包」里。
官方 OpenWrt 软件源没有 OpenClash / PassWall / HomeProxy / Argon / TurboACC 等插件，想要请选 ImmortalWrt，或用源码编译（OpenClash、PassWall 会自动添加第三方源）。

## 固件格式

| 设备 | 源码 | 固件 |
|---|---|---|
| 红米 AC2100 | 全部 | `*-squashfs-sysupgrade.bin`（首次刷机用 `kernel1.bin` + `rootfs0.bin`） |
| JCG Q30 PRO | hanwckf MT798x | `*-squashfs-factory.bin` / `*-squashfs-sysupgrade.bin`，需要 hanwckf U-Boot |
| JCG Q30 PRO | OpenWrt / ImmortalWrt | `*-sysupgrade.itb`（后台升级）+ `*-initramfs-recovery.itb`（U-Boot TFTP 恢复模式刷机，取官方同版本并校验）+ `preloader.bin` + `bl31-uboot.fip`；源码编译另有 .bin |

## 可选设置（Settings → Secrets and variables → Actions）

| 名称 | 类型 | 作用 |
|---|---|---|
| `ROOT_PASSWORD` | Secret | root 密码（固件里只存哈希）；不设则无密码 |
| `WIFI_SSID` / `WIFI_KEY` | Secret | 设置 WiFi 名称和密码并打开无线（5G 名称自动加 `_5G`） |
| `ROUTER_HOSTNAME` | Variable | 主机名 |
| `TG_TOKEN` / `TG_CHAT` | Secret | 编译完发 Telegram 通知 |

固件首次启动还会自动：时区设为 Asia/Shanghai、界面设为中文、NTP 换成阿里 / 腾讯。
想放自己的配置文件，按路径放进 `files/`（例如 `files/etc/config/network`）。

## 其他

- **定时编译**：每周六 04:00 检查 ImmortalWrt 24.10 是否出了新版，有新版才编译两台设备（插件在 `config/schedule.json`）
- **基础软件包**：`config/packages.txt`；插件对应的包：`config/plugins.json`；设备：`config/devices.json`
- Releases 只保留最近 10 个版本；编译失败时日志作为附件上传到当次运行
- 每个版本附带 `sha256sums.txt` 和软件包清单（`.manifest`），源码编译还附带 `.config`
