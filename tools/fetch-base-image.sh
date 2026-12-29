#!/usr/bin/env bash
# ============================================================================
# fetch-base-image.sh - 一键下载 M2 编译资源包并生成 sysroot
# ============================================================================
# 背景: prebuilds/debian/base_image 对应 Quectel 官方发布的"Quectel_Pi_M2编译资源包"
#       (zip, 内含 rootfs.img / update.img / parameter.txt 等)。
#       prebuilds/debian/sysroot 是从 base_image/rootfs.img 解出的 Debian 应用编译 sysroot。
#
# 本脚本下载的固件与提取出的 Debian sysroot 均保存在 prebuilds/debian/：
#   1. 下载 Quectel_Pi_M2编译资源包.zip 到 downloads/
#   2. 解压并整理为 prebuilds/debian/base_image/
#   3. 调用 tools/extract-sysroot.sh 生成 prebuilds/debian/sysroot/（可用 QPI_SYSROOT 覆盖）
#
# 用法:
#   ./tools/fetch-base-image.sh                        # 使用默认官方下载地址
#   ./tools/fetch-base-image.sh -u <zip下载地址>       # 自定义 zip 地址
#   ./tools/fetch-base-image.sh --no-sysroot           # 只下载解压, 不生成 sysroot
#   ./tools/fetch-base-image.sh --keep-zip             # 保留下载的 zip (默认解压后删除)
#   FORCE=1 ./tools/fetch-base-image.sh                # base_image/sysroot 已存在时自动备份
#
# 依赖: curl (或 wget), unzip (或 7z); sysroot 阶段还需 e2fsprogs(debugfs)
# ============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREBUILTS_DIR="$ROOT_DIR/prebuilds/debian"
BASE_IMAGE_DIR="$PREBUILTS_DIR/base_image"
SYSROOT_DIR="${QPI_SYSROOT:-$PREBUILTS_DIR/sysroot}"

DEFAULT_URL="https://developer.quectel.com/doc/files/Quectel_Pi_M2%E7%BC%96%E8%AF%91%E8%B5%84%E6%BA%90%E5%8C%85.zip"
URL="$DEFAULT_URL"
DO_SYSROOT=1
KEEP_ZIP=0
FORCE="${FORCE:-0}"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
log_info() { echo -e "${CYAN}[INFO]${NC} $1"; }
log_ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_err()  { echo -e "${RED}[ERROR]${NC} $1"; }

usage() {
    sed -n 's/^# \{0,1\}//p' "$0" | sed -n '2,/^$/p' | sed 's/^#/ /'
    exit "${1:-0}"
}

# --- 参数解析 ---------------------------------------------------------------
while [ $# -gt 0 ]; do
    case "$1" in
        -u|--url)      URL="$2"; shift 2 ;;
        --no-sysroot)  DO_SYSROOT=0; shift ;;
        --keep-zip)    KEEP_ZIP=1; shift ;;
        -f|--force)    FORCE=1; shift ;;
        -h|--help)     usage 0 ;;
        *) echo "未知参数: $1"; usage 1 ;;
    esac
done

ZIP_NAME="$(basename "$URL")"
[ -n "$ZIP_NAME" ] || ZIP_NAME="Quectel_Pi_M2编译资源包.zip"
ZIP_FILE="$PREBUILTS_DIR/downloads/$ZIP_NAME"

