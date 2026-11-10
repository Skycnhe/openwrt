#!/usr/bin/env python3
"""解析运行参数：源码 / 版本 / 设备 / 模式，输出构建矩阵到 $GITHUB_OUTPUT。

环境变量（来自 workflow inputs，定时任务时为空，使用默认值）：
  IN_DEVICE IN_SOURCE IN_MODE IN_MIRROR IN_LAN_IP IN_PUBLISH IN_EXTRA IN_THEME IN_ACC + PLUGIN_<key>=true/false
"""
import json
import os
import re
import subprocess
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEVICES = json.load(open(os.path.join(ROOT, "config/devices.json"), encoding="utf-8"))
PLUGINS = {k: v for k, v in json.load(open(os.path.join(ROOT, "config/plugins.json"), encoding="utf-8")).items()
           if not k.startswith("_")}

SOURCES = {  # 运行页面里的选项 → (项目, 分支)
    "ImmortalWrt 24.10": ("immortalwrt", "24.10"),
    "ImmortalWrt 25.12": ("immortalwrt", "25.12"),
    "OpenWrt 24.10": ("openwrt", "24.10"),
    "OpenWrt 25.12": ("openwrt", "25.12"),
    "hanwckf MT798x 21.02（仅 Q30 PRO，出 .bin）": ("hanwckf", "21.02"),
}
GIT = {
    "openwrt": "https://github.com/immortalwrt/immortalwrt.git",
    "immortalwrt": "https://github.com/immortalwrt/immortalwrt.git",
    "hanwckf": "https://github.com/hanwckf/immortalwrt-mt798x.git",
}
THEMES = {  # 主题下拉框 → 插件键
    "Argon": ["argon"],
    "Vantage": ["vantage"],
    "Argon + Vantage": ["argon", "vantage"],
    "默认 Bootstrap": [],
}
ACCS = {  # 网络加速下拉框 → 插件键（按前缀匹配）
    "内置": ["acc"],
    "TurboACC": ["turboacc"],
    "关闭": [],
}
MIRRORS = {"中科大 USTC": "https://mirrors.ustc.edu.cn", "南京大学 NJU": "https://mirror.nju.edu.cn", "官方源": ""}


def env(k, default=""):
    v = os.environ.get(k, "").strip()
    return v if v else default


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "OpenWrt-Build"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8", "ignore")


def latest_release(proj, branch):
    """downloads.<proj>.org/releases/ 里该分支最新的正式版（跳过 rc / SNAPSHOT）"""
    html = fetch(f"https://downloads.{proj}.org/releases/")
    vers = set(re.findall(r'href="(?:/releases/)?(%s\.\d+)/"' % re.escape(branch), html))
    if not vers:
        sys.exit(f"::error::{proj} {branch} 还没有正式版")
    return max(vers, key=lambda v: [int(x) for x in v.split(".")])


def git_head(url, ref):
    out = subprocess.check_output(["git", "ls-remote", url, ref], text=True).split()
    return out[0] if out else ""


def main():
    event = env("GITHUB_EVENT_NAME")
    sched = {}
    if event == "schedule":  # 定时任务：源码与插件取自 config/schedule.json
        try:
            sched = json.load(open(os.path.join(ROOT, "config/schedule.json"), encoding="utf-8"))
        except (OSError, ValueError):
            sched = {}
    src_label = sched.get("source") or env("IN_SOURCE", "ImmortalWrt 24.10")
    if src_label not in SOURCES:
        sys.exit(f"::error::未知源码：{src_label}")
    proj, branch = SOURCES[src_label]
    mode = "source" if env("IN_MODE", "快速").startswith("源码") or proj == "hanwckf" else "imagebuilder"
    dev_label = env("IN_DEVICE", "全部")
    keys = [k for k, d in DEVICES.items() if dev_label in ("全部", d["name"])]
    notes = []
    if proj == "hanwckf" and mode == "source" and not env("IN_MODE", "快速").startswith("源码"):
        notes.append("hanwckf 源码没有 ImageBuilder，已自动改为源码编译（约 2 小时）")

    if proj == "hanwckf":
        sha = git_head(GIT[proj], "refs/heads/openwrt-21.02")
        version, ref = f"21.02-{sha[:7]}", "openwrt-21.02"
    else:
        version = latest_release(proj, branch)
        ref = "v" + version

    matrix = []
    for k in keys:
        d = DEVICES[k]
        flavor = "hanwckf" if proj == "hanwckf" else "official"
        if flavor not in d:
            notes.append(f"{d['name']} 不在 hanwckf MT798x 源码里，已跳过")
            continue
        info = d[flavor]
        matrix.append({"id": k, "name": d["name"], **info})
    if not matrix:
        sys.exit("::error::没有可编译的设备：" + "；".join(notes))

    plugins = [k for k in PLUGINS if k not in ("argon", "vantage", "acc", "turboacc")
               and env("PLUGIN_" + k.upper(), "false") == "true"]
    plugins += THEMES.get(env("IN_THEME", "Argon"), ["argon"])
    acc_label = env("IN_ACC", "内置")
    plugins += next((v for k, v in ACCS.items() if acc_label.startswith(k)), ["acc"])
    if sched.get("plugins"):
        plugins = sched["plugins"]

    mirror_label = env("IN_MIRROR", "中科大 USTC")
    lan_ip = env("IN_LAN_IP", "192.168.1.1")
    if not re.fullmatch(r"(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})", lan_ip) or \
            any(int(x) > 255 for x in lan_ip.split(".")):
        sys.exit(f"::error::LAN IP 格式不对：{lan_ip}")

    out = {
        "proj": proj, "branch": branch, "version": version, "ref": ref, "git": GIT[proj], "mode": mode,
        "matrix": json.dumps({"include": matrix}, ensure_ascii=False),
        "plugins": " ".join(plugins), "extra": env("IN_EXTRA"),
        "mirror": MIRRORS.get(mirror_label, MIRRORS["中科大 USTC"]), "mirror_name": mirror_label,
        "lan_ip": lan_ip, "publish": "false" if env("IN_PUBLISH", "true") == "false" else "true",
        "tag_prefix": f"{proj}-{version}-", "notes": "；".join(notes),
        "label": f"{src_label.split(' ')[0]} {version}",
    }
    print(json.dumps(out, ensure_ascii=False, indent=2))
    gh = os.environ.get("GITHUB_OUTPUT")
    if gh:
        with open(gh, "a", encoding="utf-8") as f:
            for k, v in out.items():
                f.write(f"{k}={v}\n")


if __name__ == "__main__":
    main()
