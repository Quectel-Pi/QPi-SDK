#!/usr/bin/env bash
# Fast M2-Linux firmware update based on downloaded partition images.
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_TOP="$(cd "$TOOLS_DIR/.." && pwd)"
BASE_DIR="${QPI_M2_LINUX_BASE_FIRMWARE:-$SDK_TOP/prebuilds/m2-linux-350V01-base}"
OUTPUT_DIR="${QPI_M2_LINUX_ARTIFACT_DIR:-$SDK_TOP/build/m2-linux/firmware}"
OVERLAY_DIR="${QPI_M2_LINUX_OVERLAY_DIR:-$SDK_TOP/overlay/overlay-linux}"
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
ACTION="${1:-all}"

required_files=(parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img)

fail() { echo "ERROR: $*" >&2; exit 1; }
run_e2fsck() {
    LD_LIBRARY_PATH="$HOST_TOOLS_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$E2FSCK_BIN" "$@"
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
    local missing=0 f
    [[ "$(realpath -m "$BASE_DIR")" == "$SDK_TOP/prebuilds/"* ]] || fail 'Linux 基线目录必须在本仓库 prebuilds/ 内'
    [[ "$(realpath -m "$BASE_DIR")" != "$SDK_TOP/prebuilds/base_image"* ]] || fail 'Linux 流程不能使用 Debian 的 base_image 基线'
    for f in "${required_files[@]}"; do
        [[ -s "$BASE_DIR/$f" ]] || { missing=1; break; }
    done
    if (( missing )); then
        echo "[INFO] 本地分区基线不完整，尝试按配置下载固件包"
        QPI_M2_LINUX_BASE_FIRMWARE="$BASE_DIR" bash "$TOOLS_DIR/fetch-m2-linux-firmware-base.sh"
    fi
    [[ -d "$BASE_DIR" ]] || fail "M2-Linux 分区基线目录不存在: $BASE_DIR"
    for f in "${required_files[@]}"; do
        [[ -s "$BASE_DIR/$f" ]] || fail "基线文件缺失或为空: $BASE_DIR/$f"
    done
    if [[ -n "$BOOT_IMAGE_OVERRIDE" ]]; then
        [[ -s "$BOOT_IMAGE_OVERRIDE" ]] || fail "指定的 M2-Linux boot.img 不存在或为空: $BOOT_IMAGE_OVERRIDE"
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
    select_compatible_e2fsck
    mkdir -p "$OVERLAY_DIR"
}