# --- 前置检查 ---------------------------------------------------------------
LOCAL_SRC=""
case "$URL" in
    file://*)
        LOCAL_SRC="${URL#file://}"
        ;;
    /*)
        LOCAL_SRC="$URL"
        ;;
esac
if [ -n "$LOCAL_SRC" ]; then
    [ -f "$LOCAL_SRC" ] || { log_err "本地文件不存在: $LOCAL_SRC"; exit 1; }
    log_info "使用本地 zip: $LOCAL_SRC"
elif command -v curl >/dev/null 2>&1; then
    DL="curl"
elif command -v wget >/dev/null 2>&1; then
    DL="wget"
else
    log_err "缺少下载工具: 请安装 curl 或 wget"; exit 1
fi
if command -v unzip >/dev/null 2>&1; then
    UNZ="unzip"
elif command -v 7z >/dev/null 2>&1; then
    UNZ="7z"
else
    log_err "缺少解压工具: 请安装 unzip 或 p7zip"; exit 1
fi
if [ "$DO_SYSROOT" = "1" ]; then
    for t in 7z debugfs; do
        command -v "$t" >/dev/null 2>&1 || { log_err "缺少依赖工具: $t (请先安装 p7zip-full 和 e2fsprogs)"; exit 1; }
    done
    [ -x "$ROOT_DIR/tools/extract-sysroot.sh" ] || { log_err "缺少 $ROOT_DIR/tools/extract-sysroot.sh"; exit 1; }
fi
mkdir -p "$PREBUILTS_DIR/downloads"

# 并发锁: 插件(容器内 docker.run)与宿主手动 buildenv 可能同时下载同一个 zip,
# 并发 curl -C - 续传会互相追加导致文件膨胀 (即注释里"被重复断点续传撑坏的 zip")。
# 加锁后同一 prebuilds/debian/ 目录的 fetch 串行执行, 根除膨胀源。
exec 9>"$PREBUILTS_DIR/.fetch.lock"
if ! flock -x 9; then
    log_err "无法获取下载锁: $PREBUILTS_DIR/.fetch.lock"
    exit 1
fi

avail_mb=$(df -Pm "$PREBUILTS_DIR" | awk 'NR==2{print $4}')
log_info "下载地址: $URL"
log_info "目标分区可用 ${avail_mb}MB (zip 约 5GB, 解压后约 10GB, 建议 >30GB)"

# 校验 zip 完整性: 用解压工具做完整校验 (unzip -t / 7z t)。
# 之前只查文件末尾的 EOCD 签名 (PK\x05\x06), 但内容已错乱/被重复断点续传
# 撑坏的 zip 末尾仍可能残留该签名, 导致误判"完整"而跳过重下、解不出 rootfs.img。
zip_ok() {
    [ -s "$1" ] || return 1
    case "$UNZ" in
        unzip) unzip -tq "$1" >/dev/null 2>&1 ;;
        7z)    7z t "$1" >/dev/null 2>&1 ;;
        *)     tail -c 65557 "$1" | grep -q $'\x50\x4b\x05\x06' ;;
    esac
}

# --- 1/3: 下载 zip -----------------------------------------------------------
# 输出机器可读进度标记, 插件后端解析后在状态栏/通知里渲染下载进度条。
# 格式: [QPI-PROGRESS] total=<总字节> done=<已下字节> pct=<百分比>
emit_progress() {
    local done="$1" total="$2" pct=0
    if [ -n "$total" ] && [ "$total" -gt 0 ] 2>/dev/null; then
        pct=$((done * 100 / total))
        [ "$pct" -gt 100 ] && pct=100
    fi
    printf '[QPI-PROGRESS] total=%s done=%s pct=%s\n' "${total:-0}" "$done" "$pct"
}

_dl_size() { # 文件当前字节数 (Linux/WSL GNU stat; 回退 macOS BSD stat / wc)
    [ -f "$1" ] || { echo 0; return; }
    stat -c%s "$1" 2>/dev/null || stat -f%z "$1" 2>/dev/null || wc -c < "$1" | tr -d ' '
}

download() {
    local url="$1" out="$2" total=0 resume=""
    # 从响应头取文件总大小 (用于百分比; 拿不到则 total=0, 只显示已下载字节数)
    if command -v curl >/dev/null 2>&1; then
        total="$(curl -sIL --retry 1 "$url" 2>/dev/null | tr -d '\r' \
                 | awk -F': ' 'tolower($1)=="content-length"{n=$2} END{print n}')"
        [ -n "$total" ] || total=0
    fi

    if [ -f "$out" ] && [ -s "$out" ]; then
        resume=" -C -"
        log_info "已存在 $out ($(du -h "$out" | cut -f1)), 尝试断点续传"
    fi

    # -s 静默 curl 原生进度条 (改由 [QPI-PROGRESS] 标记上报), -f 让 HTTP 错误返回非 0;
    # 后台执行 + 每秒轮询已下载字节数, 保证下载全程持续产出进度、SSE 连接不断。
    if [ "$DL" = "curl" ]; then
        curl -fSL --retry 3 --retry-delay 2 -s $resume -o "$out" "$url" &
    else
        wget -c -q -O "$out" "$url" &
    fi
    local pid=$!

    while kill -0 "$pid" 2>/dev/null; do
        emit_progress "$(_dl_size "$out")" "$total"
        sleep 1
    done
    # 不因下载进程退出码触发 set -e: curl 断点续传遇 416(已完整) 也返回非 0,
    # 统一交给下面的 zip_ok 完整校验裁决。
    wait "$pid" || true
    emit_progress "$(_dl_size "$out")" "$total"

    # curl 报错可能是 416(已完整) 或网络中断, 以 zip 完整性为准
    zip_ok "$out" && return 0
    # 本地比远端还大 = 被并发写入叠加的膨胀 zip (含重复数据), 续传永远无法修复:
    # 删除后请重跑, 而不是保留让下次 -C - 继续追加。
    if [ -n "$total" ] && [ "$total" -gt 0 ] 2>/dev/null && [ "$(_dl_size "$out")" -gt "$total" ]; then
        log_err "本地文件 $(du -h "$out" | cut -f1) 大于远端 ${total} 字节: 检测到并发写入导致 zip 膨胀"
        log_err "  已删除异常文件, 请重跑本命令重新下载"
        rm -f "$out"
    fi
    return 1
}

log_info "[1/3] 下载 $ZIP_NAME ..."
if [ -f "$ZIP_FILE" ] && [ -s "$ZIP_FILE" ] && zip_ok "$ZIP_FILE"; then
    log_ok "zip 已存在且完整, 跳过下载: $ZIP_FILE ($(du -h "$ZIP_FILE" | cut -f1))"
elif [ -n "$LOCAL_SRC" ]; then
    cp -f "$LOCAL_SRC" "$ZIP_FILE"
    log_ok "已复制本地 zip: $ZIP_FILE ($(du -h "$ZIP_FILE" | cut -f1))"
else
    if ! download "$URL" "$ZIP_FILE"; then
        log_err "下载失败: $URL"
        log_err "残缺 zip 已保留: $ZIP_FILE (下次运行会自动断点续传)"
        exit 1
    fi
    log_ok "下载完成: $ZIP_FILE ($(du -h "$ZIP_FILE" | cut -f1))"
fi

# --- 2/3: 解压并整理为 base_image/ ------------------------------------------
log_info "[2/3] 解压到 $PREBUILTS_DIR ..."
EXTRACT_DIR="$(mktemp -d "$PREBUILTS_DIR/.extract.XXXXXX")"
trap 'rm -rf "$EXTRACT_DIR"' EXIT

if [ "$UNZ" = "unzip" ]; then
    unzip -q -o "$ZIP_FILE" -d "$EXTRACT_DIR"
else
    7z x -y "$ZIP_FILE" -o"$EXTRACT_DIR" >/dev/null
fi

# zip 内可能有顶层目录 (如 "Quectel_Pi_M2编译资源包/"), 也可能直接是文件。
# 统一以 rootfs.img 所在目录作为内容源。
ROOTFS_IMG="$(find "$EXTRACT_DIR" -maxdepth 3 -type f -name rootfs.img | head -1)"
if [ -z "$ROOTFS_IMG" ]; then
    log_err "解压结果中未找到 rootfs.img, 请确认 zip 内容为 base_image 资源包"
    exit 1
fi
SRC_DIR="$(dirname "$ROOTFS_IMG")"
log_ok "找到 rootfs.img: $SRC_DIR/rootfs.img"

# 完整性检查在备份/移动之前；也在安装后复查，失败时保留归档。
check_base() {
    local dir="$1" initialize="${2:-0}" f name file expected
    for f in parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img; do
        [[ -f "$dir/$f" && -s "$dir/$f" && ! -L "$dir/$f" ]] || { log_err "必要文件缺失/为空/不是普通文件: $dir/$f"; return 1; }
    done
    grep -q '^CMDLINE:.*mtdparts=' "$dir/parameter.txt" || { log_err "parameter.txt 缺少分区表"; return 1; }
    expected="$(bash "$ROOT_DIR/tools/gen-package-file.sh" --dir "$dir" --print)" || {
        log_err "无法生成完整分区清单: $dir"; return 1;
    }
    if [[ ! -e "$dir/package-file" && ! -L "$dir/package-file" && "$initialize" == 1 ]]; then
        printf '%s\n' "$expected" > "$dir/package-file" || return 1
    fi
    [[ -f "$dir/package-file" && -s "$dir/package-file" && ! -L "$dir/package-file" ]] || {
        log_err "package-file 缺失/为空/不是普通文件: $dir"; return 1;
    }
    while read -r name file _; do
        [[ -n "$name" && "$name" != \#* && "$file" != RESERVED ]] || continue
        [[ -n "$file" && "$file" != /* && "/$file/" != */../* && -f "$dir/$file" && -s "$dir/$file" && ! -L "$dir/$file" ]] || {
            log_err "package-file 引用无效或缺失: $file"; return 1;
        }
    done < "$dir/package-file"
    # 比较映射而非排版/顺序；原包清单不覆盖，缺分区或错误 RESERVED 均拒绝。
    cmp -s <(awk 'NF && $1 !~ /^#/ {print $1, $2}' "$dir/package-file" | LC_ALL=C sort) \
        <(awk 'NF && $1 !~ /^#/ {print $1, $2}' <<< "$expected" | LC_ALL=C sort) || {
        log_err "package-file 与 parameter.txt 分区映射不一致: $dir"; return 1;
    }
}
check_base "$SRC_DIR" 1 || exit 1

# 处理已存在的 base_image
[[ ! -L "$BASE_IMAGE_DIR" && ( ! -e "$BASE_IMAGE_DIR" || -d "$BASE_IMAGE_DIR" ) ]] || {
    log_err "base_image 目标不是普通目录"; exit 1;
}
if [ -d "$BASE_IMAGE_DIR" ] && [ -n "$(ls -A "$BASE_IMAGE_DIR" 2>/dev/null)" ]; then
    if [ "$FORCE" = "1" ]; then
        mkdir -p "$PREBUILTS_DIR/backups"
        BAK="$PREBUILTS_DIR/backups/base_image.$(date +%Y%m%d%H%M%S)"
        [[ ! -e "$BAK" && ! -L "$BAK" ]] || { log_err "备份目标已存在，未覆盖: $BAK"; exit 1; }
        mv -T --no-clobber -- "$BASE_IMAGE_DIR" "$BAK"
        [[ ! -e "$BASE_IMAGE_DIR" && ! -L "$BASE_IMAGE_DIR" ]] || { log_err "备份未完成"; exit 1; }
        log_warn "旧 base_image 已备份到: $BAK"
    else
        log_err "prebuilds/debian/base_image 已存在且非空"
        log_err "请删除/备份后重试, 或设置 FORCE=1 自动备份"
        exit 1
    fi
fi
mkdir -p "$BASE_IMAGE_DIR"

shopt -s nullglob dotglob
FILES=("$SRC_DIR"/*)
shopt -u nullglob dotglob
[[ ${#FILES[@]} -gt 0 ]] || { log_err "资源目录为空: $SRC_DIR"; exit 1; }
mv -- "${FILES[@]}" "$BASE_IMAGE_DIR"/ || { log_err "移动资源失败，归档已保留"; exit 1; }
check_base "$BASE_IMAGE_DIR" || exit 1
log_ok "base_image 已生成: $BASE_IMAGE_DIR"
ls -lh "$BASE_IMAGE_DIR" | sed 's/^/  /'

rm -rf "$EXTRACT_DIR"
trap - EXIT

# --- 3/3: 生成 sysroot -------------------------------------------------------
if [ "$DO_SYSROOT" = "1" ]; then
    log_info "[3/3] 调用 extract-sysroot.sh 从 rootfs.img 生成 sysroot ..."
    FORCE="$FORCE" "$ROOT_DIR/tools/extract-sysroot.sh" \
        "$BASE_IMAGE_DIR/rootfs.img" "$SYSROOT_DIR"
else
    log_info "[3/3] 跳过 sysroot 生成 (--no-sysroot)"
fi

if [ "$KEEP_ZIP" != "1" ]; then
    rm -f "$ZIP_FILE"
    log_info "已删除下载的 zip (如需保留请加 --keep-zip)"
else
    log_info "zip 保留在: $ZIP_FILE"
fi

echo
log_ok "全部完成:"
echo "  base_image: $BASE_IMAGE_DIR"
if [ "$DO_SYSROOT" = "1" ]; then
    echo "  sysroot:    $SYSROOT_DIR"
else
    echo "  sysroot:    未提取 (--no-sysroot)"
fi
