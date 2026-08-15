#!/usr/bin/env bash
#
# install.sh - Orange Pi 5 Ultra × 飞牛 OS: 启用板载 AP6611S Wi-Fi
#
# 用法:
#   sudo bash install.sh            部署（叠加层 + 固件 + 驱动 + 开机自启）
#   sudo bash install.sh --no-load  部署但不立即加载驱动
#   sudo bash install.sh --rollback 回滚
#
# 可覆盖的路径变量:
#   DTBO_SRC  叠加层 .dtbo 路径       (默认 overlay/rk3588-orangepi-5-ultra-wifi.dtbo)
#   FW_DIR    固件目录                (默认 ./firmware)
#   MOD_DIR   预编译驱动模块目录      (默认 ./modules)
#   SRC_DIR   bcmdhd 驱动源码目录     (默认 ./bcmdhd-src, 用于不同内核版本时编译)
#
set -euo pipefail

KVER="$(uname -r)"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DTBO_SRC="${DTBO_SRC:-$BASE_DIR/overlay/rk3588-orangepi-5-ultra-wifi.dtbo}"
FW_DIR="${FW_DIR:-$BASE_DIR/firmware}"
MOD_DIR="${MOD_DIR:-$BASE_DIR/modules}"
SRC_DIR="${SRC_DIR:-$BASE_DIR/bcmdhd-src}"

DO_LOAD=1
ROLLBACK=0
for arg in "$@"; do
    case "$arg" in
        --no-load) DO_LOAD=0 ;;
        --rollback) ROLLBACK=1 ;;
        -h|--help)
            sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) echo "未知参数: $arg (查看用法: bash $0 --help)"; exit 1 ;;
    esac
done

