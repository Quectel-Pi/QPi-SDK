#!/usr/bin/env bash
# Fast M2-Linux firmware update based on downloaded partition images.
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_TOP="$(cd "$TOOLS_DIR/.." && pwd)"
BASE_DIR="${QPI_M2_LINUX_BASE_FIRMWARE:-$SDK_TOP/prebuilds/linux/firmware-base}"
OUTPUT_DIR="${QPI_M2_LINUX_ARTIFACT_DIR:-$SDK_TOP/build/m2-linux/firmware}"
OVERLAY_DIR="${QPI_M2_LINUX_OVERLAY_DIR:-$SDK_TOP/overlay/overlay-linux}"
OVERLAY_DIR="$(realpath -m "$OVERLAY_DIR")"
REMOVE_LIST="${QPI_M2_LINUX_REMOVE_LIST:-$OVERLAY_DIR/REMOVE.txt}"
PACK_TOOL_DIR="$TOOLS_DIR/pack_tools"
HOST_TOOLS_DIR="$TOOLS_DIR/m2-linux-host-tools"
export LC_ALL=C
# Older shells may retain the automatic default from before the host tools
# moved out of prebuilds/. Migrate only that known obsolete default; do not
# silently ignore an invalid user-specified custom tool.
if [[ "${QPI_M2_LINUX_E2FSCK:-}" == "$SDK_TOP/prebuilds/m2-linux-host-tools/bin/e2fsck" && ! -x "$QPI_M2_LINUX_E2FSCK" ]]; then
    echo "[WARN] 检测到旧 e2fsck 默认路径，自动使用 $HOST_TOOLS_DIR/bin/e2fsck" >&2
    unset QPI_M2_LINUX_E2FSCK
fi
if [[ -n "${QPI_M2_LINUX_E2FSCK:-}" ]]; then
    E2FSCK_BIN="$QPI_M2_LINUX_E2FSCK"
elif [[ -x "$HOST_TOOLS_DIR/bin/e2fsck" ]]; then
    E2FSCK_BIN="$HOST_TOOLS_DIR/bin/e2fsck"
else
    E2FSCK_BIN="$(command -v e2fsck || true)"
fi
BOOT_IMAGE_OVERRIDE="${QPI_M2_LINUX_BOOT_IMAGE:-}"
ACTION="${1:-rootfs}"
PARAMETER_CMDLINE_NORMALIZED=0

required_files=(parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img)

fail() { echo "ERROR: $*" >&2; exit 1; }
source "$TOOLS_DIR/rootfs-overlay.sh"
ROOTFS_OVERLAY_PROFILE=linux
run_e2fsck() {
    LD_LIBRARY_PATH="$HOST_TOOLS_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$E2FSCK_BIN" "$@"
}

run_resize2fs() {
    local resize2fs_bin="${QPI_M2_LINUX_RESIZE2FS:-$HOST_TOOLS_DIR/bin/resize2fs}"
    [[ -x "$resize2fs_bin" ]] || fail "resize2fs 不存在或不可执行: $resize2fs_bin"
    LD_LIBRARY_PATH="$HOST_TOOLS_DIR/lib-resize2fs:$HOST_TOOLS_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
        "$resize2fs_bin" "$@"
}

rootfs_partition_bytes() {
    local entry sectors bytes expected_bytes=$((1536 * 1024 * 1024))
    entry="$(tr '\n' ' ' < "$BASE_DIR/parameter.txt" | grep -oE '0x[[:xdigit:]]+@[^,]*\(rootfs\)' | head -n 1)"
    [[ -n "$entry" ]] || fail '分区表中找不到 rootfs 分区容量'
    sectors="${entry%%@*}"
    sectors="${sectors#0x}"
    bytes="$((16#$sectors * 512))"
    [[ "$bytes" -eq "$expected_bytes" ]] || fail "厂商 rootfs 分区为 ${bytes} 字节，与 M2 Buildroot 固定目标 1536 MiB 不一致；需同步核对分区表和 rootfs 容量策略后再构建"
    printf '%s\n' "$bytes"
}

