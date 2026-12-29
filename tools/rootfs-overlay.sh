#!/usr/bin/env bash
# Shared ext4 overlay operations. Callers provide ROOTFS_IMG, OVERLAY_DIR,
# REMOVE_LIST and fail().
export LC_ALL=C

check_path_syntax() {
    local p="$1"
    [[ -n "$p" && "$p" != "/" ]] || fail "拒绝空路径或根目录路径"
    [[ "$p" != *..* ]] || fail "路径不能包含 ..: $p"
    [[ "$p" != *'"'* && "$p" != *'\'* ]] || fail "路径不能包含双引号或反斜线: $p"
    [[ "$p" != *$'\n'* && "$p" != *$'\r'* ]] || fail "路径不能包含换行符"
}

debugfs_has_path() {
    local output
    output="$(debugfs -R "stat \"$1\"" "$ROOTFS_IMG" 2>&1)" || fail "读取 rootfs 路径失败: $1 ($output)"
    [[ "$output" == *$'\n'Inode:\ * ]] && return 0
    [[ "$output" == *"File not found"* ]] || fail "无法判断 rootfs 路径是否存在: $1 ($output)"
    return 1
}

resolve_image_dir() {
    local path="$1" depth="${2:-0}" part prefix="${3:-}" candidate output link
    (( depth < 40 )) || fail "rootfs 目录符号链接循环: $path"
    while [[ -n "$path" ]]; do
        part="${path%%/*}"
        if [[ "$path" == */* ]]; then path="${path#*/}"; else path=""; fi
        case "$part" in
            ""|.) continue ;;
            ..) prefix="${prefix%/*}"; continue ;;
        esac
        candidate="$prefix/$part"
        check_path_syntax "$candidate"
        output="$(debugfs -R "stat \"$candidate\"" "$ROOTFS_IMG" 2>&1)" ||
            fail "读取 rootfs 目录失败: $candidate ($output)"
        if [[ "$output" == *'Type: symlink'* ]]; then
            link="$(sed -n 's/^Fast link dest: "\(.*\)"$/\1/p' <<< "$output")"
            [[ -n "$link" ]] || link="$(debugfs -R "cat \"$candidate\"" "$ROOTFS_IMG" 2>/dev/null)"
            [[ -n "$link" ]] || fail "无法解析 rootfs 目录链接: $candidate"
            [[ "$link" != /* ]] || prefix=""
            resolve_image_dir "$link/$path" "$((depth + 1))" "$prefix"
            return
        fi
        [[ "$output" == *'Type: directory'* || "$output" == *'File not found'* ]] ||
            fail "rootfs 路径不是目录: $candidate ($output)"
        prefix="$candidate"
    done
    printf '%s\n' "${prefix:-/}"
}

verify_image_mode() {
    local path="$1" expected="$2" output actual
    output="$(debugfs -R "stat \"$path\"" "$ROOTFS_IMG" 2>&1)"
    actual="$(sed -n 's/.*Mode:[[:space:]]*\([0-7]*\).*/\1/p' <<< "$output" | head -n 1)"
    [[ -n "$actual" ]] && (( (8#$actual & 07777) == (8#$expected & 07777) )) ||
        fail "rootfs 权限回读不符: $path ($output)"
}

ensure_dir() {
    local image_path="$1" source_path="${2:-}" mode="0755" output created=0
    [[ "$image_path" != / ]] || return 0
    image_path="$(resolve_image_dir "$image_path")"
    [[ "$image_path" != / ]] || return 0
    check_path_syntax "$image_path"
    if [[ -n "$source_path" ]]; then mode="$(stat -c '%a' "$source_path")"; fi
    if ! debugfs_has_path "$image_path"; then
        local parent
        parent="$(dirname "$image_path")"
        if [[ "$parent" != "/" && "$parent" != "." ]]; then ensure_dir "$parent"; fi
        output="$(debugfs -w -R "mkdir \"$image_path\"" "$ROOTFS_IMG" 2>&1)" ||
            fail "创建 rootfs 目录失败: $image_path ($output)"
        created=1
    fi
    output="$(debugfs -R "stat \"$image_path/\"" "$ROOTFS_IMG" 2>&1)"
    [[ "$output" == *'Type: directory'* ]] || fail "rootfs 路径不是目录: $image_path ($output)"
    if (( created )) && [[ -n "$source_path" ]]; then
        printf -v mode '0%o' "$((040000 | 8#$mode))"
        debugfs -w -R "sif \"$image_path\" mode $mode" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
        verify_image_mode "$image_path" "${mode#0}"
    fi
}

skip_overlay_path() {
    case "$1" in README.md|REMOVE.txt) return 0 ;; esac
    if [[ "${ROOTFS_OVERLAY_PROFILE:-linux}" == debian ]]; then
        case "$1" in *.dts|*.dtbo) return 0 ;; esac
    fi
    return 1
}

