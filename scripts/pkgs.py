#!/usr/bin/env python3
"""计算一台设备要装的软件包。

  pkgs.py imagebuilder <proj> <version> <target> <arch>   → 按官方软件源索引校验，输出 PACKAGES 字符串
  pkgs.py source <proj>                                   → 输出 包名列表 + 需要额外添加的 feeds（官方 OpenWrt）

环境变量 PLUGINS（空格分隔的勾选项）、EXTRA（其他软件包，空格分隔，-pkg 表示移除）。
结果写入当前目录 packages.list / feeds.list / warnings.md
"""
import json
import os
import re
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLUGINS = {k: v for k, v in json.load(open(os.path.join(ROOT, "config/plugins.json"), encoding="utf-8")).items()
           if not k.startswith("_")}


def base_list():
    out = []
    with open(os.path.join(ROOT, "config/packages.txt"), encoding="utf-8") as f:
        for line in f:
            line = line.split("#", 1)[0].strip()
            out += line.split()
    return out


def fetch(url):
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "OpenWrt-Build"})
        with urllib.request.urlopen(req, timeout=90) as r:
            return r.read().decode("utf-8", "ignore")
    except Exception:
        return None


def index(proj, version, target, arch):
    """官方软件源里所有包名（opkg 的 Packages 或 apk 的 index.json）"""
    base = f"https://downloads.{proj}.org/releases/{version}"
    urls = [f"{base}/packages/{arch}/{feed}" for feed in ("base", "luci", "packages", "routing", "telephony")]
    urls.append(f"{base}/targets/{target}/packages")
    names, ok = set(), 0
    for u in urls:
        text = fetch(u + "/index.json")
        if text and text.lstrip().startswith("{"):
            names.update(json.loads(text).get("packages", {}).keys())
            ok += 1
            continue
        text = fetch(u + "/Packages")
        if text:
            names.update(re.findall(r"^Package: (\S+)", text, re.M))
            ok += 1
    return names if ok >= 3 else None


def main():
    mode, proj = sys.argv[1], sys.argv[2]
    chosen = os.environ.get("PLUGINS", "").split()
    want, remove, warn, feeds = [], [], [], []
    for item in base_list():
        (remove if item.startswith("-") else want).append(item.lstrip("-"))
    need_full = False
    for key in chosen:
        p = PLUGINS.get(key)
        if not p:
            continue
        if p.get("only") and proj not in p["only"]:
            warn.append(f"{p['name']}：{proj} 的软件源里没有，已跳过（换 ImmortalWrt 就有）")
            continue
        if proj == "openwrt" and p.get("feeds"):
            if mode != "source":
                warn.append(f"{p['name']}：官方 OpenWrt 软件源里没有，快速打包无法加入，已跳过（换 ImmortalWrt 或用源码编译）")
                continue
            feeds += p["feeds"]
        want += p["packages"]
        need_full |= bool(p.get("dnsmasq_full"))
    for item in os.environ.get("EXTRA", "").replace(",", " ").split():
        (remove if item.startswith("-") else want).append(item.lstrip("-"))
    if need_full:
        want.append("dnsmasq-full")
        remove.append("dnsmasq")
    want = list(dict.fromkeys(w for w in want if w not in remove))
    remove = list(dict.fromkeys(remove))

    if mode == "imagebuilder":
        version, target, arch = sys.argv[3], sys.argv[4], sys.argv[5]
        names = index(proj, version, target, arch)
        if names is None:
            warn.append("没能下载软件源索引，未校验包名")
        else:
            missing = [w for w in want if w not in names and not w.startswith("kmod-")]
            for m in missing:
                warn.append(f"`{m}` 在 {proj} {version}（{arch}）的软件源里不存在，已跳过")
            want = [w for w in want if w not in missing]
            for w in list(want):  # 自动加中文语言包
                m = re.fullmatch(r"luci-(?:app|theme)-(.+)", w)
                if m and f"luci-i18n-{m.group(1)}-zh-cn" in names:
                    want.append(f"luci-i18n-{m.group(1)}-zh-cn")
        result = " ".join(dict.fromkeys(want)) + "".join(" -" + r for r in remove)
    else:
        result = "\n".join(want + ["-" + r for r in remove])

    with open("packages.list", "w", encoding="utf-8") as f:
        f.write(result.strip() + "\n")
    with open("feeds.list", "w", encoding="utf-8") as f:
        f.write("\n".join(dict.fromkeys(feeds)) + ("\n" if feeds else ""))
    with open("warnings.md", "a", encoding="utf-8") as f:
        for w in warn:
            f.write(f"- {w}\n")
    print(result)
    for w in warn:
        print("::warning::" + w.replace("`", ""))


if __name__ == "__main__":
    main()