normalize_parameter_for_pack() {
    local parameter_file="$1" line first_cmdline='' cmdline_count=0 tmp_file
    while IFS= read -r line; do
        [[ "$line" == CMDLINE:* ]] || continue
        if (( cmdline_count == 0 )); then
            first_cmdline="$line"
        elif [[ "$line" != "$first_cmdline" ]]; then
            fail 'parameter.txt 含有多条不同的 CMDLINE 分区表，拒绝猜测并打包'
        fi
        ((cmdline_count += 1))
    done < "$parameter_file"
    (( cmdline_count <= 1 )) && return 0

    tmp_file="${parameter_file}.normalized"
    awk '!/^CMDLINE:/ || !seen++' "$parameter_file" > "$tmp_file"
    mv "$tmp_file" "$parameter_file"
    PARAMETER_CMDLINE_NORMALIZED=1
    echo '[WARN] 临时打包副本中的重复 CMDLINE 分区表已去重；本地基线保持不变。'
}

resize_rootfs_to_partition() {
    local image_bytes="$1" log_file="$2" current_bytes target_blocks rc=0 checked_blocks
    current_bytes="$(stat -c '%s' "$ROOTFS_IMG")"
    (( image_bytes > 0 && image_bytes % 4096 == 0 )) || fail "rootfs 分区大小不是有效的 4 KiB 对齐容量: $image_bytes"
    (( current_bytes <= image_bytes )) || fail "基线 rootfs 文件大于 rootfs 分区: image=$current_bytes partition=$image_bytes"
    target_blocks=$((image_bytes / 4096))

    echo "[2/7] 将临时 rootfs 文件系统扩至分区容量 ${image_bytes} 字节"
    truncate -s "$image_bytes" "$ROOTFS_IMG"
    run_resize2fs "$ROOTFS_IMG" > "$log_file" 2>&1 || { cat "$log_file" >&2; fail 'resize2fs 扩容失败'; }

    echo "[3/7] 对扩容后的 rootfs 做只读一致性检查"
    rc=0
    run_e2fsck -fn "$ROOTFS_IMG" > "$log_file.e2fsck" 2>&1 || rc=$?
    (( rc < 4 )) || { cat "$log_file.e2fsck" >&2; fail "扩容后的 rootfs 检查失败（rc=$rc）"; }
    checked_blocks="$(sed -n 's/.* [0-9][0-9]*\/\([0-9][0-9]*\) blocks$/\1/p' "$log_file.e2fsck" | tail -n 1)"
    [[ "$checked_blocks" == "$target_blocks" ]] || fail "rootfs 文件系统容量校验不符: blocks=${checked_blocks:-unknown} expected=$target_blocks"
    [[ "$(stat -c '%s' "$ROOTFS_IMG")" == "$image_bytes" ]] || fail 'rootfs.img 文件长度与 rootfs 分区容量不一致'
}

select_compatible_e2fsck() {
    [[ -n "$E2FSCK_BIN" && -x "$E2FSCK_BIN" ]] || fail "e2fsck 不存在或不可执行: ${E2FSCK_BIN:-<未找到>}"
    local rc=0 output
    output="$(run_e2fsck -fn "$BASE_DIR/rootfs.img" 2>&1)" || rc=$?
    if (( rc < 4 )); then
        return 0
    fi
    printf '%s\n' "$output" >&2
    fail "基线 ext4 检查失败（rc=$rc）：请检查镜像完整性和 e2fsprogs 特性支持。可设置 QPI_M2_LINUX_E2FSCK 指向兼容版本。"
}

base_partition_hash() {
    local f
    (
        cd "$BASE_DIR"
        for f in "${required_files[@]}"; do sha256sum "$f"; done
    ) | sha256sum | awk '{print $1}'
}

