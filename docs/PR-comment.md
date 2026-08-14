# 反馈文案（供 ophub/fnnas 仓库使用）

以下文案可直接粘贴到 [ophub/fnnas#589](https://github.com/ophub/fnnas/pull/589) 或置顶汇总 Issue 的评论区。

## 中文版

> 补充一个解决方案：Orange Pi 5 Ultra 板载 AP6611S（Synaptics SYN43711）Wi-Fi 在飞牛上已成功启用，重启自动加载，扫描/连接正常。
>
> **根因**（三条缺一不可）：
> 1. 飞牛运行 DTB 中 `mmc@fe2d0000`（SDIO 控制器）是 disabled，芯片未枚举；
> 2. 飞牛主线内核没有 bcmdhd 驱动（SYN43711 只有厂商/社区维护的 bcmdhd 能驱动）；
> 3. 系统缺少 SYN43711 固件（fw_syn43711a0_sdio.bin 等）。
>
> **解决方案**（不替换 DTB，安全可回退）：
> 1. **DTB 叠加层**：启用 `mmc@fe2d0000`（4-bit、SDIO 带内中断），pinctrl 用官方正确的 sdiom0，新增 `sdio-pwrseq`（GPIO2_C5、200ms）。叠加层应用失败时 U-Boot 自动恢复原 DTB，不会变砖；
> 2. **驱动**：用 armbian/bcmdhd-dkms 源码针对飞牛内核编译，关键配置 `CONFIG_BCMDHD_OOB := n`（用 SDIO 带内中断），模块安装到 `/lib/modules/<版本>/updates/dkms/`，通过 modprobe.d softdep 处理 cfg80211 依赖；
> 3. **固件**：`fw_syn43711a0_sdio.bin` + `clm_syn43711a0.blob` + `nvram_ap6611s.txt` 放入 `/lib/firmware/`。
>
> 完整脚本与说明已整理成公开仓库（见本评论附带的链接/仓库地址），实测内核 6.18.18.c963-trim，验证项：SDIO 枚举 mmc2:0001:1/2/3、wlan0 出现、`nmcli device wifi list` 可见周边网络、重启后自动加载。
>
> 注意事项：固件为厂商私有二进制，需从官方镜像/可用系统中提取；不同内核版本需要重编驱动模块（仓库内提供 build 脚本）。

## English version

> A working solution for the onboard AP6611S (Synaptics SYN43711) Wi-Fi on Orange Pi 5 Ultra with FnOS:
>
> **Root cause** (all three are required):
> 1. The SDIO controller (`mmc@fe2d0000`) is disabled in the FnOS DTB, so the chip is never enumerated;
> 2. The FnOS mainline kernel has no bcmdhd driver for SYN43711;
> 3. The SYN43711 firmware files are not shipped with the system.
>
> **Fix** (no DTB replacement, safe & reversible):
> 1. **DT overlay**: enable `mmc@fe2d0000` (4-bit, in-band SDIO IRQ), use the correct `sdiom0` pinctrl, add `sdio-pwrseq` (GPIO2_C5, 200 ms). U-Boot automatically restores the original DTB if the overlay fails to apply;
> 2. **Driver**: build bcmdhd from armbian/bcmdhd-dkms for the FnOS kernel with `CONFIG_BCMDHD_OOB := n` (in-band IRQ), install to `/lib/modules/<ver>/updates/dkms/`, handle the cfg80211 dependency via a modprobe.d softdep;
> 3. **Firmware**: put `fw_syn43711a0_sdio.bin`, `clm_syn43711a0.blob`, `nvram_ap6611s.txt` into `/lib/firmware/`.
>
> Tested on kernel 6.18.18.c963-trim: SDIO enumerates (mmc2:0001:1/2/3), wlan0 appears, scanning works, everything auto-loads after reboot. Scripts and full guide are published in the linked repository.
>
> Notes: the firmware blobs are proprietary — extract them from an official image or a working system; on kernel updates, rebuild the module (build script included).
