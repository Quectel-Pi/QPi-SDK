#!/usr/bin/env bash
# ============================================================================
# Quectel M2 应用层 Overlay 打包脚本
# ============================================================================
# 功能: 通过 overlay 机制, 把客户自定义应用/脚本/服务追加到文件系统镜像
#   - 解压/挂载文件系统镜像
#   - 从 overlay/overlay-debian/ 新增/覆盖文件及软链接 (目录结构 == rootfs 路径)
#   - 按 REMOVE.txt 删除文件、软链接及空目录
#   - 重新打包文件系统镜像
#
# 用法:
#   ./build-rootfs.sh check                  # 环境检查
#   ./build-rootfs.sh apply [镜像]           # 应用 overlay → 输出新镜像
#   ./build-rootfs.sh remove <路径> [镜像]   # 从镜像删除文件
#   ./build-rootfs.sh extract <镜像> <目录>  # 解压镜像到目录 (挂载或 debugfs)
#   ./build-rootfs.sh repack <目录> <镜像>   # 从目录重新打包镜像
#   ./build-rootfs.sh clean                  # 仅清理 rootfs-overlay.img
#
# 参数:
#   镜像   文件系统镜像路径 (默认 prebuilds/debian/base_image/rootfs.img)
#   overlay 目录 (默认 ../overlay/overlay-debian)
#
# 产物:
#   build/rootfs-overlay.img    应用了 overlay 的新文件系统镜像
# ============================================================================
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$TOOLS_DIR/.." && pwd)"
OVERLAY_DIR="${OVERLAY_DIR:-$ROOT_DIR/overlay/overlay-debian}"
OVERLAY_DIR="$(realpath -m "$OVERLAY_DIR")"
WORK_DIR="$ROOT_DIR/build"
DEFAULT_IMG="$ROOT_DIR/prebuilds/debian/base_image/rootfs.img"
OUT_IMG="$WORK_DIR/rootfs-overlay.img"

# ----------------------------------------------------------------------------
# 颜色输出
# ----------------------------------------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
log_info() { echo -e "${CYAN}[INFO]${NC} $1"; }
log_ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_err()  { echo -e "${RED}[ERROR]${NC} $1"; }
fail() { log_err "$*" >&2; exit 1; }
source "$TOOLS_DIR/rootfs-overlay.sh"
ROOTFS_OVERLAY_PROFILE=debian
REMOVE_LIST="$OVERLAY_DIR/REMOVE.txt"

# 与 build-kernel.sh 保持相同的继承 FD 协议，不允许仅凭环境变量跳过 flock。
acquire_debian_lock() {
    local lock="$WORK_DIR/.debian.lock" identity
    command -v flock >/dev/null || { log_err "缺少 flock" >&2; return 1; }
    mkdir -p "$WORK_DIR" || return 1
    [ ! -L "$lock" ] || { log_err "锁文件不能是符号链接" >&2; return 1; }
    if [ -n "${QPI_DEBIAN_LOCK_FD:-}" ]; then
        [ "$QPI_DEBIAN_LOCK_FD" = 9 ] || { log_err "无效的继承锁 FD" >&2; return 1; }
        identity="$(stat -Lc '%d:%i' "$lock")" || return 1
        [ "$(stat -Lc '%d:%i' /proc/self/fd/9 2>/dev/null)" = "$identity" ] || {
            log_err "继承锁 FD 与 Debian 锁文件不匹配" >&2; return 1;
        }
    else
        exec 9>"$lock" || return 1
    fi
    flock -n -x 9 || { log_err "已有 Debian 内核/rootfs 任务运行" >&2; return 1; }
    export QPI_DEBIAN_LOCK_FD=9
}

# ----------------------------------------------------------------------------
# 环境检查
# ----------------------------------------------------------------------------
check_env() {
    local ok=1
    [ -d "$OVERLAY_DIR" ] || { log_err "缺少 overlay 目录: $OVERLAY_DIR"; ok=0; }
    [ -f "$DEFAULT_IMG" ] || { log_warn "默认镜像不存在: $DEFAULT_IMG (可用参数指定)"; }
    command -v debugfs >/dev/null 2>&1 || { log_warn "未找到 debugfs, 将尝试挂载方式"; }
    command -v sudo >/dev/null 2>&1 || { log_warn "未找到 sudo, 挂载方式不可用 (debugfs 可替代)"; }

    [ "$ok" = "1" ] || { log_err "环境检查未通过"; return 1; }
    log_ok "环境检查通过"
    log_info "  overlay 目录: $OVERLAY_DIR"
    log_info "  默认镜像: $DEFAULT_IMG"
    return 0
}