check_path_syntax() {
    local p="$1"
    [[ -n "$p" && "$p" != "/" ]] || fail "拒绝空路径或根目录路径"
    [[ "$p" != *..* ]] || fail "路径不能包含 ..: $p"
    [[ "$p" != *'"'* && "$p" != *'\'* ]] || fail "路径不能包含双引号或反斜线: $p"
    [[ "$p" != *$'\n'* && "$p" != *$'\r'* ]] || fail "路径不能包含换行符"
}

debugfs_has_path() {
    local output
    output="$(debugfs -R "stat \"$1\"" "$ROOTFS_IMG" 2>&1 || true)"
    [[ "$output" == *"Inode:"* ]]
}

resolve_image_dir() {
    local path="$1" depth="${2:-0}" part prefix="" output link rest
    (( depth < 40 )) || fail "rootfs 目录符号链接循环: $path"
    local -a parts
    IFS=/ read -r -a parts <<< "$path"
    for part in "${parts[@]}"; do
        [[ -n "$part" ]] || continue
        prefix="$prefix/$part"
        output="$(debugfs -R "stat \"$prefix\"" "$ROOTFS_IMG" 2>&1)"
        if [[ "$output" == *'Type: symlink'* ]]; then
            link="$(sed -n 's/^Fast link dest: "\(.*\)"$/\1/p' <<< "$output")"
            [[ -n "$link" ]] || link="$(debugfs -R "cat \"$prefix\"" "$ROOTFS_IMG" 2>/dev/null)"
            [[ -n "$link" ]] || fail "无法解析 rootfs 目录链接: $prefix"
            rest="${path#"$prefix"}"
            [[ "$link" == /* ]] || link="$(dirname "$prefix")/$link"
            # Lexical normalization only: never follow a host symlink.
            resolve_image_dir "$(realpath -ms "$link$rest")" "$((depth + 1))"
            return
        fi
    done
    printf '%s\n' "${prefix:-/}"
}

ensure_dir() {
    local image_path="$1" source_path="${2:-}" mode="0755" output created=0
    [[ "$image_path" != / ]] || return 0
    image_path="$(resolve_image_dir "$image_path")"
    check_path_syntax "$image_path"
    if [[ -n "$source_path" ]]; then mode="$(stat -c '%a' "$source_path")"; fi
    if ! debugfs_has_path "$image_path"; then
        local parent="$(dirname "$image_path")"
        if [[ "$parent" != "/" && "$parent" != "." ]]; then ensure_dir "$parent"; fi
        output="$(debugfs -w -R "mkdir \"$image_path\"" "$ROOTFS_IMG" 2>&1 || true)"
        created=1
    fi
    # A trailing slash follows a directory symlink inside the image (e.g.
    # /lib -> usr/lib). It never resolves against the host filesystem.
    output="$(debugfs -R "stat \"$image_path/\"" "$ROOTFS_IMG" 2>&1)"
    [[ "$output" == *'Type: directory'* ]] || fail "rootfs 路径不是目录: $image_path"
    if (( created )) && [[ -n "$source_path" ]]; then
        printf -v mode '0%o' "$((040000 | 8#$mode))"
        debugfs -w -R "sif \"$image_path\" mode $mode" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
    fi
}

apply_overlay() {
    local rel target source mode output link_target
    [[ -d "$OVERLAY_DIR" ]] || return 0

    while IFS= read -r -d '' source; do
        rel="${source#"$OVERLAY_DIR"/}"
        [[ "$rel" == "REMOVE.txt" || "$rel" == "README.md" ]] && continue
        target="/$rel"
        check_path_syntax "$target"
        check_path_syntax "$source"
        ensure_dir "$target" "$source"
    done < <(find "$OVERLAY_DIR" -mindepth 1 -type d -print0 | sort -z)

    while IFS= read -r -d '' source; do
        rel="${source#"$OVERLAY_DIR"/}"
        [[ "$rel" == "REMOVE.txt" || "$rel" == "README.md" ]] && continue
        target="/$rel"
        check_path_syntax "$target"
        check_path_syntax "$source"
        ensure_dir "$(dirname "$target")"
        target="$(resolve_image_dir "$(dirname "$target")")/$(basename "$target")"
        target="${target/#\/\//\/}"
        if debugfs_has_path "$target"; then
            output="$(debugfs -w -R "rm \"$target\"" "$ROOTFS_IMG" 2>&1 || true)"
            [[ "$output" != *"is a directory"* ]] || fail "overlay 文件目标是目录: $target"
        fi
        if [[ -L "$source" ]]; then
            link_target="$(readlink "$source")"
            [[ "$link_target" != *'"'* && "$link_target" != *'\'* && "$link_target" != *$'\n'* && "$link_target" != *$'\r'* ]] || fail "不支持包含引号/反斜线/换行的符号链接目标: $rel"
            output="$(debugfs -w -R "symlink \"$target\" \"$link_target\"" "$ROOTFS_IMG" 2>&1 || true)"
            debugfs_has_path "$target" || fail "无法创建 rootfs 符号链接: $target ($output)"
        else
            output="$(debugfs -w -R "write \"$source\" \"$target\"" "$ROOTFS_IMG" 2>&1 || true)"
            [[ "$output" == *"Allocated inode:"* ]] || fail "写入 rootfs 失败: $rel ($output)"
            mode="$(stat -c '%a' "$source")"
            printf -v mode '0%o' "$((0100000 | 8#$mode))"
            debugfs -w -R "sif \"$target\" mode $mode" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
            debugfs -w -R "sif \"$target\" uid 0" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
            debugfs -w -R "sif \"$target\" gid 0" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
        fi
        echo "[ADD/REPLACE] /$rel"
    done < <(find "$OVERLAY_DIR" -mindepth 1 \( -type f -o -type l \) -print0 | sort -z)
}

apply_deletions() {
    [[ -f "$REMOVE_LIST" ]] || return 0
    local path output
    while IFS= read -r path || [[ -n "$path" ]]; do
        path="${path%%#*}"
        path="${path#"${path%%[![:space:]]*}"}"
        path="${path%"${path##*[![:space:]]}"}"
        [[ -z "$path" ]] && continue
        [[ "$path" == /* ]] || fail "REMOVE.txt 每项必须是 rootfs 绝对路径: $path"
        check_path_syntax "$path"
        path="$(resolve_image_dir "$(dirname "$path")")/$(basename "$path")"
        path="${path/#\/\//\/}"
        output="$(debugfs -w -R "rm \"$path\"" "$ROOTFS_IMG" 2>&1 || true)"
        if [[ "$output" == *"is a directory"* ]]; then
            output="$(debugfs -w -R "rmdir \"$path\"" "$ROOTFS_IMG" 2>&1 || true)"
        fi
        if [[ "$output" == *"File not found"* ]]; then
            echo "[SKIP] 基线中不存在，忽略删除项: $path"
        elif debugfs_has_path "$path"; then
            fail "删除失败: $path ($output)"
        else
            echo "[REMOVE] $path"
        fi
    done < "$REMOVE_LIST"
}

build_from_base() {
    local out_parent tmp_dir f rc tag base_partition_sha256 overlay_hash previous_dir log_file
    out_parent="$(dirname "$OUTPUT_DIR")"
    mkdir -p "$out_parent"
    command -v flock >/dev/null || fail '缺少 flock（util-linux）'
    exec 8>"$SDK_TOP/build/m2-linux/.firmware.lock"
    flock -n 8 || fail '已有 M2-Linux 固件打包任务运行'
    [[ ! -L "$OUTPUT_DIR" ]] || fail '固件输出目录不能是符号链接'
    [[ "$(realpath -m "$OUTPUT_DIR")" != "$(realpath -m "$BASE_DIR")" ]] || fail "输出目录不能覆盖 350V01 基线目录"
    [[ "$(realpath -m "$OUTPUT_DIR")" == "$(realpath -m "$SDK_TOP/build/m2-linux/firmware")" ]] || fail "M2-Linux 快速固件输出必须使用统一目录 build/m2-linux/firmware: $OUTPUT_DIR"
    check_inputs
    tmp_dir="$(mktemp -d "$out_parent/.m2-linux-build.XXXXXX")"
    trap 'rm -rf "${tmp_dir:-}"' EXIT

    echo "[1/5] 复制下载固件分区到临时工作目录（不改动基线）"
    for f in "${required_files[@]}"; do
        cp -a --reflink=auto "$BASE_DIR/$f" "$tmp_dir/$f"
    done
    if [[ -n "$BOOT_IMAGE_OVERRIDE" ]]; then
        cp -fL "$BOOT_IMAGE_OVERRIDE" "$tmp_dir/boot.img"
        echo "[INFO] 使用增量编译的新 boot.img: $BOOT_IMAGE_OVERRIDE"
    fi
    [[ -f "$BASE_DIR/fw.roc" ]] && cp -a --reflink=auto "$BASE_DIR/fw.roc" "$tmp_dir/fw.roc"

    cat > "$tmp_dir/package-file" <<'EOF'
package-file    package-file
parameter    parameter.txt
bootloader    MiniLoaderAll.bin
uboot    uboot.img
misc    misc.img
boot    boot.img
recovery    recovery.img
rootfs    rootfs.img
oem    oem.img
userdata    userdata.img
EOF

    ROOTFS_IMG="$tmp_dir/rootfs.img"
    echo "[2/5] 将 $OVERLAY_DIR 和 $REMOVE_LIST 应用到基线 rootfs"
    if [[ -n "${QPI_M2_LINUX_MODULE_OVERLAY:-}" ]]; then
        [[ -d "$QPI_M2_LINUX_MODULE_OVERLAY/lib/modules" ]] || fail '配套模块覆盖目录无效'
        ( OVERLAY_DIR="$QPI_M2_LINUX_MODULE_OVERLAY"; apply_overlay )
    fi
    apply_overlay
    apply_deletions
    mkdir -p "$out_parent/logs"
    log_file="$(mktemp "$out_parent/logs/e2fsck.XXXXXX.log")"
    rc=0
    run_e2fsck -f -y "$ROOTFS_IMG" > "$log_file" 2>&1 || rc=$?
    (( rc < 4 )) || fail "定制 rootfs 文件系统检查失败（rc=$rc），日志保留于 $log_file"

    echo "[3/5] 用 afptool 重新生成分区包"
    (cd "$tmp_dir" && "$PACK_TOOL_DIR/afptool" -pack ./ update.raw.img)
    [[ -s "$tmp_dir/update.raw.img" ]] || fail 'afptool 未生成有效的 update.raw.img'
    tag="RK$(dd if="$tmp_dir/MiniLoaderAll.bin" bs=1 count=4 skip=21 status=none | rev)"
    echo "[4/5] 用 rkImageMaker 生成新的 update.img ($tag)"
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

    echo "[5/5] 安装新固件目录: $OUTPUT_DIR"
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
    prepare|check)
        check_inputs
        if [[ ! -f "$OVERLAY_DIR/README.md" ]]; then
            cat > "$OVERLAY_DIR/README.md" <<'EOF'
# M2-Linux 固件分区包快速增量定制

- 目录结构对应 rootfs 根目录。放入普通文件或符号链接，`buildm2linux all` 会将其新增/覆盖进下载基线的 rootfs。
- `REMOVE.txt` 每行写一个 rootfs 绝对路径（例如 `/usr/share/example/old.dat`）；`#` 开头或尾随注释会忽略。只能删除文件或空目录。
- 此快速流程保留下载基线的 kernel/boot、U-Boot、recovery 和软件包版本；不适用于内核、驱动模块、Buildroot 包或 ABI 变更。
- 基线目录只读保留；下载包无需包含 update.img，构建时会重新生成。所有新分区镜像和 update.img 平铺输出到 `build/m2-linux/firmware/`。
EOF
        fi
        touch "$REMOVE_LIST"
        echo "[OK] M2-Linux 分区基线、调试/打包工具和独立 overlay 目录已就绪。"
        echo "基线: $BASE_DIR"
        echo "添加/替换文件: $OVERLAY_DIR/（目录层级对应 rootfs 路径）"
        echo "删除文件: $REMOVE_LIST（每行一个 rootfs 绝对路径）"
        echo "输出: $OUTPUT_DIR/"
        ;;
    status)
        printf 'Base firmware: %s\nOverlay: %s\nRemove list: %s\nOutput: %s\n' \
            "$BASE_DIR" "$OVERLAY_DIR" "$REMOVE_LIST" "$OUTPUT_DIR"
        if [[ -s "$OUTPUT_DIR/update.img" ]]; then
            echo 'Custom firmware: present'
            grep -E '^(BASE_PARTITIONS_SHA256|OVERLAY_CONTENT_SHA256|BUILD_TIME_UTC)=' "$OUTPUT_DIR/BUILD-INFO.txt" 2>/dev/null || true
        else
            echo 'Custom firmware: not built'
        fi
        ;;
    all) build_from_base ;;
    *)
        echo "用法: $0 prepare|check|all" >&2
        exit 2
        ;;
esac
