#!/usr/bin/env bash
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_TOP="$(cd "$TOOLS_DIR/.." && pwd)"
APP_DIR="${1:-}"
APP_OUTPUT_DIR="${QPI_M2_LINUX_APP_OUTPUT_DIR:-$SDK_TOP/build/m2-linux/app_demo}"

if [[ -z "$APP_DIR" ]]; then
    echo "用法: buildm2linuxapp <应用目录>" >&2
    exit 2
fi
if [[ ! -d "$APP_DIR" ]]; then
    echo "ERROR: 应用目录不存在: $APP_DIR" >&2
    exit 1
fi
APP_DIR="$(cd "$APP_DIR" && pwd)"
APP_NAME="$(basename "$APP_DIR")"
APP_BUILD_ROOT="$SDK_TOP/build/m2-linux/.app-build"
mkdir -p "$APP_OUTPUT_DIR" "$APP_BUILD_ROOT"

source "$TOOLS_DIR/m2-linux-environment-setup.sh"
APP_BUILD_KEY="${APP_NAME}-$(printf '%s\n' "$APP_DIR" "$QPI_M2_LINUX_SDK_ROOT" "$("$CC" -dumpfullversion)" | sha256sum | cut -c1-10)"
command -v flock >/dev/null || { echo 'ERROR: 缺少 flock（util-linux）' >&2; exit 1; }
exec 9>"$APP_BUILD_ROOT/.build.lock"
flock -n 9 || { echo 'ERROR: 已有 M2-Linux 应用构建任务运行' >&2; exit 1; }

if [[ -f "$APP_DIR/CMakeLists.txt" ]]; then
    if grep -q '{{PROJECT_NAME}}' "$APP_DIR/CMakeLists.txt"; then
        echo "ERROR: 检测到未替换模板占位符: $APP_DIR/CMakeLists.txt" >&2
        exit 1
    fi
    BUILD_DIR="$APP_BUILD_ROOT/$APP_BUILD_KEY"
    cmake -S "$APP_DIR" -B "$BUILD_DIR" \
        -DCMAKE_TOOLCHAIN_FILE="$CMAKE_TOOLCHAIN_FILE" \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_RUNTIME_OUTPUT_DIRECTORY="$APP_OUTPUT_DIR" \
        -DCMAKE_LIBRARY_OUTPUT_DIRECTORY="$APP_OUTPUT_DIR"
    cmake --build "$BUILD_DIR" --parallel "${QPI_BUILD_JOBS:-$(nproc)}"
    echo "[OK] M2-Linux 应用产物目录: $APP_OUTPUT_DIR"
elif [[ -f "$APP_DIR/Makefile" ]]; then
    if ! grep -Eq '^[[:space:]]*OUT_DIR[[:space:]]*[:?+]?=' "$APP_DIR/Makefile"; then
        echo "ERROR: 此 Makefile 未提供 OUT_DIR 变量；为避免覆盖 Debian 版产物，已停止。" >&2
        echo "请让目标文件输出到 \$(OUT_DIR)，并设置 OUT_DIR ?= . 作为默认值；或改用 CMake。" >&2
        exit 1
    fi
    mkdir -p "$APP_OUTPUT_DIR"
    make -C "$APP_DIR" -j"${QPI_BUILD_JOBS:-$(nproc)}" OUT_DIR="$APP_OUTPUT_DIR"
    echo "[OK] M2-Linux Makefile 产物目录: $APP_OUTPUT_DIR"
else
    echo "ERROR: 未找到 CMakeLists.txt 或 Makefile: $APP_DIR" >&2
    exit 1
fi

echo "[NOTE] M2-Linux/Buildroot 二进制不能与 M2-Debian 二进制混用。"