# VWrt — OpenWrt 云编译仓库

基于 [coolsnowwolf/lede](https://github.com/coolsnowwolf/lede)（Lean 源码）、[VIKINGYFY/immortalwrt](https://github.com/VIKINGYFY/immortalwrt)（VIKINGYFY 源码）、[LiBwrt/LibWrt](https://github.com/LiBwrt/LibWrt)（LibWrt 源码）和 [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt)（官方 ImmortalWrt）的 OpenWrt 云编译仓库，通过 GitHub Actions 自动构建多设备、多防火墙栈的固件。

## 目录

- [VWrt — OpenWrt 云编译仓库](#vwrt--openwrt-云编译仓库)
  - [目录](#目录)
  - [固件风味](#固件风味)
  - [支持设备](#支持设备)
  - [CI 工作流](#ci-工作流)
    - [编译核心](#编译核心)
    - [预设工作流](#预设工作流)
    - [DEFAULT 工作流参数](#default-工作流参数)
    - [构建缓存](#构建缓存)
  - [配置组织](#配置组织)
    - [主维护配置文件](#主维护配置文件)
  - [Overlay 系统](#overlay-系统)
    - [内置 Overlay](#内置-overlay)
    - [自定义 Overlay](#自定义-overlay)
  - [固件默认值](#固件默认值)
  - [APK 构建补丁](#apk-构建补丁)
  - [产物命名](#产物命名)
  - [下载固件](#下载固件)
  - [刷机说明](#刷机说明)
  - [致谢](#致谢)

## 固件风味

| 风味（产物标记） | 源码 | 分支或标签 | 防火墙 | 说明 |
|------|------|------|--------|------|
| **`lean`**（LWRT） | [coolsnowwolf/lede](https://github.com/coolsnowwolf/lede) | `master` | fw3 | Lean 源码，兼容性好 |
| **`vikingyfy`**（入口 `vikingyfy`） | [VIKINGYFY/immortalwrt](https://github.com/VIKINGYFY/immortalwrt) | `main` | fw4 (nftables) | VIKINGYFY 源码，用于高通设备 |
| **`libwrt`**（LIBWRT） | [LiBwrt/LibWrt](https://github.com/LiBwrt/LibWrt) | `25.12-nss` | fw4 (nftables) | LibWrt 源码，用于高通设备 |
| **`immortalwrt`** | [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt) | GL-MT6000 固定 [v25.12.2](https://github.com/immortalwrt/immortalwrt/tree/v25.12.2)，其他非 IPQ 设备使用 `master` | fw4 (nftables) | 官方 ImmortalWrt |

**源码选择机制** 由 `SOURCE_TYPE` 和设备型号共同决定。`lean` 使用 coolsnowwolf/lede。`vikingyfy` 和 `libwrt` 在高通（IPQ）设备上分别使用 VIKINGYFY 的 immortalwrt 和 `LiBwrt/LibWrt`，在非 IPQ 设备上使用官方 ImmortalWrt。显式传入 `WRT_REPO_URL` 时以传入仓库为准。

**GL-MT6000 稳定版** 适用于 Wi-Fi 和无 Wi-Fi 两种配置。选择 `libwrt` 或 `vikingyfy` 并将源码 HASH 留空即可。上游 `openwrt-25.12` 分支仍标为 `25.12-SNAPSHOT`，因此 `CORE-ALL.yml` 固定使用正式发布标签，后续升级需手动更新标签。

**Go 编译工具链** 在 GL-MT6000、CMIOT-AX18 和 JD-AX6600 的 FW4 构建中，`Scripts/prepare_go_toolchain.sh` 将 ImmortalWrt 25.12 的默认 `golang/host` 切换到 Go 1.27。MT6000 的 `v25.12.2` 使用固定的 packages 提交，脚本按[官方配方](https://github.com/immortalwrt/packages/blob/8d87bed9f6714dfdafe807aedf63f0a35e36b8cc/lang/golang/golang1.27/Makefile)补入 Go 1.27.5。LibWrt 直接使用 `openwrt-25.12` 已有的 1.27.5 或更新的 1.27 补丁版。Go 1.26 配方保留供显式依赖使用。升级稳定版时需同步核对脚本中的 packages 提交和 Go 配方。

**Go 引导加速** 上述构建在 GitHub Actions 中通过 `actions/setup-go` 准备 Go 1.27.5，跳过多阶段引导编译。OpenWrt 仍按自己的配方编译 host Go。若安装失败或配置中已指定引导方式，则沿用原配置。本地构建及导出的 `seed.config` 均不依赖 Runner 上的 Go 路径。

**Node.js 预编译** `Scripts/lib/lang_node_prebuilt.sh` 在 25.12 中仅替换 `feeds/packages/lang/node/node`，保留其他 `node-*` 子包和已有软链。找不到匹配分支或替换失败时沿用官方配方。此步骤不会主动启用 Node.js，实际编译时仍需上游提供对应架构的预编译包。

**风味命名：** 元信息中的“源码风味”、产物文件名前缀和发布名都以实际克隆的上游仓库为准。VIKINGYFY 源码标记为 `vikingyfy`；非 IPQ 设备即使在入口选择 `vikingyfy` 或 `libwrt`，构建结果也会标记为 `immortalwrt`。

三种入口共用同一套设备配置和构建脚本，通过 `SOURCE_TYPE`（`lean` / `vikingyfy` / `libwrt`）和 `WRT_FIREWALL` 参数区分。`vikingyfy` 与 `libwrt` 都属于 iwrt 配置族，默认使用 fw4；`lean` 默认使用 fw3。

## 支持设备

| 设备 | 架构 | 备注 |
|------|------|------|
| `CMIOT-AX18-NOWIFI` | qualcommax-ipq60xx / aarch64 | 默认无 Wi-Fi |
| `JD-AX1800PRO-WIFI` | qualcommax-ipq60xx / aarch64 | 京东云亚瑟，带 Wi-Fi |
| `JD-AX1800PRO-NOWIFI` | qualcommax-ipq60xx / aarch64 | 京东云亚瑟，无 Wi-Fi |
| `JD-AX6600-WIFI` | qualcommax-ipq60xx / aarch64 | 京东云雅典娜，带 Wi-Fi |
| `GL-MT6000-WIFI` | mediatek-filogic / aarch64 | GL.iNet MT6000，带 Wi-Fi |
| `GL-MT6000-NOWIFI` | mediatek-filogic / aarch64 | GL.iNet MT6000，无 Wi-Fi |

如需调整具体机型勾选项，修改对应配置文件中的 `CONFIG_TARGET_DEVICE_*`。设备别名、`*-nowifi` 对应的 overlay 推导等映射集中在 `Scripts/lib/device_registry.sh`。

## CI 工作流

[![CUSTOM-LWRT](https://github.com/jw10126121/VWrt/actions/workflows/CUSTOM-LWRT.yml/badge.svg)](https://github.com/jw10126121/VWrt/actions/workflows/CUSTOM-LWRT.yml)
[![CUSTOM-IWRT](https://github.com/jw10126121/VWrt/actions/workflows/CUSTOM-iwrt.yml/badge.svg)](https://github.com/jw10126121/VWrt/actions/workflows/CUSTOM-iwrt.yml)
[![CUSTOM-IWRT-ALL](https://github.com/jw10126121/VWrt/actions/workflows/CUSTOM-iwrt-all.yml/badge.svg)](https://github.com/jw10126121/VWrt/actions/workflows/CUSTOM-iwrt-all.yml)
[![DEFAULT](https://github.com/jw10126121/VWrt/actions/workflows/DEFAULT.yml/badge.svg)](https://github.com/jw10126121/VWrt/actions/workflows/DEFAULT.yml)

### 编译核心

所有对外工作流都通过 `uses: ./.github/workflows/CORE-ALL.yml` 调用 **CORE-ALL** 完成实际构建。`CORE-ALL` 只提供 `workflow_call` 入口，不能直接手动触发；克隆源码、应用 apk 补丁、合并配置、缓存、编译、整理产物、上传 Artifact 和发布 Release 都在其中完成。

### 预设工作流

| 工作流 | 触发方式 | 设备数 | 说明 |
|--------|----------|--------|------|
| **CUSTOM-LWRT** | 手动 | 3 | `lean` + fw3：CMIOT-AX18-NOWIFI（frps）、GL-MT6000-WIFI、JD-AX6600-WIFI |
| **CUSTOM-IWRT** | 手动 | 3 | 可选 `vikingyfy` / `libwrt`（默认 `libwrt`）：CMIOT-AX18-NOWIFI（frps）、GL-MT6000-NOWIFI、JD-AX6600-WIFI |
| **CUSTOM-IWRT-ALL** | 手动 | 4 | 在 CUSTOM-IWRT 基础上增加 GL-MT6000-WIFI；MT6000 均使用官方 ImmortalWrt |
| **DEFAULT** | 手动 | 1 | 单设备自定义构建，灵活选择参数 |

> 各工作流的 `schedule` 定时触发当前均已注释，需在 Actions 页面手动运行。

`CUSTOM-IWRT` 与 `CUSTOM-IWRT-ALL` 的高通设备跟随 `SOURCE_TYPE` 选择的源码分支，GL-MT6000 默认使用官方 ImmortalWrt 稳定版，产物风味标记为 `immortalwrt`。预设工作流对 `libwrt` 显式传入 `apk`，`vikingyfy` 的 `auto` 也会解析为 `apk`。

### DEFAULT 工作流参数

手动运行 `DEFAULT` 时，可输入以下参数：

| 参数 | 说明 | 示例 |
|------|------|------|
| `WRT_DEVICE` | 设备型号 | `cmiot-ax18-nowifi` |
| `SOURCE_TYPE` | 构建入口 / 源码类型 | `lean` / `vikingyfy` / `libwrt` |
| `WRT_FIREWALL` | 防火墙栈 | `auto` / `fw3` / `fw4` |
| `WRT_FRP_MODE` | FRP 模式 | `frpc` / `frps` / `frp` / `none` |
| `WRT_USB_MODE` | USB 模式 | `default` / `usb` / `nousb` |
| `WRT_PACKAGE_MANAGER` | 包管理器 | `auto` / `apk` / `ipk` |
| `WRT_OVERLAYS` | 高级兜底差异层，逗号分隔 | `frps,nousb` |
| `WRT_EXTRA_CONFIGS` | 临时附加配置项 | `luci-app-wol,CONFIG_PACKAGE_xxx=y` |
| `WRT_LUCI_BRANCH` | LuCI feed 分支 | `openwrt-23.05` |
| `WRT_DIY_SETTING` | 自定义设置脚本 | `diy_config.sh`（默认） |
| `WRT_DIYPackages` | 包脚本选择 | `auto`（默认）/ `Packages.sh` |
| `WRT_DEFAULT_LANIP` | 默认 LAN IP | `192.168.0.1` |
| `WRT_RELEASE_FIRMWARE` | 是否发布 Release | `true` / `false` |
| `WHAT_MY_SAY` | 编译说明，写入固件说明与通知 | `测试固件` |
| `WRT_SOURCE_HASH_INFO` | 固定 git 提交 | commit hash |

**参数说明：**

- `SOURCE_TYPE` 只决定构建入口；入口 `vikingyfy` 对应的 VIKINGYFY 源码风味标记为 `vikingyfy`，非 IPQ 设备会回退到官方 ImmortalWrt，风味按实际源码显示为 `immortalwrt`
- `WRT_LUCI_BRANCH` 留空时使用源码默认 LuCI feed
- `WRT_DIY_SETTING` 默认 `diy_config.sh`，会接收主机名、LAN IP、主题、包管理器等参数；替换为 `Scripts/` 下的其他脚本即可套用自定义设置
- `WRT_DIYPackages` 默认 `auto`：优先使用 `Scripts/Packages-<设备名>.sh` 或短名脚本；填 `Packages.sh` 可强制使用通用包脚本
- `WRT_FRP_MODE` 默认 `frpc`；`frp` 表示同时启用 `frpc` 与 `frps`，日常切换不再需要手输 overlay
- `WRT_USB_MODE` 默认 `default`，表示保持设备主配置中的 USB 能力；选 `usb/nousb` 时才额外叠加 overlay
- `WRT_PACKAGE_MANAGER` 默认 `apk`；显式选 `auto` 时，核心工作流检出源码后读取上游 Kconfig 的 `USE_APK` 默认值（启用则用 `apk`，未启用或没有该选项则用 `ipk`）。手动指定 `apk` 或 `ipk` 优先；`CUSTOM-LWRT` 预设继续使用 `ipk`。
- `WRT_OVERLAYS` 保留为自定义 overlay 的高级兜底输入，会追加在结构化选项之后
- `WRT_EXTRA_CONFIGS` 用于临时追加 Kconfig 配置，支持 `luci-app-wol`、`luci-app-wol=y`、`CONFIG_PACKAGE_xxx=y` 等写法，可用空格、逗号或换行分隔
- `WHAT_MY_SAY` 会写入编译说明文件和开始/结果通知，便于标记本次构建用途
- overlay 文件可用 `# OVERLAY_GROUP=<组名>` 声明互斥组；同组内按 `WRT_OVERLAYS` 顺序以最后一个为准
- `WRT_SOURCE_HASH_INFO` 留空时使用设备默认的分支或标签。填写后会覆盖默认版本，检出指定提交。批量构建涉及不同源码仓库，固定 HASH 时需确保该提交适用于各设备。

### 构建缓存

工具链缓存按 Runner 环境、源码仓库/分支、目标平台、最终 `.config` 中的非软件包配置和完整源码提交生成精确键；在配置和 Runner 镜像版本相同的范围内，可回退到较早源码提交的缓存。恢复后仍由 OpenWrt 检查依赖，不保证跳过工具链重建；工具链缓存仅在固件编译成功后保存。ccache 按 Runner 系统/架构、源码仓库/分支及目标平台隔离，精确键按设备配置标签区分，并可在同一范围内回退到其他配置的缓存；命中精确键后不重复保存。恢复缓存后会整理 staging 时间戳并打印命中状态与 ccache 统计。缓存不包含源码和 feeds；缓存键带版本前缀（当前工具链和 ccache 均为 `v4`），旧版本记录会自动隔离，首次构建工具链可能耗时较长。

## 配置组织

配置按以下顺序合并（后加载的内容覆盖前面的同名项）：

```
通用配置（按优先级取第一个匹配项）
  Config/general-<设备名>.txt      # 设备专用，如 general-cmiot-ax18-wifi.txt
  Config/general-<设备简写>.txt    # 去掉 -wifi/-nowifi 后的简写
  Config/general-<源码入口值>.txt  # 如 general-lean.txt、general-vikingyfy.txt
  Config/general-iwrt.txt          # iwrt 配置族（fw4 或 vikingyfy/libwrt）
  Config/general.txt               # 通用基线

设备主配置
  Config/<设备名>-fw4-iwrt.txt     # iwrt 配置族 / fw4 优先
  Config/<设备名>-fw3.txt          # fw3
  Config/<设备名>.txt              # 兼容旧文件名
  # nowifi 设备找不到自身配置时，回退到对应的 <短名>-wifi 配置

差异层
  Config/device-overlays/<设备名>-<FW>.txt  # 可选的设备差异层（FW 大写，如 FW3；仓库当前未提供）
  Config/overlays/<overlay>.txt             # 功能差异层，按 WRT_OVERLAYS 顺序叠加
```

通用配置只会选中一个文件，不会同时叠加设备专用配置和基线配置。所有合并完成后会按配置键去重，保留最后一次出现的值。

### 主维护配置文件

| 设备 | fw3 配置 | fw4 配置 |
|------|----------|----------|
| CMIOT-AX18 | `Config/cmiot-ax18-wifi-fw3.txt` | `Config/cmiot-ax18-wifi-fw4-iwrt.txt` |
| JD-AX1800PRO | `Config/jd-ax1800pro-wifi-fw3.txt` | `Config/jd-ax1800pro-wifi-fw4-iwrt.txt` |
| GL-MT6000-WIFI | `Config/gl-mt6000-wifi-fw3.txt` | `Config/gl-mt6000-wifi-fw4-iwrt.txt` |
| JD-AX6600-WIFI | `Config/jd-ax6600-wifi-fw3.txt` | `Config/jd-ax6600-wifi-fw4-iwrt.txt` |

`*-nowifi` 构建目标会自动复用对应 `*-wifi` 主配置，并追加 `nowifi-*` overlay。

## Overlay 系统

Overlay 用于在不修改设备主配置的前提下叠加功能差异。

### 内置 Overlay

| Overlay | 说明 |
|---------|------|
| `frpc` | FRP 内网穿透客户端 |
| `frps` | FRP 内网穿透服务端 |
| `frp` | 同时启用 FRP 客户端与服务端 |
| `usb` | USB 支持 |
| `nousb` | 移除 USB 支持 |
| `nowifi-ipq60xx` | IPQ60XX 设备移除 Wi-Fi |
| `nowifi-filogic` | Filogic（如 GL-MT6000）设备移除 Wi-Fi |

包管理器不是 overlay，请使用 `WRT_PACKAGE_MANAGER`（`auto` / `apk` / `ipk`）选择。`*-nowifi` 设备会根据平台自动追加对应的 `nowifi-*` overlay，无需手动填写。

### 自定义 Overlay

1. 在 `Config/overlays/` 下创建 `.txt` 文件，例如 `Config/overlays/myvpn.txt`
2. 使用时在 `WRT_OVERLAYS` 中填入文件名（不含扩展名），例如 `WRT_OVERLAYS=myvpn`
3. 后面的 overlay 会覆盖前面的同名配置
4. 可通过 `# OVERLAY_GROUP=<组名>` 声明互斥组，同组只保留最后出现的 overlay

## 固件默认值

| 项目 | 默认值 |
|------|--------|
| 主题 | Fluent（`WRT_THEME_NAME=auto` 解析结果；源码无该主题时回退源码默认） |
| 主机名 | `Linjw` |
| LAN IP | `192.168.0.1` |
| 用户名 | `root` |
| 密码 | 空密码 |
| WiFi 名称 | `OpenwrtAP`（带 Wi-Fi 的设备） |
| WiFi 密码 | `88886666`（带 Wi-Fi 的设备） |

WiFi 默认值可通过 `CORE-ALL` 的 `WRT_WIFI_SSID` / `WRT_WIFI_PASSWORD` 覆盖；`DEFAULT` 工作流未暴露这两个输入。

**Nikki 首次启动**　全新安装后，Nikki 默认关闭。可在 LuCI 中直接启用并保存应用。预选的 `vwrt-direct.yaml` 只做直连，不含节点，也不依赖订阅。Zashboard 面板沿用上游在线下载方式。切换到自己的配置后，远程订阅和额外规则集仍需能正常下载。

**Nikki 数据库**　VWrt 单独提供 [`nikki-geodata`](Scripts/packages/nikki-geodata/Makefile) 数据包。它依赖 `nikki`，后端可独立使用。数据包的版本号按 UTC 构建日期生成。

每次 VWrt 构建选中数据包后，`Scripts/lib/preload_nikki.sh` 查询 [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat/tree/release) 的 `release` 分支最新提交，获取该提交下三份文件的 SHA-256，写入构建树的 `package/nikki-geodata/geodata.mk`。脚本提前执行 OpenWrt 原生的 `make package/nikki-geodata/download`，后续全局 `make download` 复用已校验的 `DL_DIR` 文件。

构建机在 OpenWrt 根目录的 `.nikki-geodata/` 保存最近一次校验成功的完整数据和版本清单。GitHub Actions 按数据提交缓存，供不同设备的构建复用。备用缓存不会写入固件。

- 版本查询、下载或校验失败时，重新核对上一份清单和全部三个文件。全部匹配才沿用旧版，构建日志会告警并显示实际使用的提交。
- 没有完整可用的缓存时，本次构建只取消 `nikki-geodata`，更新导出配置并告警。Nikki 后端和直连配置保留，使用依赖 GeoSite 或 GeoIP 的规则前需要另行安装数据包或下载数据库。其他包的下载和编译错误仍按原流程处理。

| FW4 默认配置 | `CONFIG_PACKAGE_nikki` | `CONFIG_PACKAGE_nikki-geodata` | 安装方式 |
|---|---|---|---|
| GL-MT6000、JD-AX6600 | `y` | `y` | 后端和数据库均内置 |
| CMIOT-AX18、JD-AX1800 Pro | `m` | `m` | 从产物的 `luci-app-nikki/` 目录一起安装后端、依赖和数据包 |

可将后端设为 `y`、数据包设为 `m`，刷机后单独安装数据库。关闭数据包后构建时跳过下载，后端仍保留直连配置。若从旧版合并包升级，请先更新后端，再安装数据包，以免两个包同时占用相同路径。

数据包仅安装 `/etc/nikki/run/` 下的 `GeoSite.dat`、`geoip.metadb`（默认模式）和 `GeoIP.dat`（DAT 模式）。以数据提交 `5c441ce8182d` 为例，三份文件合计 28.47 MiB，单独打成 SquashFS 镜像（XZ、256 KiB 分块）约为 5.08 MiB。实际固件增量取决于数据版本、压缩设置和镜像对齐。使用 `IP-ASN` 规则时还需另行下载 `ASN.mmdb`。

默认直连配置未开启地理数据库自动更新。启动时读取预置文件不会复制数据库。SquashFS 固件内置数据包时，原版保留在只读层。更新有变化的文件时，新版写入可写层并遮盖原版，后续更新替换可写层的版本。后装的数据包只占用可写层。

## APK 构建补丁

APK 构建会在源码的 `package/system/apk/patches/` 写入 `0101-allow-untrusted-by-default.patch`（见 `Scripts/apk-tools.sh`），让固件默认允许安装未受信任的 APK。该步骤只在解析后的包管理器为 `apk` 时执行，IPK 构建不受影响。

补丁会放宽 APK 的签名信任校验，仅建议在自用固件中保留；如需恢复严格校验，可在 `CORE-ALL` 中跳过该步骤或移除对 `Scripts/apk-tools.sh` 的调用。

## 产物命名

固件、配置说明和安装包使用同一前缀：

```text
<源码风味>_<设备别名>_<防火墙>_<包管理器>_<FRP角色>_<开始时间>_<源码短hash>
```

例如：

```text
libwrt_cmiot_ax18_nowifi_fw4_apk_frps_D261025_T120000_1a2b3c4
```

- 固件镜像在原前缀后追加镜像类型，如 `_squashfs-sysupgrade.bin`
- 配置与说明文件：`config_<前缀>.txt`、`readme_<前缀>.txt`；存在 `seed.config` 时另有 `config_seed_<前缀>.txt`
- 安装包目录与压缩包：`<前缀>_Packages/`、`<前缀>_Packages.zip`
- 安装包目录按插件分组，分组里只保留需要上传安装的包：`.config` 中为 `=y`（已编译进固件）的依赖会被跳过，插件主包与语言包始终保留
- Artifact 名称：`<前缀>` 与 `<前缀>-packages`；Release 的 tag 和标题同样使用 `<前缀>`

短 hash 取实际检出源码提交的 Git 默认短 hash（通常为 7 位）。GL-MT6000 使用同一个 ImmortalWrt 正式版标签时，源码短 hash 保持不变。

## 下载固件

- **Actions 构建产物**：[VWrt Actions](https://github.com/jw10126121/VWrt/actions)。选择对应运行记录，下载无 `-packages` 后缀的固件 Artifact 和 `<前缀>-packages` 安装包 Artifact。
- **发布页**：[VWrt Releases](https://github.com/jw10126121/VWrt/releases)
- **上游源码**：[coolsnowwolf/lede](https://github.com/coolsnowwolf/lede)（Lean）| [VIKINGYFY/immortalwrt](https://github.com/VIKINGYFY/immortalwrt)（VIKINGYFY）| [LiBwrt/LibWrt](https://github.com/LiBwrt/LibWrt)（LibWrt）| [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt)（官方 ImmortalWrt）

## 刷机说明

以下方式适用于当前 lean 固件；iwrt 配置族（fw4）请以实际生成的镜像类型为准：

| 刷机方式 | 固件文件 | 说明 |
|----------|----------|------|
| U-Boot 恢复 | `*_squashfs-recovery.bin` | 适用于 Hugo U-Boot + 原厂 CDT + 双分区 GPT |
| LuCI 在线升级 | `*_squashfs-sysupgrade.bin` | 在 LuCI 系统升级页面上传 |

刷写前请确认镜像对应的设备、防火墙栈和包管理器，避免跨机型或跨配置刷入。

---

> ⚠️ 本仓库仅供学习与交流使用，请自行评估刷机风险并遵守相关法律法规。

## 致谢

- [coolsnowwolf/lede](https://github.com/coolsnowwolf/lede) — Lean大佬的 OpenWrt 源码
- [VIKINGYFY/immortalwrt](https://github.com/VIKINGYFY/immortalwrt) — VIKINGYFY大佬的 ImmortalWrt 源码
- [LiBwrt/LibWrt](https://github.com/LiBwrt/LibWrt) — LibWrt大佬的 OpenWrt 源码
- [OpenWrt](https://github.com/openwrt/openwrt) — OpenWrt 官方项目
- 感谢所有上游贡献者和社区用户的支持与反馈
- 本项目大部分功能由AI实现