check_inputs() {
    local missing=0 f base_path
    base_path="$(realpath -m "$BASE_DIR")"
    [[ "$base_path" == "$SDK_TOP/prebuilds/"* ]] || fail 'Linux 基线目录必须在本仓库 prebuilds/ 内'
    case "$base_path" in
        "$SDK_TOP/prebuilds/debian"|"$SDK_TOP/prebuilds/debian/"*|"$SDK_TOP/prebuilds/base_image"*|"$SDK_TOP/prebuilds/debian-sysroot"*|"$SDK_TOP/prebuilds/sysroot"*|"$SDK_TOP/prebuilds/downloads"*|"$SDK_TOP/prebuilds/linux/downloads"*|"$SDK_TOP/prebuilds/linux/app-sdk"*|"$SDK_TOP/prebuilds/m2-linux-sdk"*)
            fail 'Linux 流程不能使用 Debian 资源、应用 SDK 或下载缓存作为基线' ;;
        "$SDK_TOP/prebuilds/linux") fail 'Linux 基线目录不能覆盖系统资源根目录' ;;
    esac
    for f in "${required_files[@]}"; do
        [[ ! -L "$BASE_DIR/$f" ]] || fail "基线输入不能是符号链接: $BASE_DIR/$f"
        [[ -f "$BASE_DIR/$f" && -s "$BASE_DIR/$f" ]] || missing=1
    done
    [[ ! -L "$BASE_DIR/fw.roc" ]] || fail "基线输入不能是符号链接: $BASE_DIR/fw.roc"
    if [[ -e "$BASE_DIR/fw.roc" ]]; then
        [[ -f "$BASE_DIR/fw.roc" ]] || fail 'fw.roc 必须是普通文件'
    fi
    if (( missing )); then
        echo "[INFO] 本地 M2-Linux 分区基线不存在或不完整，尝试下载厂商固件包: $BASE_DIR"
        QPI_M2_LINUX_BASE_FIRMWARE="$BASE_DIR" bash "$TOOLS_DIR/fetch-m2-linux-firmware-base.sh"
    else
        echo "[INFO] 使用现有本地 M2-Linux 分区基线，不联网下载: $BASE_DIR"
    fi
    [[ -d "$BASE_DIR" ]] || fail "M2-Linux 分区基线目录不存在: $BASE_DIR"
    for f in "${required_files[@]}"; do
        [[ -f "$BASE_DIR/$f" && -s "$BASE_DIR/$f" && ! -L "$BASE_DIR/$f" ]] || fail "基线文件缺失/为空/不是普通文件: $BASE_DIR/$f"
    done
    [[ ! -L "$BASE_DIR/fw.roc" ]] || fail "基线输入不能是符号链接: $BASE_DIR/fw.roc"
    if [[ -e "$BASE_DIR/fw.roc" ]]; then
        [[ -f "$BASE_DIR/fw.roc" ]] || fail 'fw.roc 必须是普通文件'
    fi
    if [[ -n "$BOOT_IMAGE_OVERRIDE" ]]; then
        [[ -f "$BOOT_IMAGE_OVERRIDE" && -s "$BOOT_IMAGE_OVERRIDE" && ! -L "$BOOT_IMAGE_OVERRIDE" ]] || fail "指定的 M2-Linux boot.img 缺失/为空/不是普通文件: $BOOT_IMAGE_OVERRIDE"
    fi
    if [[ -n "${QPI_M2_LINUX_DTB:-}" ]]; then
        local binding uboot_strings
        uboot_strings="$(strings "$BASE_DIR/uboot.img")"
        for binding in waveshare,m2-auto-panel waveshare,m2-auto-backlight; do
            if grep -aq "$binding" "$QPI_M2_LINUX_DTB" && ! grep -Fq "$binding" <<< "$uboot_strings"; then
                fail "基线 U-Boot 不支持新设备树的 $binding，请提供配套基线"
            fi
        done
    fi
    [[ "$(file -b "$BASE_DIR/rootfs.img")" == *ext4* ]] || fail "基线 rootfs.img 不是 ext4 文件系统"
    [[ -x "$PACK_TOOL_DIR/afptool" && -x "$PACK_TOOL_DIR/rkImageMaker" ]] || fail "缺少可执行的 afptool/rkImageMaker: $PACK_TOOL_DIR"
    command -v debugfs >/dev/null 2>&1 || fail "缺少 debugfs（e2fsprogs）"
    [[ -x "$HOST_TOOLS_DIR/bin/resize2fs" ]] || fail "缺少兼容 ext4 特性的 resize2fs: $HOST_TOOLS_DIR/bin/resize2fs"
    select_compatible_e2fsck
    mkdir -p "$OVERLAY_DIR"
}

