# Orange Pi 5 Ultra × 飞牛 OS（FnOS）板载 Wi-Fi 启用方案

在 Orange Pi 5 Ultra（RK3588）的飞牛 OS 上启用板载 **AP6611S（Synaptics SYN43711）** Wi-Fi。

✅ 已实测：内核 `6.18.18.c963-trim`，扫描正常（2.4G/5G，最高 270 Mbit/s），重启自动加载。

> ## ⚠️ 重要提示（请先阅读）
>
> **本方案仅为技术可行性验证**，驱动为厂商/社区移植的 bcmdhd，存在多个已知 Bug 与兼容性问题，例如：
>
> - 能扫描到 Wi-Fi，但连接时可能报 `The device could not be readied for configuration`（已提供修复，见下文"连接问题修复"）；
> - MAC 地址每次开机随机变化，可能影响依赖固定 MAC 的场景；
> - 依赖厂商私有固件，内核升级后需要重新编译驱动，维护成本较高。
>
> **如果你只是想正常使用 Wi-Fi，最建议购买一个主流 USB 无线网卡**（主线内核直接支持，即插即用、稳定可靠），不要折腾板载网卡。
>
> 以下内容仅供有动手能力、愿意折腾的玩家参考。

---

## 背景

飞牛官方未适配 Orange Pi 5 Ultra，社区版（[ophub/fnnas](https://github.com/ophub/fnnas)）可以启动，但板载 Wi-Fi 无法识别。原因有三，缺一不可：

1. **DTB 未启用 SDIO 控制器**：飞牛运行 DTB 中 `mmc@fe2d0000` 是 `disabled`，Wi-Fi 芯片根本没被枚举；
2. **主线内核没有驱动**：SYN43711 只有厂商/社区维护的 **bcmdhd** 驱动，主线内核没有；
3. **缺芯片固件**：`fw_syn43711a0_sdio.bin` 等固件未随系统分发。

> ⚠️ 之前网上流传的做法是"把官方 Orange Pi DTB 替换进飞牛"，这会导致**开不了机**：官方 DTB 是厂商 5.10/6.1 内核时代的，与飞牛主线 6.12/6.18 内核绑定不兼容，phandle 也不能照抄。本方案完全避免替换 DTB。

---

## 方案原理（三件套）

### 1. DTB 叠加层（不替换、可回退）

飞牛使用 Armbian 式启动（`/boot/armbianEnv.txt` + `boot.scr`），支持设备树叠加层：

- 启用 `mmc@fe2d0000`（SDIO 控制器）：4-bit、SDIO 带内中断、不可移除；
- pinctrl 使用官方正确的 **sdiom0**（飞牛原 DTB 误写为 sdiom1）；
- 新增 `sdio-pwrseq`：复位脚 **GPIO2_C5**、200ms 上电延时。

**叠加层应用失败时 U-Boot 自动恢复原 DTB，不会变砖。**

### 2. 驱动（Armbian bcmdhd 源码编译）

使用 [armbian/bcmdhd-dkms](https://github.com/armbian/bcmdhd-dkms) 维护版源码，针对当前内核编译：

- 关键配置：`CONFIG_BCMDHD_OOB := n`（关闭 OOB 中断，改用 SDIO 带内中断；飞牛 DTB 没有 OOB GPIO）；
- 依赖：飞牛内核里 cfg80211 是模块，必须先于 bcmdhd 加载（脚本已通过 softdep 处理）。

### 3. 固件

需要以下文件（厂商私有二进制，本仓库不直接分发，获取方式见下文）：

| 文件 | 用途 |
|---|---|
| `fw_syn43711a0_sdio.bin` | 主固件 |
| `clm_syn43711a0.blob` | 信道/法规参数 |
| `nvram_ap6611s.txt` | 校准参数（5 Ultra 专用变体更佳） |
| `SYN43711A0.hcd` | 蓝牙固件（可选，蓝牙侧备用） |

**固件获取**（详见下文"1.1 固件获取"一节）：

- 首选：从你手上能正常使用板载 Wi-Fi 的官方系统里直接复制（一条命令）；
- 备选：下载官方 Orange Pi Ubuntu 镜像后从根文件系统里提取；
- 应急：在 Armbian 社区论坛搜索上述文件名（社区有分享）。

> 版权说明：固件文件版权归 Synaptics/AMPAK 所有，仅供你合法拥有的设备使用。本仓库**不托管任何固件二进制**，仅提供获取指引。

---

## 目录结构

```
.
├── install.sh                        # 一键部署（叠加层+驱动+固件+开机自启）
├── build-bcmdhd.sh                   # 编译 bcmdhd 驱动（不同内核版本时使用）
├── build-overlay.sh                  # 编译叠加层 .dtbo（需要 dtc）
├── overlay/
│   └── rk3588-orangepi-5-ultra-wifi-overlay.dts   # 叠加层源码
├── scripts/
│   └── verify_dtb.py                 # DTB/叠加层校验脚本
└── docs/
    └── PR-comment.md                 # 供 ophub/fnnas 仓库反馈使用的文案
```

## 快速开始

在 Orange Pi 5 Ultra 的飞牛系统里执行（需要 root/sudo 和网络）：

> 💾 **免编译选项**：如果你的飞牛内核版本是 `6.18.18.c963-trim`，可以直接从本仓库 [Releases](https://github.com/Finn-dz/orangepi5-ultra-fnos-wifi/releases) 下载预编译的 `bcmdhd_sdio.ko` 和 `dhd_static_buf_sdio.ko`，放入 `modules/` 目录后执行 `sudo bash install.sh`，可跳过编译步骤。

```bash
git clone <本仓库地址> && cd <仓库目录>

# 1. 准备固件（见上文"固件获取"），放到 firmware/ 目录
#    需要: fw_syn43711a0_sdio.bin, clm_syn43711a0.blob, nvram_ap6611s.txt

# 2. 编译叠加层（生成 overlay/*.dtbo）
bash build-overlay.sh

# 3. 一键部署（会备份原配置，可回滚）
sudo bash install.sh

# 4. 重启验证
sudo reboot
```

如果内核版本与本仓库已验证版本（`6.18.18.c963-trim`）不同，先执行：

```bash
# 编译适配当前内核的驱动模块
bash build-bcmdhd.sh
```

---

## 详细步骤

### 1. 准备固件

将以下文件放入仓库 `firmware/` 目录（获取方法见 1.1）：

```text
firmware/
├── fw_syn43711a0_sdio.bin
├── clm_syn43711a0.blob
├── nvram_ap6611s.txt
└── SYN43711A0.hcd   （可选）
```

### 1.1 固件获取（从官方系统/镜像提取）

**方式一：从正在运行的官方系统复制（最简单，推荐）**

如果你有官方 Orange Pi Ubuntu / Armbian 系统的设备或 SD 卡（板载 Wi-Fi 正常的那台），直接执行：

```bash
# 在官方系统里执行
mkdir -p /tmp/fw && cd /tmp/fw
cp /lib/firmware/fw_syn43711a0_sdio.bin /lib/firmware/clm_syn43711a0.blob /lib/firmware/nvram_ap6611s.txt ./
```

把 `/tmp/fw` 里的文件拷到飞牛机器上，放入本仓库 `firmware/` 目录即可（`SYN43711A0.hcd` 为蓝牙固件，可选）。

**方式二：从官方镜像中提取**

1. 到 [Orange Pi 官网](https://www.orangepi.org) 下载对应型号的官方 Ubuntu 镜像（只从官方下载页获取）；
2. 解压镜像并挂载其中的根文件系统分区（例如用 `losetup` + `mount`，或直接解压 .img 内的 rootfs）；
3. 搜索并复制以下文件：

```bash
# 挂载后（假设挂载点为 /mnt）
sudo find /mnt -name "fw_syn43711a0_sdio.bin" -o -name "clm_syn43711a0.blob" -o -name "nvram_ap6611s.txt"
```

找到后复制到本仓库 `firmware/` 目录。

> 若某些发行版把固件放在 `/usr/lib/firmware/` 或子目录（如 `brcm/`），用上面的 `find` 全盘搜索即可。

### 2. 编译叠加层

```bash
bash build-overlay.sh
```

脚本会检查 dtc 是否存在（不存在时提示安装：`sudo apt install -y device-tree-compiler`），编译后可用 `scripts/verify_dtb.py` 校验。

若飞牛 OTA 后 DTB 结构变化（phandle 变化），需要用设备当前 DTB 重新核对：

```bash
scp 设备:/boot/dtb/rockchip/rk3588-orangepi-5-ultra.dtb /tmp/current.dtb
python3 scripts/verify_dtb.py /tmp/current.dtb
```

对照输出中 `gpio2` 与 `pcfg-pull-none` 的 phandle，如有变化则修改 `overlay/rk3588-orangepi-5-ultra-wifi-overlay.dts` 中对应数值（`0x138`/`0x10a`）后重新编译。

### 3. 一键部署

```bash
sudo bash install.sh
```

脚本自动完成：

- 备份 `/boot/armbianEnv.txt`；
- 安装叠加层到 `/boot/dtb/rockchip/overlay/` 并设置 `overlays=orangepi-5-ultra-wifi`；
- 安装固件到 `/lib/firmware/`；
- 安装驱动模块到 `/lib/modules/<内核版本>/updates/dkms/`（同版本用预编译模块，不同版本先编译）；
- 写入 `/etc/modprobe.d/bcmdhd.conf` 和 `/etc/modules-load.d/bcmdhd.conf`（开机自动加载）；
- 立即加载并检查 `wlan0`。

### 4. 验证

```bash
# 重启后检查
cat /proc/device-tree/mmc@fe2d0000/status        # 应为 okay
ls /sys/bus/sdio/devices/                        # 应出现 mmc2:0001:1/2/3
lsmod | grep -E "bcmdhd|cfg80211"                # 应已加载
ip link show wlan0                               # 应存在
nmcli device wifi list | head                    # 应能扫描到网络

# 连接
nmcli device wifi connect "你的SSID" password "你的密码"
```

### 5. 连接问题修复（能扫描但不能连接）

**现象**：能扫描到周边热点，但连接时报：

```text
Error: Connection activation failed: The device could not be readied for configuration
```

**原因**：bcmdhd 驱动每次上电会自己生成并覆盖 MAC 地址（模块 OTP 为空时每次启动随机），而 NetworkManager 默认在扫描/连接时随机化 MAC，两者冲突导致设备反复"无法就绪"。

**修复（全局，一次配置永久生效）**：编辑 `/etc/NetworkManager/NetworkManager.conf`，加入：

```ini
[connection]
wifi.cloned-mac-address=preserve

[device]
wifi.scan-rand-mac-address=no
```

然后重启 NetworkManager：

```bash
sudo systemctl restart NetworkManager
```

> `preserve` 是全局默认值，之后新建的所有 Wi-Fi 连接都会自动跳过 MAC 修改。已存在的连接可执行：`nmcli connection modify "连接名" wifi.cloned-mac-address preserve`。
> 运行 `install.sh` 部署时会自动写入该配置，无需手动操作。

---

## 回滚

```bash
sudo bash install.sh --rollback
```

叠加层本身自带保护：应用失败时 U-Boot 自动恢复原 DTB，不影响开机。

---

## 内核 OTA 升级后的维护

飞牛 OTA 升级内核后，驱动模块需要按新内核重编：

```bash
# 新内核下重新编译并部署
bash build-bcmdhd.sh
sudo bash install.sh
```

若新内核 DTB 有变化，按上文"编译叠加层"一节核对 phandle。

---

## 常见问题

| 现象 | 处理 |
|---|---|
| `insmod` 报 Unknown symbol | 先 `modprobe cfg80211`；重启后 softdep 会自动处理 |
| wlan0 不出现但模块已加载 | `sudo dmesg | grep -i dhd` 查看固件路径是否报错 |
| 叠加层没生效 | `cat /proc/device-tree/mmc@fe2d0000/status`，disabled 说明 overlay 失败，按"编译叠加层"核对 phandle |
| 扫描不到网络 | `nmcli radio wifi` 应显示 enabled |
| 内核升级后 wlan0 消失 | 按"OTA 升级维护"重编驱动 |

## 已知问题

- MAC 地址每次开机随机生成（OTP 读取失败时的驱动行为），不影响使用；可后续用 NetworkManager 固定；
- "能扫描但不能连接"问题已通过关闭 NetworkManager 的 MAC 随机化解决（见上文"连接问题修复"）；若仍遇到连接异常，优先检查 MAC 相关设置；
- dmesg 中 P2P 初始化报错不影响 STA 连接；
- 蓝牙（UART7）未配置；SDIO 功能 3 已自动绑定内核 UART 驱动。

---

## 致谢与参考

- [ophub/fnnas](https://github.com/ophub/fnnas) —— 飞牛社区适配（Orange Pi 5 Ultra 支持由 [BrackRat](https://github.com/ophub/fnnas/pull/589) 提交）
- [armbian/bcmdhd-dkms](https://github.com/armbian/bcmdhd-dkms) —— bcmdhd 驱动源码
- [orangepi-xunlong/orangepi-build](https://github.com/orangepi-xunlong/orangepi-build) —— 官方构建系统（固件/设备树参考）

## License

脚本与文档：MIT。叠加层 DTS 遵循内核设备树惯例（GPL-2.0+ / MIT）。
固件为芯片厂商私有二进制，请自行获取并遵守其许可。
