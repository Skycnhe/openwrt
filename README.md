# Q30 PRO 固件编译

两台 JCG Q30 PRO，U-Boot 不同，固件不能混刷：

| 机器 | U-Boot | 分区 | 固件 variant |
|---|---|---|---|
| 主/备用机 | 官方 U-Boot | 官方布局 (ubi 112MB) | `official` |
| 二级路由 6.1 | 237 大分区 U-Boot | expand 大分区 | `237` |

⚠️ 刷错 variant 会砖。刷前核对机器。

## 编译
GitHub Actions 手动触发 `Build Q30 firmware`，可选 variant（official / 237 / both）和 ImmortalWrt 版本。产物在 Actions Artifacts 下载。

## 说明
- 基于 ImmortalWrt ImageBuilder，插件包列表见 `packages.txt`
- official: 设备 `jcg_q30-pro`
- 237: 设备 `mt7981-237`（大分区布局）

## 选项
- 内核：latest = SNAPSHOT 最新内核（默认），stable = 25.12.2
- 插件：full 全套 / lite 精简 / none 纯净
- 主题：vantage / argon / bootstrap
- ACC：hw 硬件卸载 / sw 软件卸载 / off 关闭
- 两台布局不同，variant 必须选对，产物文件名带 variant 标识
