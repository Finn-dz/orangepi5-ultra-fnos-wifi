#!/usr/bin/env bash
#
# build-bcmdhd.sh - 为当前内核编译 bcmdhd 驱动模块
#
# 用法:
#   bash build-bcmdhd.sh                 # 使用默认源码目录 ./bcmdhd-src，输出到 ./modules
#   bash build-bcmdhd.sh <源码目录> <输出目录>
#
# 源码默认从 armbian/bcmdhd-dkms 克隆；也可手动放置到 ./bcmdhd-src
#
set -euo pipefail

KVER="$(uname -r)"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="${1:-$BASE_DIR/bcmdhd-src}"
OUT="${2:-$BASE_DIR/modules}"

say()  { printf '\033[1;32m[INFO]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

[ -d "/lib/modules/$KVER/build" ] || die "缺少内核头文件 /lib/modules/$KVER/build（请先安装与内核匹配的 linux-headers）"

if [ ! -f "$SRC/Makefile" ]; then
    say "未找到驱动源码，尝试克隆 armbian/bcmdhd-dkms ..."
    command -v git >/dev/null || die "缺少 git，请先安装或手动放置源码到 $SRC"
    mkdir -p "$(dirname "$SRC")"
    git clone --depth 1 https://github.com/armbian/bcmdhd-dkms.git /tmp/bcmdhd-dkms
    cp -r /tmp/bcmdhd-dkms/src "$SRC"
fi

say "编译 bcmdhd 模块（内核 $KVER）..."

# 关键: 关闭 OOB 中断，使用 SDIO 带内中断（飞牛 DTB 无 OOB GPIO）
sed -i 's/^CONFIG_BCMDHD_OOB := y/CONFIG_BCMDHD_OOB := n/' "$SRC/Makefile" || true

make -C "/lib/modules/$KVER/build" M="$(cd "$SRC" && pwd)" \
    CONFIG_BCMDHD_SDIO=y CONFIG_BCMDHD_PCIE= CONFIG_BCMDHD_USB= -j"$(nproc)"

mkdir -p "$OUT"
cp "$SRC/bcmdhd_sdio.ko" "$SRC/dhd_static_buf_sdio.ko" "$OUT/"
say "✅ 编译完成: $OUT/"
say "下一步: sudo bash install.sh"