build_from_base() {
    local out_parent tmp_dir f rc tag base_partition_sha256 overlay_hash previous_dir log_file rootfs_bytes
    out_parent="$(dirname "$OUTPUT_DIR")"
    [[ ! -L "$OUTPUT_DIR" ]] || fail '固件输出目录不能是符号链接'
    [[ "$(realpath -m "$OUTPUT_DIR")" != "$(realpath -m "$BASE_DIR")" ]] || fail "输出目录不能覆盖 350V01 基线目录"
    [[ "$(realpath -m "$OUTPUT_DIR")" == "$(realpath -m "$SDK_TOP/build/m2-linux/firmware")" ]] || fail "M2-Linux 快速固件输出必须使用统一目录 build/m2-linux/firmware: $OUTPUT_DIR"
    mkdir -p "$out_parent"
    command -v flock >/dev/null || fail '缺少 flock（util-linux）'
    [[ ! -L "$out_parent/.firmware.lock" ]] || fail '固件锁文件不能是符号链接'
    exec 8>"$out_parent/.firmware.lock"
    flock -n 8 || fail '已有 M2-Linux 固件打包任务运行'
    check_inputs
    tmp_dir="$(mktemp -d "$out_parent/.m2-linux-build.XXXXXX")"
    trap 'rm -rf "${tmp_dir:-}"' EXIT

    echo "[1/7] 复制下载固件分区到临时工作目录（不改动基线）"
    for f in "${required_files[@]}"; do
        cp -fL --reflink=auto "$BASE_DIR/$f" "$tmp_dir/$f"
    done
    normalize_parameter_for_pack "$tmp_dir/parameter.txt"
    if [[ -n "$BOOT_IMAGE_OVERRIDE" ]]; then
        cp -fL "$BOOT_IMAGE_OVERRIDE" "$tmp_dir/boot.img"
        echo "[INFO] 使用增量编译的新 boot.img: $BOOT_IMAGE_OVERRIDE"
    fi
    # Match the vendor baseline extractor: an empty optional fw.roc is omitted.
    [[ -s "$BASE_DIR/fw.roc" ]] && cp -fL --reflink=auto "$BASE_DIR/fw.roc" "$tmp_dir/fw.roc"

    bash "$SDK_TOP/tools/gen-package-file.sh" --dir "$tmp_dir" --print > "$tmp_dir/package-file"

    ROOTFS_IMG="$tmp_dir/rootfs.img"
    mkdir -p "$out_parent/logs"
    log_file="$(mktemp "$out_parent/logs/e2fsck.XXXXXX.log")"
    rc=0
    run_e2fsck -f -y "$ROOTFS_IMG" > "$log_file" 2>&1 || rc=$?
    (( rc < 4 )) || fail "临时基线 rootfs 检查失败（rc=$rc），日志保留于 $log_file"
    rootfs_bytes="$(rootfs_partition_bytes)"
    resize_rootfs_to_partition "$rootfs_bytes" "$out_parent/logs/rootfs-resize.$$.log"
    echo "[4/7] 将 $OVERLAY_DIR 和 $REMOVE_LIST 应用到扩容后的临时 rootfs"
    if [[ -n "${QPI_M2_LINUX_MODULE_OVERLAY:-}" ]]; then
        [[ -d "$QPI_M2_LINUX_MODULE_OVERLAY/lib/modules" ]] || fail '配套模块覆盖目录无效'
        ( OVERLAY_DIR="$QPI_M2_LINUX_MODULE_OVERLAY"; write_overlay )
    fi
    write_overlay
    apply_deletions
    rc=0
    run_e2fsck -f -y "$ROOTFS_IMG" > "$log_file" 2>&1 || rc=$?
    (( rc < 4 )) || fail "定制 rootfs 文件系统检查失败（rc=$rc），日志保留于 $log_file"

    echo "[5/7] 用 afptool 重新生成分区包"
    (cd "$tmp_dir" && "$PACK_TOOL_DIR/afptool" -pack ./ update.raw.img)
    [[ -s "$tmp_dir/update.raw.img" ]] || fail 'afptool 未生成有效的 update.raw.img'
    tag="RK$(dd if="$tmp_dir/MiniLoaderAll.bin" bs=1 count=4 skip=21 status=none | rev)"
    echo "[6/7] 用 rkImageMaker 生成新的 update.img ($tag)"
    (cd "$tmp_dir" && "$PACK_TOOL_DIR/rkImageMaker" "-$tag" MiniLoaderAll.bin update.raw.img update.img -os_type:androidos)
    [[ -s "$tmp_dir/update.img" ]] || fail "rkImageMaker 未生成 update.img"
    rm -f "$tmp_dir/update.raw.img"

    base_partition_sha256="$(base_partition_hash)"
    overlay_hash="$(tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --format=gnu \
        --exclude=./README.md --exclude=./REMOVE.txt -C "$OVERLAY_DIR" -cf - . | sha256sum | awk '{print $1}')"
    [[ ! -f "$BASE_DIR/SOURCE-INFO.txt" ]] || cp "$BASE_DIR/SOURCE-INFO.txt" "$tmp_dir/BASE-SOURCE-INFO.txt"
    {
        printf 'PROFILE=M2-Linux-350V01-base-overlay\n'
        printf 'BASE_FIRMWARE=%s\n' "$BASE_DIR"
        printf 'BASE_PARTITIONS_SHA256=%s\n' "$base_partition_sha256"
        if [[ -f "$BASE_DIR/SOURCE-INFO.txt" ]]; then
            printf 'BASE_SOURCE_INFO=BASE-SOURCE-INFO.txt\n'
        fi
        printf 'OVERLAY_DIR=%s\n' "$OVERLAY_DIR"
        printf 'OVERLAY_CONTENT_SHA256=%s\n' "$overlay_hash"
        printf 'ROOTFS_IMAGE_BYTES=%s\n' "$(stat -c '%s' "$tmp_dir/rootfs.img")"
        printf 'ROOTFS_PARTITION_BYTES=%s\n' "$rootfs_bytes"
        printf 'ROOTFS_BLOCKS=%s\n' "$((rootfs_bytes / 4096))"
        printf 'PARAMETER_CMDLINE_NORMALIZED=%s\n' "$PARAMETER_CMDLINE_NORMALIZED"
        printf 'REMOVE_LIST=%s\n' "$REMOVE_LIST"
        [[ ! -f "$REMOVE_LIST" ]] || printf 'REMOVE_LIST_SHA256=%s\n' "$(sha256sum "$REMOVE_LIST" | awk '{print $1}')"
        if [[ -n "$BOOT_IMAGE_OVERRIDE" ]]; then
            printf 'BOOT_IMAGE=%s\n' "$BOOT_IMAGE_OVERRIDE"
            printf 'BOOT_IMAGE_SHA256=%s\n' "$(sha256sum "$tmp_dir/boot.img" | awk '{print $1}')"
        else
            printf 'BOOT_IMAGE=350V01 baseline\n'
        fi
        printf 'BUILD_TIME_UTC=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf 'MODULE_OVERLAY=%s\n' "${QPI_M2_LINUX_MODULE_OVERLAY:-none; baseline modules retained}"
        printf 'NOTE=Bootloader and Buildroot user-space packages are reused from the baseline.\n'
    } > "$tmp_dir/BUILD-INFO.txt"
    (
        cd "$tmp_dir"
        find . -maxdepth 1 -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 -r sha256sum > SHA256SUMS
    )

    echo "[7/7] 安装新固件目录: $OUTPUT_DIR"
    previous_dir="${tmp_dir}.previous"
    [[ ! -e "$OUTPUT_DIR" ]] || mv "$OUTPUT_DIR" "$previous_dir"
    if ! mv "$tmp_dir" "$OUTPUT_DIR"; then
        [[ ! -e "$previous_dir" ]] || mv "$previous_dir" "$OUTPUT_DIR"
        fail '安装新固件失败，已尝试恢复上一版固件'
    fi
    tmp_dir=""
    trap - EXIT
    rm -rf "$previous_dir"
    echo "[OK] 新固件已生成: $OUTPUT_DIR/update.img"
    echo "     下载/解压后的输入分区未修改；分区镜像、来源信息、BUILD-INFO.txt 和 SHA256SUMS 均在该目录。"
    echo "     如需使用本仓库内核编译新的 boot 镜像并打包，请运行 buildm2linux。"
}

case "$ACTION" in
    rootfs) build_from_base ;;
    *)
        echo "用法: $0 rootfs" >&2
        exit 2
        ;;
esac