# ----------------------------------------------------------------------------
# 检测镜像类型
# ----------------------------------------------------------------------------
img_type() {
    local img="$1"
    local description
    description="$(file -Lb "$img")" || return 1
    [[ "$description" == *ext4* ]] && echo "ext4" && return
    [[ "$description" == *squashfs* ]] && echo "squashfs" && return
    echo "unknown"
}

# ----------------------------------------------------------------------------
# 应用 overlay: 把 overlay/overlay-debian/ 内容写入镜像 (debugfs, 无需 root)
#   overlay/overlay-debian/ 目录结构 == rootfs 根路径
# ----------------------------------------------------------------------------
apply_overlay() {
    local img="${1:-$DEFAULT_IMG}"
    [ -f "$img" ] || { log_err "镜像不存在: $img"; return 1; }
    [ -d "$OVERLAY_DIR" ] || { log_err "overlay 目录不存在: $OVERLAY_DIR"; return 1; }
    command -v debugfs >/dev/null 2>&1 || { log_err "需要 debugfs (e2fsprogs)"; return 1; }

    local type
    type="$(img_type "$img")"
    [ "$type" = "ext4" ] || { log_err "仅支持 ext4 镜像 (当前: $type)"; return 1; }

    mkdir -p "$WORK_DIR"
    [[ ! "$img" -ef "$OUT_IMG" ]] ||
        fail "输入镜像不能与输出镜像相同: $img"
    # 工作副本 (不污染源镜像)
    cp --reflink=auto --remove-destination -T "$img" "$OUT_IMG"

    log_info "应用 overlay: $OVERLAY_DIR → $OUT_IMG"
    ROOTFS_IMG="$OUT_IMG"
    write_overlay
    apply_deletions

    # 校验文件系统
    local rc=0
    e2fsck -f -y "$OUT_IMG" > /dev/null 2>&1 || rc=$?
    [ "$rc" -lt 4 ] || { log_err "e2fsck 发现未修复错误 ($rc)"; return 1; }

    log_ok "overlay 文件、软链接及删除清单已回读校验"
    log_ok "产物: $OUT_IMG ($(du -h "$OUT_IMG" | cut -f1))"
    return 0
}

# ----------------------------------------------------------------------------
# 从镜像删除文件
# ----------------------------------------------------------------------------
remove_from_img() {
    local target_path="$1"
    local img="${2:-$DEFAULT_IMG}"
    [ -f "$img" ] || { log_err "镜像不存在: $img"; return 1; }
    command -v debugfs >/dev/null 2>&1 || { log_err "需要 debugfs"; return 1; }

    mkdir -p "$WORK_DIR"
    [[ ! "$img" -ef "$OUT_IMG" ]] ||
        fail "输入镜像不能与输出镜像相同: $img"
    cp --reflink=auto --remove-destination -T "$img" "$OUT_IMG"

    log_info "从镜像删除: $target_path"
    ROOTFS_IMG="$OUT_IMG"
    remove_image_path "$target_path"

    local rc=0
    e2fsck -f -y "$OUT_IMG" > /dev/null 2>&1 || rc=$?
    [ "$rc" -lt 4 ] || { log_err "e2fsck 发现未修复错误 ($rc)"; return 1; }
    log_ok "产物: $OUT_IMG"
    return 0
}

# ----------------------------------------------------------------------------
# 解压镜像到目录 (debugfs dump-all 或挂载)
# ----------------------------------------------------------------------------
extract_img() {
    local img="${1:-$DEFAULT_IMG}"
    local dst="${2:-$WORK_DIR/extracted}"
    [ -f "$img" ] || { log_err "镜像不存在: $img"; return 1; }

    mkdir -p "$dst"
    log_info "解压镜像到: $dst"

    # 方式 1: debugfs dump 所有文件 (无需 root, 但可能较慢)
    # 方式 2: 挂载 (需要 root)
    if mountpoint -q "$dst" 2>/dev/null; then
        log_ok "已在挂载状态: $dst"
        return 0
    fi

    # 尝试 mount (需要 root)
    if [ "$(id -u)" = "0" ]; then
        mount -o loop "$img" "$dst" && { log_ok "已挂载: $img → $dst"; return 0; }
    fi

    # 用 debugfs dump 全部文件
    log_info "使用 debugfs 解压 (无需 root)..."
    debugfs -R "rdump / $dst" "$img" < /dev/null > /dev/null 2>&1 || { log_err "解压失败"; return 1; }
    log_ok "解压完成: $dst"
    return 0
}

