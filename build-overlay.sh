#!/usr/bin/env bash
#
# build-overlay.sh - 编译 DTB 叠加层（需要 dtc）
#
# 用法:
#   bash build-overlay.sh
#
set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DTS="${DTS:-$BASE_DIR/overlay/rk3588-orangepi-5-ultra-wifi-overlay.dts}"
OUT="${OUT:-$BASE_DIR/overlay/rk3588-orangepi-5-ultra-wifi.dtbo}"

say()  { printf '\033[1;32m[INFO]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

[ -f "$DTS" ] || die "找不到叠加层源码: $DTS"

if ! command -v dtc >/dev/null 2>&1; then
    die "缺少 dtc，请先安装: sudo apt install -y device-tree-compiler"
fi

dtc -@ -I dts -O dtb -o "$OUT" "$DTS"
say "✅ 叠加层已生成: $OUT"

# 可选: 用设备当前 DTB 做本地预演（需要 fdtoverlay 与 BASE_DTB 环境变量）
if [ -n "${BASE_DTB:-}" ]; then
    if command -v fdtoverlay >/dev/null 2>&1; then
        fdtoverlay -i "$BASE_DTB" -o /tmp/test-apply.dtb "$OUT"
        say "✅ 本地预演成功（叠加层可正常应用到 BASE_DTB）: /tmp/test-apply.dtb"
        [ -f "$BASE_DIR/scripts/verify_dtb.py" ] && \
            python3 "$BASE_DIR/scripts/verify_dtb.py" /tmp/test-apply.dtb | head -12
    else
        warn "未找到 fdtoverlay，跳过本地预演（可安装 device-tree-compiler 获得）"
    fi
else
    say "提示: 设置 BASE_DTB=设备当前DTB 可做本地预演，例如:"
    say "      BASE_DTB=/boot/dtb/rockchip/rk3588-orangepi-5-ultra.dtb bash build-overlay.sh"
fi
