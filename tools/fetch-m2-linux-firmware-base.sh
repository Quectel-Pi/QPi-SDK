#!/usr/bin/env bash
# Download and unpack the M2-Linux firmware package into a partition-image base.
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_TOP="$(cd "$TOOLS_DIR/.." && pwd)"
PREBUILTS_DIR="$SDK_TOP/prebuilds/linux"
BASE_DIR="${QPI_M2_LINUX_BASE_FIRMWARE:-$PREBUILTS_DIR/firmware-base}"
DOWNLOAD_DIR="$PREBUILTS_DIR/downloads/firmware"

# Defaults to the vendor's M2-Linux archive; override through
# QPI_M2_LINUX_BASE_URL when using a mirror or another release.
FIRMWARE_URL="${QPI_M2_LINUX_BASE_URL:-https://developer.quectel.com/doc/files/m2-linux-base-img.zip}"
# Optional SHA256 for the downloaded archive; leave empty if the vendor does
# not publish a checksum.
FIRMWARE_SHA256="${QPI_M2_LINUX_BASE_SHA256:-}"

required_files=(parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img)
FORCE_REFRESH=0

case "${1:-}" in
    "") ;;
    --refresh) FORCE_REFRESH=1 ;;
    *) echo "用法: $0 [--refresh]" >&2; exit 2 ;;
esac

fail() { echo "ERROR: $*" >&2; exit 1; }
export LC_ALL=C
base_path="$(realpath -m "$BASE_DIR")"
[[ "$base_path" == "$SDK_TOP/prebuilds/"* ]] || fail 'Linux 基线目录必须在本仓库 prebuilds/ 内'
case "$base_path" in
    "$SDK_TOP/prebuilds/debian"|"$SDK_TOP/prebuilds/debian/"*|"$SDK_TOP/prebuilds/base_image"*|"$SDK_TOP/prebuilds/debian-sysroot"*|"$SDK_TOP/prebuilds/sysroot"*|"$SDK_TOP/prebuilds/downloads"*|"$PREBUILTS_DIR/downloads"*|"$PREBUILTS_DIR/app-sdk"*|"$SDK_TOP/prebuilds/m2-linux-sdk"*)
        fail 'Linux 基线目录不能覆盖 Debian 资源、应用 SDK 或下载缓存' ;;
    "$PREBUILTS_DIR") fail 'Linux 基线目录不能覆盖系统资源根目录' ;;
esac
[[ ! -L "$BASE_DIR" ]] || fail '基线目录不能是符号链接'
mkdir -p "$SDK_TOP/build/m2-linux"
command -v flock >/dev/null || fail '缺少 flock（util-linux）'
exec 7>"$SDK_TOP/build/m2-linux/.fetch.lock"
flock -n 7 || fail '已有 M2-Linux 基线下载任务运行'

base_is_ready() {
    local f
    [[ -d "$BASE_DIR" ]] || return 1
    for f in "${required_files[@]}"; do
        [[ -s "$BASE_DIR/$f" ]] || return 1
    done
}

[[ -n "$FIRMWARE_URL" ]] || fail "固件下载地址尚未配置。请设置 QPI_M2_LINUX_BASE_URL。"
command -v curl >/dev/null 2>&1 || fail "缺少 curl"
mkdir -p "$DOWNLOAD_DIR" "$(dirname "$BASE_DIR")"

url_path="${FIRMWARE_URL%%\?*}"
archive_name="$(basename "$url_path")"
[[ -n "$archive_name" && "$archive_name" != "." && "$archive_name" != "/" ]] || archive_name="m2-linux-350V01-firmware.zip"
archive="$DOWNLOAD_DIR/$archive_name"
partial="$archive.part"
headers="$(mktemp "$DOWNLOAD_DIR/.headers.XXXXXX")"
cleanup_headers() { rm -f "$headers"; }
trap cleanup_headers EXIT

remote_etag=""
remote_last_modified=""
remote_content_length=""
if (( ! FORCE_REFRESH )); then
    if curl -fsSLI --max-time 30 --dump-header "$headers" -o /dev/null "$FIRMWARE_URL"; then
        remote_etag="$(awk 'tolower($0) ~ /^etag:/ { sub(/^[^:]*:[[:space:]]*/, ""); gsub(/\r/, ""); value=$0 } END { print value }' "$headers")"
        remote_last_modified="$(awk 'tolower($0) ~ /^last-modified:/ { sub(/^[^:]*:[[:space:]]*/, ""); gsub(/\r/, ""); value=$0 } END { print value }' "$headers")"
        remote_content_length="$(awk 'tolower($0) ~ /^content-length:/ { sub(/^[^:]*:[[:space:]]*/, ""); gsub(/\r/, ""); value=$0 } END { print value }' "$headers")"
    else
        echo "[WARN] 厂商链接不支持 HEAD/版本检查，将重新下载归档以确保使用最新内容。" >&2
    fi
fi