# ----------------------------------------------------------------------------
# 从目录重新打包镜像 (ext4)
# ----------------------------------------------------------------------------
repack_img() {
    local src="${1:-$WORK_DIR/extracted}"
    local img="${2:-$OUT_IMG}"
    [ -d "$src" ] || { log_err "目录不存在: $src"; return 1; }

    local resolved protected
    resolved="$(realpath -m "$img")" || return 1
    # 允许新的自定义输出，但禁止写入输入资源或仓库源码目录。
    for protected in "$ROOT_DIR" / /etc /usr /bin /sbin /lib /lib64 /boot /dev /proc /sys /run; do
        [ "$resolved" != "$protected" ] || { log_err "拒绝覆盖目录: $img"; return 1; }
    done
    case "$resolved" in
        "$ROOT_DIR/build/"*) ;;
        "$ROOT_DIR/"*|/etc/*|/usr/*|/bin/*|/sbin/*|/lib/*|/lib64/*|/boot/*|/dev/*|/proc/*|/sys/*|/run/*)
            log_err "repack 输出不能写入输入资源、系统资源或仓库源码: $img"; return 1 ;;
    esac
    case "$resolved/" in
        "$(realpath -m "$src")/"*) log_err "输出不能位于 repack 输入目录内: $img"; return 1 ;;
    esac
    [ ! -e "$img" ] && [ ! -L "$img" ] || { log_err "拒绝覆盖现有输出: $img"; return 1; }
    mkdir -p "$WORK_DIR"
    log_info "重新打包: $src → $img"

    # 估算大小 (源镜像大小或计算)
    local size_mb
    size_mb="$(du -sm "$src" | cut -f1)"
    # 预留 10% 空间 + 64MB 元数据
    local total_mb=$((size_mb + size_mb / 10 + 64))

    # noclobber 在创建时再次排除并发出现的文件/软链。
    (set -o noclobber; : > "$img") || { log_err "拒绝覆盖现有输出: $img"; return 1; }
    truncate -s "${total_mb}M" "$img"
    printf 'y\n' | mkfs.ext4 -q -F -d "$src" "$img" 2>/dev/null || { log_err "打包失败 (mkfs.ext4)"; return 1; }

    local rc=0
    e2fsck -f -y "$img" > /dev/null 2>&1 || rc=$?
    [ "$rc" -lt 4 ] || { log_err "e2fsck 发现未修复错误 ($rc)"; return 1; }

    log_ok "打包完成: $img ($(du -h "$img" | cut -f1))"
    return 0
}

# ----------------------------------------------------------------------------
# 清理
# ----------------------------------------------------------------------------
cmd_clean() {
    log_info "清理工作目录..."
    [ ! -L "$WORK_DIR/extracted" ] || { log_err "extracted 不能是符号链接"; return 1; }
    if mountpoint -q "$WORK_DIR/extracted" 2>/dev/null ||
        { [ -d "$WORK_DIR/extracted" ] && findmnt -rn -o TARGET | grep -Fq "$WORK_DIR/extracted/"; }; then
        log_err "extracted 内存在挂载，拒绝清理"; return 1
    fi
    rm -f "$OUT_IMG"
    rm -rf "$WORK_DIR/extracted"
    log_ok "清理完成"
}

# ----------------------------------------------------------------------------
# 主入口
# ----------------------------------------------------------------------------
main() {
    local cmd="${1:-help}"
    case "$cmd" in
        apply|remove|extract|repack|clean) acquire_debian_lock || return 1 ;;
    esac
    case "$cmd" in
        check)
            check_env
            ;;
        apply)
            apply_overlay "${2:-}"
            ;;
        remove)
            [ -n "${2:-}" ] || { log_err "用法: $0 remove <路径> [镜像]"; exit 1; }
            remove_from_img "$2" "${3:-}"
            ;;
        extract)
            extract_img "${2:-}" "${3:-}"
            ;;
        repack)
            repack_img "${2:-}" "${3:-}"
            ;;
        clean)
            cmd_clean
            ;;
        help|*)
            echo "用法: $0 <命令>"
            echo "  check                     环境检查"
            echo "  apply [镜像]              应用 overlay → 输出 build/rootfs-overlay.img"
            echo "  remove <路径> [镜像]      从镜像删除文件"
            echo "  extract <镜像> <目录>     解压镜像到目录"
            echo "  repack <目录> <镜像>      从目录重新打包镜像"
            echo "  clean                     清理工作目录"
            echo
            echo "环境变量: OVERLAY_DIR (默认 ../overlay/overlay-debian)"
            ;;
    esac
}

main "$@"
