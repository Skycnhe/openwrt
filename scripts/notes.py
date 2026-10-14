#!/usr/bin/env python3
"""生成 Release 说明。用法：notes.py <固件目录>，参数从环境变量读取"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEVICES = json.load(open(os.path.join(ROOT, "config/devices.json"), encoding="utf-8"))
PLUGINS = json.load(open(os.path.join(ROOT, "config/plugins.json"), encoding="utf-8"))
E = os.environ.get

FLASH = {
    ("q30pro", "official"): [
        "已经是 OpenWrt / ImmortalWrt 官方 UBI 布局：后台「备份/升级」直接上传 `*-squashfs-sysupgrade.itb`",
        "源码编译会额外生成 `*-squashfs-factory.bin`（U-Boot 网页刷机用，新内核）和 `*-squashfs-sysupgrade.bin`（后台直接升级用）：有 hanwckf U-Boot 的话，按住 Reset 通电进 U-Boot 网页（192.168.1.1）上传 factory.bin 即可，无需拆机",
        "U-Boot 模式刷机（变砖/进不了系统也能救）：电脑网线接 LAN 口，IP 设 192.168.1.254/24，用 tftpd64 共享 `*-jcg_q30-pro-initramfs-recovery.itb`（已附带，文件名不要改；如果你的 U-Boot 来自 OpenWrt 官方，把开头的 immortalwrt 改成 openwrt），按住 Reset 再通电（或串口 U-Boot 菜单选从 TFTP 启动 recovery），U-Boot 从 TFTP 加载进恢复系统，再打开 192.168.1.1 后台上传 `*-squashfs-sysupgrade.itb`",
        "从原厂第一次刷要拆机接串口（TTL 115200）：先刷 `*-bl31-uboot.fip`，再刷 `*-preloader.bin`，然后按上一条 U-Boot 模式进恢复系统刷 `*-squashfs-sysupgrade.itb`（见 OpenWrt Wiki JCG Q30 Pro 页）",
        "快速打包（ImageBuilder）没有 .bin；要 .bin 请选源码编译，或选 hanwckf MT798x（内核 5.4 较老）",
    ],
    ("q30pro", "hanwckf"): [
        "需要 hanwckf U-Boot：按住 Reset 通电进 U-Boot 网页（192.168.1.1），上传 `*-squashfs-factory.bin`",
        "已经在用 hanwckf 系固件：后台直接升级 `*-squashfs-sysupgrade.bin`",
    ],
    ("ac2100", "official"): [
        "已经是 OpenWrt / ImmortalWrt：后台直接升级 `*-squashfs-sysupgrade.bin`",
        "从原厂第一次刷：用 `*-squashfs-kernel1.bin` 和 `*-squashfs-rootfs0.bin`（按 OpenWrt Wiki 的漏洞刷机方法）",
    ],
}


def main():
    fw = sys.argv[1]
    proj = E("PROJ", "")
    flavor = "hanwckf" if proj == "hanwckf" else "official"
    built, warns = [], []
    for d in sorted(os.listdir(fw)):
        key = d.replace("firmware-", "")
        built.append(key)
        w = os.path.join(fw, d, "warnings.md")
        if os.path.isfile(w):
            for line in open(w, encoding="utf-8"):
                if line.strip() and line not in warns:
                    warns.append(line)
    plugins = [PLUGINS[k]["name"] for k in E("PLUGINS", "").split() if k in PLUGINS]
    out = [f"## {E('LABEL', '')}", ""]
    out.append(f"- 设备：{'、'.join(DEVICES[k]['name'] for k in built if k in DEVICES)}")
    out.append(f"- 方式：{'快速打包（ImageBuilder）' if E('MODE') == 'imagebuilder' else '源码编译'}")
    out.append(f"- 插件：{'、'.join(plugins) or '无'}")
    if E("EXTRA"):
        out.append(f"- 其他软件包：`{E('EXTRA')}`")
    out.append(f"- 后台：http://{E('LAN_IP', '192.168.1.1')}　用户 root")
    out.append(f"- 软件源：{E('MIRROR_NAME', '')}")
    if E("BUILD_RESULT") == "failure":
        out.append("- ⚠️ 有设备编译失败，日志在本次 Actions 运行的附件里")
    if E("NOTES"):
        out.append(f"- 说明：{E('NOTES')}")
    if warns:
        out += ["", "### 已跳过的软件包", ""] + [w.rstrip() for w in warns]
    out += ["", "### 刷机", ""]
    for k in built:
        lines = FLASH.get((k, flavor), [])
        if lines:
            out.append(f"- **{DEVICES[k]['name']}**")
            out += [f"  - {line}" for line in lines]
    out += ["", "刷机前请确认固件文件名里的型号与你的设备一致；校验值见 `sha256sums.txt`。"]
    print("\n".join(out))


if __name__ == "__main__":
    main()