if (( ! FORCE_REFRESH )) && base_is_ready && [[ -f "$BASE_DIR/SOURCE-INFO.txt" ]]; then
    old_etag="$(sed -n 's/^REMOTE_ETAG=//p' "$BASE_DIR/SOURCE-INFO.txt" | tail -n 1)"
    old_last_modified="$(sed -n 's/^REMOTE_LAST_MODIFIED=//p' "$BASE_DIR/SOURCE-INFO.txt" | tail -n 1)"
    old_content_length="$(sed -n 's/^REMOTE_CONTENT_LENGTH=//p' "$BASE_DIR/SOURCE-INFO.txt" | tail -n 1)"
    same_remote=0
    if [[ -n "$remote_etag" && "$remote_etag" == "$old_etag" ]]; then
        same_remote=1
    elif [[ -z "$remote_etag" && -n "$remote_last_modified" && -n "$remote_content_length" \
        && "$remote_last_modified" == "$old_last_modified" && "$remote_content_length" == "$old_content_length" ]]; then
        same_remote=1
    fi
    if (( same_remote )); then
        echo "[OK] 厂商固件基线未更新，继续使用已校验分区: $BASE_DIR"
        exit 0
    fi
fi

echo "[1/3] 下载 M2-Linux 固件包: $FIRMWARE_URL"
(( ! FORCE_REFRESH )) || echo "[REFRESH] 忽略已有基线和归档缓存，强制下载。"
curl -fL --retry 3 --retry-delay 2 -o "$partial" "$FIRMWARE_URL"
[[ -s "$partial" ]] || fail "下载文件为空"
if [[ -n "$FIRMWARE_SHA256" ]]; then
    actual_sha256="$(sha256sum "$partial" | awk '{print $1}')"
    [[ "${actual_sha256,,}" == "${FIRMWARE_SHA256,,}" ]] || fail "固件包 SHA256 不匹配: expected=$FIRMWARE_SHA256 actual=$actual_sha256"
fi
mv -f "$partial" "$archive"

extract_dir="$(mktemp -d "$DOWNLOAD_DIR/.extract.XXXXXX")"
stage_dir="$(mktemp -d "$(dirname "$BASE_DIR")/.m2-linux-base.XXXXXX")"
cleanup() { rm -rf "${extract_dir:-}" "${stage_dir:-}" "${partial:-}"; rm -f "${headers:-}"; }
trap cleanup EXIT

echo "[2/3] 解压固件包并定位 rootfs.img"
case "$archive" in
    *.zip)
        command -v unzip >/dev/null 2>&1 || command -v 7z >/dev/null 2>&1 || fail "解压 ZIP 需要 unzip 或 7z"
        if command -v unzip >/dev/null 2>&1; then
            unzip -tq "$archive" >/dev/null || fail "ZIP 完整性检查失败"
            unzip -q "$archive" -d "$extract_dir"
        else
            7z t "$archive" >/dev/null || fail "压缩包完整性检查失败"
            7z x -y -o"$extract_dir" "$archive" >/dev/null
        fi
        ;;
    *.tar|*.tar.gz|*.tgz|*.tar.xz|*.txz|*.tar.bz2|*.tbz2)
        tar -tf "$archive" >/dev/null || fail "TAR 完整性检查失败"
        tar -xf "$archive" -C "$extract_dir"
        ;;
    *.7z)
        command -v 7z >/dev/null 2>&1 || fail "解压 .7z 需要 7z"
        7z t "$archive" >/dev/null || fail "7z 完整性检查失败"
        7z x -y -o"$extract_dir" "$archive" >/dev/null
        ;;
    *) fail "不支持的固件包格式: $archive_name（支持 zip/tar/tar.gz/tar.xz/tar.bz2/7z）" ;;
esac

rootfs_path="$(find "$extract_dir" -maxdepth 6 -type f -name rootfs.img -print -quit)"
[[ -n "$rootfs_path" ]] || fail "压缩包内未找到 rootfs.img"
source_dir="$(dirname "$rootfs_path")"
for f in "${required_files[@]}"; do
    [[ -s "$source_dir/$f" ]] || fail "固件包缺少必要分区文件: $f（应与 rootfs.img 位于同一目录）"
    cp -a "$source_dir/$f" "$stage_dir/$f"
done
[[ ! -s "$source_dir/fw.roc" ]] || cp -a "$source_dir/fw.roc" "$stage_dir/fw.roc"

cat > "$stage_dir/SOURCE-INFO.txt" <<EOF
PROFILE=M2-Linux-350V01-download
ARCHIVE=$archive_name
ARCHIVE_SHA256=$(sha256sum "$archive" | awk '{print $1}')
DOWNLOADED_AT_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)
REMOTE_ETAG=$remote_etag
REMOTE_LAST_MODIFIED=$remote_last_modified
REMOTE_CONTENT_LENGTH=$remote_content_length
NOTE=The source package contains partition images, not update.img. update.img is generated by buildm2linux.
EOF

echo "[3/3] 安装固件分区文件: $BASE_DIR"
old_dir=""
if [[ -e "$BASE_DIR" ]]; then
    old_dir="${BASE_DIR}.previous.$(date +%Y%m%d%H%M%S).$$"
    mv "$BASE_DIR" "$old_dir"
fi
if ! mv "$stage_dir" "$BASE_DIR"; then
    [[ -z "$old_dir" ]] || mv "$old_dir" "$BASE_DIR"
    fail '安装基线失败，已尝试恢复原目录'
fi
stage_dir=""
echo "[OK] 固件基线已准备: $BASE_DIR"
echo "     update.img 不要求出现在下载包中；构建时会根据分区镜像重新生成。"
echo "     ETag: ${remote_etag:-<未提供>}；Last-Modified: ${remote_last_modified:-<未提供>}"
[[ -z "$old_dir" ]] || echo "     原不完整目录已保留: $old_dir"
