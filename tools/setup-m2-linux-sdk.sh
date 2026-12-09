#!/usr/bin/env bash
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_TOP="$(cd "$TOOLS_DIR/.." && pwd)"
DEFAULT_ARCHIVE="$TOOLS_DIR/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz"
ARCHIVE="${1:-${QPI_M2_LINUX_SDK_ARCHIVE:-$DEFAULT_ARCHIVE}}"
DEST="$SDK_TOP/tools/m2-linux-sdk"
mkdir -p "$SDK_TOP/build/m2-linux"
command -v flock >/dev/null || { echo 'ERROR: 缺少 flock（util-linux）' >&2; exit 1; }
exec 9>"$SDK_TOP/build/m2-linux/.app-sdk.lock"
flock -n 9 || { echo 'ERROR: 已有应用 SDK 初始化任务运行' >&2; exit 1; }

if [[ -f "$DEST/environment-setup" && -f "$DEST/share/buildroot/toolchainfile.cmake" && -x "$DEST/bin/aarch64-buildroot-linux-gnu-gcc" ]]; then
    echo "M2-Linux SDK 已存在: $DEST"
    echo "如需使用其他 SDK，请设置 QPI_M2_LINUX_SDK。"
    exit 0
fi

if [[ ! -f "$ARCHIVE" ]]; then
    echo "ERROR: 找不到 M2-Linux 应用二进制工具链包: $ARCHIVE" >&2
    echo "请先把工具链包放到 tools/，或用参数/ QPI_M2_LINUX_SDK_ARCHIVE 显式指定归档路径。" >&2
    echo "用法: $0 [/path/to/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz]" >&2
    exit 1
fi

if [[ -e "$DEST" || -L "$DEST" ]]; then
    echo "ERROR: 目标目录已存在但不完整，未覆盖: $DEST" >&2
    exit 1
fi

if ! tar -tzf "$ARCHIVE" | grep '^aarch64-buildroot-linux-gnu_sdk-buildroot/environment-setup$' >/dev/null; then
    echo "ERROR: 归档中未找到预期的 Buildroot environment-setup" >&2
    exit 1
fi

STAGE="$(mktemp -d "$TOOLS_DIR/.m2-linux-sdk.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
echo "解压 M2-Linux SDK 到: $DEST"
tar --no-same-owner -xzf "$ARCHIVE" --strip-components=1 -C "$STAGE"

if [[ ! -x "$STAGE/relocate-sdk.sh" ]]; then
    echo "ERROR: SDK 中缺少 relocate-sdk.sh" >&2
    exit 1
fi
# relocate-sdk supports a future final path without moving the directory.
"$STAGE/relocate-sdk.sh" "$DEST"

if [[ ! -f "$STAGE/environment-setup" || ! -f "$STAGE/share/buildroot/toolchainfile.cmake" || ! -x "$STAGE/bin/aarch64-buildroot-linux-gnu-gcc" ]]; then
    echo "ERROR: 解压后的 SDK 文件不完整" >&2
    exit 1
fi
mv "$STAGE" "$DEST"
trap - EXIT

echo "[OK] M2-Linux 应用 SDK 已就绪: $DEST"
echo "使用: source tools/m2-linux-environment-setup.sh"