write_overlay() {
    local rel target source mode output link_target actual_link verify
    OVERLAY_DIR="$(realpath -m "$OVERLAY_DIR")"
    [[ -d "$OVERLAY_DIR" ]] || fail "overlay 目录不存在: $OVERLAY_DIR"

    find "$OVERLAY_DIR" -mindepth 1 -type d -print0 | sort -z | while IFS= read -r -d '' source; do
        rel="${source#"$OVERLAY_DIR"/}"
        skip_overlay_path "$rel" && continue
        target="/$rel"
        check_path_syntax "$target"
        check_path_syntax "$source"
        ensure_dir "$target" "$source"
    done

    find "$OVERLAY_DIR" -mindepth 1 \( -type f -o -type l \) -print0 | sort -z |
    while IFS= read -r -d '' source; do
        rel="${source#"$OVERLAY_DIR"/}"
        skip_overlay_path "$rel" && continue
        target="/$rel"
        check_path_syntax "$target"
        check_path_syntax "$source"
        ensure_dir "$(dirname "$target")"
        target="$(resolve_image_dir "$(dirname "$target")")/$(basename "$target")"
        target="${target/#\/\//\/}"
        if debugfs_has_path "$target"; then
            output="$(debugfs -w -R "rm \"$target\"" "$ROOTFS_IMG" 2>&1)" ||
                fail "删除 overlay 旧目标失败: $target ($output)"
            if debugfs_has_path "$target"; then fail "overlay 旧目标未删除（不覆盖目录）: $target ($output)"; fi
        fi
        if [[ -L "$source" ]]; then
            IFS= read -r -d '' link_target < <(readlink -z -- "$source") ||
                fail "无法读取 overlay 符号链接: $rel"
            [[ "$link_target" != *'"'* && "$link_target" != *'\'* && "$link_target" != *$'\n'* && "$link_target" != *$'\r'* ]] ||
                fail "不支持包含引号/反斜线/换行的符号链接目标: $rel"
            output="$(debugfs -w -R "symlink \"$target\" \"$link_target\"" "$ROOTFS_IMG" 2>&1)" ||
                fail "创建 rootfs 符号链接失败: $target ($output)"
            output="$(debugfs -R "stat \"$target\"" "$ROOTFS_IMG" 2>&1)"
            [[ "$output" == *'Type: symlink'* ]] || fail "rootfs 符号链接类型不符: $target ($output)"
            actual_link="$(sed -n 's/^Fast link dest: "\(.*\)"$/\1/p' <<< "$output")"
            if [[ -z "$actual_link" ]]; then
                actual_link="$(debugfs -R "cat \"$target\"" "$ROOTFS_IMG" 2>/dev/null)"
            fi
            [[ "$actual_link" == "$link_target" ]] || fail "rootfs 符号链接目标不符: $target"
            mode="$(stat -c '%a' "$source")"
            printf -v mode '0%o' "$((0120000 | 8#$mode))"
        else
            output="$(debugfs -w -R "write \"$source\" \"$target\"" "$ROOTFS_IMG" 2>&1)" ||
                fail "写入 rootfs 失败: $rel ($output)"
            [[ "$output" == *"Allocated inode:"* ]] || fail "写入 rootfs 失败: $rel ($output)"
            mode="$(stat -c '%a' "$source")"
            printf -v mode '0%o' "$((0100000 | 8#$mode))"
            output="$(debugfs -R "stat \"$target\"" "$ROOTFS_IMG" 2>&1)"
            [[ "$output" == *'Type: regular'* ]] || fail "rootfs 普通文件类型不符: $target"
            verify="$(mktemp "$(dirname "$ROOTFS_IMG")/.overlay-verify.XXXXXX")"
            debugfs -R "dump \"$target\" \"$verify\"" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1 || {
                rm -f "$verify"; fail "rootfs 文件导出失败: $target";
            }
            if ! cmp -s "$source" "$verify"; then
                rm -f "$verify"; fail "rootfs 文件逐字节回读不符: $target"
            fi
            rm -f "$verify"
        fi
        debugfs -w -R "sif \"$target\" mode $mode" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
        debugfs -w -R "sif \"$target\" uid 0" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
        debugfs -w -R "sif \"$target\" gid 0" "$ROOTFS_IMG" </dev/null >/dev/null 2>&1
        verify_image_mode "$target" "${mode#0}"
        echo "[ADD/REPLACE] /$rel"
    done
}

remove_image_path() {
    local path="$1" output
    [[ "$path" == /* ]] || fail "删除项必须是 rootfs 绝对路径: $path"
    check_path_syntax "$path"
    [[ "$(basename "$path")" != "." ]] || fail "删除项不能以 . 结尾: $path"
    path="$(resolve_image_dir "$(dirname "$path")")/$(basename "$path")"
    path="${path/#\/\//\/}"
    check_path_syntax "$path"
    if ! debugfs_has_path "$path"; then
        echo "[SKIP] 基线中不存在，忽略删除项: $path"
        return 0
    fi
    output="$(debugfs -R "stat \"$path\"" "$ROOTFS_IMG" 2>&1)"
    if [[ "$output" == *'Type: directory'* ]]; then
        output="$(debugfs -w -R "rmdir \"$path\"" "$ROOTFS_IMG" 2>&1)" ||
            fail "删除 rootfs 空目录失败: $path ($output)"
    else
        output="$(debugfs -w -R "rm \"$path\"" "$ROOTFS_IMG" 2>&1)" ||
            fail "删除 rootfs 文件失败: $path ($output)"
    fi
    if debugfs_has_path "$path"; then fail "删除失败（只支持文件、软链和空目录）: $path ($output)"; fi
    echo "[REMOVE] $path"
}

apply_deletions() {
    [[ ! -L "$REMOVE_LIST" ]] || fail "REMOVE.txt 不能是符号链接: $REMOVE_LIST"
    [[ -e "$REMOVE_LIST" ]] || return 0
    [[ -f "$REMOVE_LIST" ]] || fail "删除清单不是普通文件: $REMOVE_LIST"
    local path
    while IFS= read -r path || [[ -n "$path" ]]; do
        path="${path%%#*}"
        path="${path#"${path%%[![:space:]]*}"}"
        path="${path%"${path##*[![:space:]]}"}"
        [[ -z "$path" ]] && continue
        remove_image_path "$path"
    done < "$REMOVE_LIST"
}
