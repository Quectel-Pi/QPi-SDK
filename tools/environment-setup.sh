#!/bin/bash

# Quectel M2 交叉编译环境
# 下载/提取资源在 prebuilds/，工具链入口在 toolchains/，源码在 kernel/。
TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$TOOLS_DIR/.." && pwd -P)"

_qpi_sysroot="$(realpath -m -- "${QPI_SYSROOT:-$ROOT_DIR/prebuilds/debian/sysroot}")" || { return 1 2>/dev/null || exit 1; }
for _qpi_path in "$ROOT_DIR/tools/sysroot" "$ROOT_DIR/prebuilds/sysroot" "$ROOT_DIR/prebuilds/debian-sysroot"; do
    _qpi_path="$(realpath -m -- "$_qpi_path")"
    if [[ "$_qpi_sysroot" == "$_qpi_path" || "$_qpi_sysroot" == "$_qpi_path/"* ]]; then
        echo "[ERROR] 旧 sysroot 入口已停用，请用 tools/migrate-sdk-layout.sh 检查并迁移到 prebuilds/debian/sysroot" >&2
        return 1 2>/dev/null || exit 1
    fi
done
for _qpi_path in "$ROOT_DIR" "$ROOT_DIR/prebuilds" "$ROOT_DIR/sources" "$ROOT_DIR/kernel" "$ROOT_DIR/tools" "$ROOT_DIR/toolchains" "$ROOT_DIR/build/m2-linux" \
                 "$ROOT_DIR/prebuilds/linux" "$ROOT_DIR/prebuilds/debian/base_image" "$ROOT_DIR/prebuilds/debian/downloads" "$ROOT_DIR/prebuilds/debian/backups"; do
    _qpi_path="$(realpath -m -- "$_qpi_path")"
    if [[ "$_qpi_sysroot" == / || "$_qpi_sysroot" == "$_qpi_path" || "$_qpi_path" == "$_qpi_sysroot/"* ||
                    ( "$_qpi_path" != "$ROOT_DIR" && "$_qpi_sysroot" == "$_qpi_path/"* &&
                        ! ( "$_qpi_path" == "$(realpath -m -- "$ROOT_DIR/prebuilds")" && "$_qpi_sysroot" == "$(realpath -m -- "$ROOT_DIR/prebuilds/debian/sysroot")" ) ) ]]; then
        echo "[ERROR] 拒绝使用仓库/原始资源/Linux 资源作为 Debian sysroot: $_qpi_sysroot" >&2
        return 1 2>/dev/null || exit 1
    fi
done
export QPI_SYSROOT="$_qpi_sysroot"
unset _qpi_sysroot _qpi_path
export SYSROOT="$QPI_SYSROOT"

# --- M2 Debian 应用工具链自动检测 (与 build.sh 一致) ---
# M2 Debian defconfig 使用 RK_DEBIAN_TRIXIE=y, rootfs.img 为 Debian trixie
# (glibc 2.41). 默认使用 rootfs 内 Debian GCC 14/binutils 2.44 的 qemu wrapper;
# 内核编译仍由 tools/build-kernel.sh 使用官方 Linaro 10.3 工具链。
ROOTFS_TOOLCHAIN="$ROOT_DIR/toolchains/m2-debian-rootfs-toolchain"
SDK_TOOLCHAIN="$ROOT_DIR/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu"
if [ -n "${QPI_CROSS_COMPILE:-}" ]; then
    export TOOLCHAIN=""
    export CROSS_COMPILE="$QPI_CROSS_COMPILE"
elif [ -x "$ROOTFS_TOOLCHAIN/bin/aarch64-linux-gnu-gcc" ]; then
    export TOOLCHAIN="$ROOTFS_TOOLCHAIN"
    export CROSS_COMPILE="aarch64-linux-gnu-"
elif command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
    export TOOLCHAIN=""
    export CROSS_COMPILE="aarch64-linux-gnu-"
elif [ -x "$SDK_TOOLCHAIN/bin/aarch64-none-linux-gnu-gcc" ]; then
    export TOOLCHAIN="$SDK_TOOLCHAIN"
    export CROSS_COMPILE="aarch64-none-linux-gnu-"
else
    echo "[environment-setup.sh] 警告: 未找到可用 aarch64 交叉编译器"
    export TOOLCHAIN=""
    export CROSS_COMPILE="aarch64-none-linux-gnu-"
fi

if [ -n "$TOOLCHAIN" ] && [ -d "$TOOLCHAIN/bin" ]; then
    case ":$PATH:" in
        *":$TOOLCHAIN/bin:"*) ;;
        *) export PATH="$TOOLCHAIN/bin:$PATH" ;;
    esac
fi

export CC="${CROSS_COMPILE}gcc"
export CXX="${CROSS_COMPILE}g++"
export CPP="${CROSS_COMPILE}cpp"
export AR="${CROSS_COMPILE}ar"
export AS="${CROSS_COMPILE}as"
export LD="${CROSS_COMPILE}ld"
export NM="${CROSS_COMPILE}nm"
export OBJCOPY="${CROSS_COMPILE}objcopy"
export OBJDUMP="${CROSS_COMPILE}objdump"
export RANLIB="${CROSS_COMPILE}ranlib"
export READELF="${CROSS_COMPILE}readelf"
export STRIP="${CROSS_COMPILE}strip"

export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/aarch64-linux-gnu/pkgconfig:$SYSROOT/usr/share/pkgconfig:$SYSROOT/usr/lib/pkgconfig"
export PKG_CONFIG_PATH="$PKG_CONFIG_LIBDIR"

export CFLAGS="--sysroot=$SYSROOT -I$SYSROOT/usr/include -I$SYSROOT/usr/include/aarch64-linux-gnu"
export CXXFLAGS="$CFLAGS"
export CPPFLAGS="--sysroot=$SYSROOT -I$SYSROOT/usr/include -I$SYSROOT/usr/include/aarch64-linux-gnu"
export LDFLAGS="--sysroot=$SYSROOT -B$SYSROOT/usr/lib/aarch64-linux-gnu -L$SYSROOT/usr/lib/aarch64-linux-gnu -L$SYSROOT/lib/aarch64-linux-gnu"

export CMAKE_TOOLCHAIN_FILE="$TOOLS_DIR/cmake/aarch64-m2-debian-toolchain.cmake"

alias m2-gcc='$CC --sysroot="$SYSROOT"'
alias m2-g++='$CXX --sysroot="$SYSROOT"'

echo "M2 Debian App SDK environment ready"
echo "  TOOLS_DIR=$TOOLS_DIR"
echo "  SYSROOT=$SYSROOT"
echo "  TOOLCHAIN=$TOOLCHAIN"
echo "  CC=$CC"
echo "  CMAKE_TOOLCHAIN_FILE=$CMAKE_TOOLCHAIN_FILE"
