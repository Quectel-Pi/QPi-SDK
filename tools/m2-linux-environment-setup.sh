#!/usr/bin/env bash

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "请在当前 Bash 中 source 此脚本：source tools/m2-linux-environment-setup.sh" >&2
    exit 1
fi

_qpi_m2_linux_fail() {
    echo "[M2-Linux SDK] ERROR: $*" >&2
    return 1
}

_QPI_M2_LINUX_TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_QPI_M2_LINUX_TOP="$(cd "$_QPI_M2_LINUX_TOOLS_DIR/.." && pwd)"

if [[ -n "${QPI_M2_LINUX_SDK:-}" ]]; then
    _QPI_M2_LINUX_ROOT="$QPI_M2_LINUX_SDK"
else
    _QPI_M2_LINUX_ROOT="$_QPI_M2_LINUX_TOP/prebuilds/linux/app-sdk"
fi

if [[ -f "$_QPI_M2_LINUX_ROOT/host/environment-setup" ]]; then
    _QPI_M2_LINUX_ROOT="$_QPI_M2_LINUX_ROOT/host"
fi
_QPI_M2_LINUX_ROOT="$(realpath -m "$_QPI_M2_LINUX_ROOT")"

if [[ ! -f "$_QPI_M2_LINUX_ROOT/environment-setup" ]]; then
    echo "[M2-Linux SDK] ERROR: 找不到应用二进制工具链: $_QPI_M2_LINUX_ROOT" >&2
    echo "先运行 bash tools/setup-m2-linux-sdk.sh，或设置 QPI_M2_LINUX_SDK 指向 SDK 根目录。" >&2
    return 1
fi

if [[ ! -f "$_QPI_M2_LINUX_ROOT/share/buildroot/toolchainfile.cmake" ]]; then
    _qpi_m2_linux_fail "SDK 缺少 share/buildroot/toolchainfile.cmake: $_QPI_M2_LINUX_ROOT" || return 1
    return 1
fi

# Buildroot must not inherit Debian's compiler, include or CMake search paths.
unset CC CXX CPP LD AR AS NM STRIP OBJCOPY OBJDUMP READELF RANLIB
unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS SYSROOT STAGING_DIR
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH
unset CMAKE_PREFIX_PATH CMAKE_FIND_ROOT_PATH CMAKE_SYSROOT
unset PKG_CONFIG PKG_CONFIG_SYSROOT_DIR PKG_CONFIG_LIBDIR PKG_CONFIG_PATH
if ! source "$_QPI_M2_LINUX_ROOT/environment-setup"; then
    _qpi_m2_linux_fail "加载 Buildroot 环境失败" || return 1
    return 1
fi

export QPI_M2_LINUX_SDK_ROOT="$_QPI_M2_LINUX_ROOT"
export QPI_M2_LINUX_PROFILE="buildroot"
export SYSROOT="$STAGING_DIR"
export CMAKE_TOOLCHAIN_FILE="$_QPI_M2_LINUX_ROOT/share/buildroot/toolchainfile.cmake"
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export PKG_CONFIG_PATH=""

echo "[M2-Linux SDK] Buildroot 应用环境已加载"
echo "  SDK=$QPI_M2_LINUX_SDK_ROOT"
echo "  SYSROOT=$SYSROOT"
echo "  CC=$CC"
echo "  CMAKE_TOOLCHAIN_FILE=$CMAKE_TOOLCHAIN_FILE"

unset _QPI_M2_LINUX_TOOLS_DIR _QPI_M2_LINUX_TOP _QPI_M2_LINUX_ROOT