say()  { printf '\033[1;32m[INFO]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "请使用 root 运行: sudo bash $0"

OVERLAY_DIR="/boot/dtb/rockchip/overlay"
OVERLAY_NAME="rk3588-orangepi-5-ultra-wifi.dtbo"
MOD_INSTALL_DIR="/lib/modules/$KVER/updates/dkms"

# ---------------- 回滚 ----------------
if [ "$ROLLBACK" -eq 1 ]; then
    say "开始回滚 ..."
    rm -f "/etc/modules-load.d/bcmdhd.conf" "/etc/modprobe.d/bcmdhd.conf"
    rm -f "$MOD_INSTALL_DIR/bcmdhd_sdio.ko" "$MOD_INSTALL_DIR/dhd_static_buf_sdio.ko"
    rmmod bcmdhd_sdio 2>/dev/null || true
    rmmod dhd_static_buf_sdio 2>/dev/null || true
    if [ -f /boot/armbianEnv.txt.bak ]; then
        cp /boot/armbianEnv.txt.bak /boot/armbianEnv.txt
        say "已恢复 /boot/armbianEnv.txt 备份"
    else
        sed -i 's/^overlays=orangepi-5-ultra-wifi.*/overlays=/' /boot/armbianEnv.txt 2>/dev/null || true
    fi
    rm -f "$OVERLAY_DIR/$OVERLAY_NAME"
    say "回滚完成（重启后生效）。"
    exit 0
fi

# ---------------- 前置检查 ----------------
[ -f "$DTBO_SRC" ] || die "找不到叠加层文件: $DTBO_SRC （先执行 bash build-overlay.sh）"
for f in fw_syn43711a0_sdio.bin clm_syn43711a0.blob nvram_ap6611s.txt; do
    [ -f "$FW_DIR/$f" ] || die "缺少固件: $FW_DIR/$f （获取方法见 README）"
done

if ! mount | grep -q "on /boot "; then
    die "/boot 未挂载"
fi
if ! mount | grep "on /boot " | grep -q "rw"; then
    warn "/boot 当前只读，尝试重新挂载为 rw ..."
    mount -o remount,rw /boot
fi

# ---------------- 部署叠加层 ----------------
say "部署叠加层 ..."
[ -d "$OVERLAY_DIR" ] || mkdir -p "$OVERLAY_DIR"
[ -f /boot/armbianEnv.txt ] && cp /boot/armbianEnv.txt /boot/armbianEnv.txt.bak
install -o root -g root -m 644 "$DTBO_SRC" "$OVERLAY_DIR/$OVERLAY_NAME"
if grep -q "^overlays=" /boot/armbianEnv.txt; then
    sed -i "s/^overlays=.*/overlays=orangepi-5-ultra-wifi/" /boot/armbianEnv.txt
else
    echo "overlays=orangepi-5-ultra-wifi" >> /boot/armbianEnv.txt
fi
say "叠加层已安装并启用 (overlays=orangepi-5-ultra-wifi)"

# ---------------- 安装固件 ----------------
say "安装固件到 /lib/firmware/ ..."
install -o root -g root -m 644 "$FW_DIR/fw_syn43711a0_sdio.bin" "$FW_DIR/clm_syn43711a0.blob" /lib/firmware/
install -o root -g root -m 644 "$FW_DIR/nvram_ap6611s.txt" /lib/firmware/nvram_ap6611s.txt
[ -f "$FW_DIR/SYN43711A0.hcd" ] && install -o root -g root -m 644 "$FW_DIR/SYN43711A0.hcd" /lib/firmware/

# ---------------- 安装驱动模块 ----------------
mkdir -p "$MOD_INSTALL_DIR"
install_module() {
    local src="$1" dst="$2"
    if [ ! -f "$src" ]; then return 1; fi
    install -o root -g root -m 644 "$src" "$dst"
    return 0
}

if install_module "$MOD_DIR/bcmdhd_sdio.ko" "$MOD_INSTALL_DIR/bcmdhd_sdio.ko" && \
   install_module "$MOD_DIR/dhd_static_buf_sdio.ko" "$MOD_INSTALL_DIR/dhd_static_buf_sdio.ko"; then
    # 校验 vermagic 是否匹配当前内核
    if strings "$MOD_INSTALL_DIR/bcmdhd_sdio.ko" | grep -q "vermagic=$KVER"; then
        say "使用预编译模块（vermagic 匹配 $KVER）"
    else
        warn "预编译模块与当前内核 ($KVER) 不匹配，重新编译 ..."
        rm -f "$MOD_INSTALL_DIR/bcmdhd_sdio.ko" "$MOD_INSTALL_DIR/dhd_static_buf_sdio.ko"
        build_from_source=1
    fi
else
    warn "未找到预编译模块（$MOD_DIR/），尝试从源码编译 ..."
    build_from_source=1
fi

if [ "${build_from_source:-0}" -eq 1 ]; then
    [ -d /lib/modules/$KVER/build ] || die "缺少内核头文件 /lib/modules/$KVER/build，请先安装与内核匹配的 linux-headers"
    [ -f "$SRC_DIR/Makefile" ] || die "找不到驱动源码: $SRC_DIR/Makefile"
    say "编译 bcmdhd 模块（目标内核 $KVER）..."
    # 关键: 关闭 OOB 中断，使用 SDIO 带内中断
    sed -i 's/^CONFIG_BCMDHD_OOB := y/CONFIG_BCMDHD_OOB := n/' "$SRC_DIR/Makefile" || true
    make -C "/lib/modules/$KVER/build" M="$SRC_DIR" \
        CONFIG_BCMDHD_SDIO=y CONFIG_BCMDHD_PCIE= CONFIG_BCMDHD_USB= -j"$(nproc)"
    install -o root -g root -m 644 "$SRC_DIR/bcmdhd_sdio.ko" "$SRC_DIR/dhd_static_buf_sdio.ko" "$MOD_INSTALL_DIR/"
    say "驱动编译并安装完成"
fi

depmod -a || warn "depmod 有警告（通常无害）"

# ---------------- 开机自启配置 ----------------
say "写入开机自启配置 ..."
cat > /etc/modprobe.d/bcmdhd.conf <<'EOF'
options bcmdhd_sdio firmware_path=/lib/firmware/fw_syn43711a0_sdio.bin nvram_path=/lib/firmware/nvram_ap6611s.txt clm_path=/lib/firmware/clm_syn43711a0.blob
softdep bcmdhd_sdio pre: dhd_static_buf_sdio cfg80211
EOF
cat > /etc/modules-load.d/bcmdhd.conf <<'EOF'
dhd_static_buf_sdio
bcmdhd_sdio
EOF

# ---------------- 修复 NetworkManager MAC 随机化冲突 ----------------
# 现象: 能扫描到 Wi-Fi, 但连接时报 "The device could not be readied for configuration"
# 原因: bcmdhd 每次上电随机生成 MAC, 与 NM 的 MAC 随机化冲突
say "配置 NetworkManager 关闭 MAC 随机化（修复连接失败）..."
NM_CONF="/etc/NetworkManager/NetworkManager.conf"
if [ -f "$NM_CONF" ]; then
    cp "$NM_CONF" "${NM_CONF}.bak"
fi
if ! grep -q "wifi.cloned-mac-address=preserve" "$NM_CONF" 2>/dev/null; then
    cat >> "$NM_CONF" <<'EOF'

[connection]
wifi.cloned-mac-address=preserve

[device]
wifi.scan-rand-mac-address=no
EOF
fi
systemctl restart NetworkManager 2>/dev/null || service NetworkManager restart 2>/dev/null || true

# ---------------- 立即加载并验证 ----------------
if [ "$DO_LOAD" -eq 1 ]; then
    say "加载驱动 ..."
    rmmod bcmdhd_sdio 2>/dev/null || true
    rmmod dhd_static_buf_sdio 2>/dev/null || true
    modprobe cfg80211 2>/dev/null || true
    modprobe bcmdhd_sdio
    sleep 4
    if ip link show wlan0 >/dev/null 2>&1; then
        say "✅ wlan0 已创建"
    else
        warn "wlan0 未出现，请检查: sudo dmesg | grep -i dhd"
    fi
fi

say "部署完成。重启后自动生效：sudo reboot"
say "验证命令: cat /proc/device-tree/mmc@fe2d0000/status; ls /sys/bus/sdio/devices/; ip link show wlan0"
