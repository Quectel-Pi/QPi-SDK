#!/usr/bin/env bash
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_TOP="$(cd "$TOOLS_DIR/.." && pwd)"
PREBUILDS_DIR="$SDK_TOP/prebuilds/linux"
DEFAULT_ARCHIVE="$PREBUILDS_DIR/downloads/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz"
# Published application SDK; independent of the firmware download URL.
DEFAULT_URL="https://developer.quectel.com/doc/files/m2_buildroot_sdk.tar.gz"
DEFAULT_SHA256="adffdddf05d02aa178da37dbf4ff93a82eb266f522a50f5cdf74933340f70d2e"
SDK_URL="${QPI_M2_LINUX_SDK_URL:-$DEFAULT_URL}"
ARCHIVE="${1:-${QPI_M2_LINUX_SDK_ARCHIVE:-}}"
SDK_SHA256="${QPI_M2_LINUX_SDK_SHA256:-}"
DEST="$PREBUILDS_DIR/app-sdk"
STAGE=""
PARTIAL=""
cleanup() { [[ -z "$STAGE" ]] || rm -rf "$STAGE"; [[ -z "$PARTIAL" ]] || rm -f "$PARTIAL"; :; }
trap cleanup EXIT
fail() { echo "ERROR: $*" >&2; exit 1; }
[[ $# -le 1 ]] || fail "用法: $0 [工具链.tar.gz]"
[[ "$DEST" != *[[:space:]]* && "$DEST" != *[\|\&\\]* ]] || fail 'SDK 路径不能包含空白、|、& 或反斜线'
mkdir -p "$SDK_TOP/build/m2-linux" "$PREBUILDS_DIR/downloads"
command -v flock >/dev/null || { echo 'ERROR: 缺少 flock（util-linux）' >&2; exit 1; }
exec 9>"$SDK_TOP/build/m2-linux/.app-sdk.lock"
flock -n 9 || { echo 'ERROR: 已有应用 SDK 初始化任务运行' >&2; exit 1; }

if [[ -f "$DEST/environment-setup" && -f "$DEST/share/buildroot/toolchainfile.cmake" && -x "$DEST/bin/aarch64-buildroot-linux-gnu-gcc" ]]; then
    [[ -x "$DEST/relocate-sdk.sh" ]] || fail "SDK 缺少 relocate-sdk.sh: $DEST"
    "$DEST/relocate-sdk.sh"
    echo "M2-Linux SDK 已存在: $DEST"
    echo "如需使用其他 SDK，请设置 QPI_M2_LINUX_SDK。"
    exit 0
fi

if [[ -e "$DEST" || -L "$DEST" ]]; then
    echo "ERROR: 目标目录已存在但不完整，未覆盖: $DEST" >&2
    exit 1
fi

if [[ -z "$ARCHIVE" ]]; then
    if [[ -f "$DEFAULT_ARCHIVE" && -z "${QPI_M2_LINUX_SDK_URL:-}" ]]; then
        ARCHIVE="$DEFAULT_ARCHIVE"
        echo "[LOCAL] 使用旧名称的本地工具链包: $ARCHIVE"
    else
        ARCHIVE="$PREBUILDS_DIR/downloads/m2_buildroot_sdk.tar.gz"
        if [[ -z "$SDK_SHA256" ]]; then
            [[ "$SDK_URL" == "$DEFAULT_URL" ]] || fail '自定义下载地址必须同时设置 QPI_M2_LINUX_SDK_SHA256'
            SDK_SHA256="$DEFAULT_SHA256"
        fi
        if [[ ! -s "$ARCHIVE" ]]; then
            command -v curl >/dev/null || fail '下载需要 curl'
            PARTIAL="$ARCHIVE.part"
            echo "[DOWNLOAD] $SDK_URL"
            curl -fL --retry 3 --connect-timeout 20 -o "$PARTIAL" "$SDK_URL"
            [[ -s "$PARTIAL" ]] || fail '下载文件为空'
            actual_sha256="$(sha256sum "$PARTIAL" | awk '{print $1}')"
            [[ "${actual_sha256,,}" == "${SDK_SHA256,,}" ]] || fail "下载包 SHA256 不匹配: $actual_sha256"
            mv "$PARTIAL" "$ARCHIVE"
            PARTIAL=""
        else
            echo "[CACHE] 使用本地下载缓存: $ARCHIVE"
        fi
    fi
fi
[[ -f "$ARCHIVE" ]] || fail "找不到显式指定的工具链包: $ARCHIVE（不会回退下载）"
if [[ -n "$SDK_SHA256" ]]; then
    actual_sha256="$(sha256sum "$ARCHIVE" | awk '{print $1}')"
    [[ "${actual_sha256,,}" == "${SDK_SHA256,,}" ]] || fail "工具链包 SHA256 不匹配: $actual_sha256；请检查缓存或指定包"
    echo "[OK] SHA256: $actual_sha256"
else
    echo '[WARN] 本地工具链包未指定 SHA256，仅检查归档结构。' >&2
fi

if ! tar -tzf "$ARCHIVE" | grep '^aarch64-buildroot-linux-gnu_sdk-buildroot/environment-setup$' >/dev/null; then
    echo "ERROR: 归档中未找到预期的 Buildroot environment-setup" >&2
    exit 1
fi
tar -tzf "$ARCHIVE" | awk '
    $0 !~ /^aarch64-buildroot-linux-gnu_sdk-buildroot\// || $0 ~ /(^|\/)\.\.(\/|$)/ { bad=1 }
    END { exit bad }
' || fail '归档包含非预期根目录或不安全路径'

STAGE="$(mktemp -d "$PREBUILDS_DIR/.app-sdk.XXXXXX")"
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
STAGE=""

echo "[OK] M2-Linux 应用 SDK 已就绪: $DEST"
echo "使用: source tools/m2-linux-environment-setup.sh"