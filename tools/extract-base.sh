#!/usr/bin/env bash
# ============================================================================
# 从 update.img 解出底包到 base_image/
#   用于: 新版本固件发布时, 生成对应的内核 SDK 底包
# 用法:
#   ./extract-base.sh <update.img> [输出目录]
# 示例:
#   ./tools/extract-base.sh /path/to/update.img
# ============================================================================
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$TOOLS_DIR/.." && pwd -P)"
BASE_IMAGE_DIR="${2:-$ROOT_DIR/prebuilds/debian/base_image}"
PACK_TOOL_DIR="$TOOLS_DIR/pack_tools"
UPDATE_IMG="${1:-}"

if [ -z "$UPDATE_IMG" ] || [ ! -f "$UPDATE_IMG" ]; then
    echo "用法: $0 <update.img路径> [输出目录]"
    exit 1
fi
UPDATE_IMG="$(realpath -m -- "$UPDATE_IMG")"
BASE_IMAGE_DIR="$(realpath -m -- "$BASE_IMAGE_DIR")"
fail() { echo "[ERROR] $*" >&2; exit 1; }
# 仅允许默认底包入口或独立工作目录；不能把解包结果写入系统资源。
for path in "$ROOT_DIR" "$ROOT_DIR/prebuilds" "$ROOT_DIR/sources" \
            "$ROOT_DIR/kernel" "$ROOT_DIR/toolchains" "$ROOT_DIR/tools" "$ROOT_DIR/build/m2-linux" \
            "$ROOT_DIR/prebuilds/linux" "$ROOT_DIR/prebuilds/debian/sysroot" \
            "$ROOT_DIR/prebuilds/debian/downloads" "$ROOT_DIR/prebuilds/debian/backups"; do
    path="$(realpath -m -- "$path")"
    if [[ "$BASE_IMAGE_DIR" == "$path" || "$path" == "$BASE_IMAGE_DIR/"* || "$BASE_IMAGE_DIR" == / ]]; then
        fail "输出目录是仓库/资源目录或其祖先: $BASE_IMAGE_DIR"
    fi
    if [[ "$path" != "$ROOT_DIR" && "$BASE_IMAGE_DIR" == "$path/"* &&
          ! ( "$path" == "$(realpath -m -- "$ROOT_DIR/prebuilds")" &&
              "$BASE_IMAGE_DIR" == "$(realpath -m -- "$ROOT_DIR/prebuilds/debian/base_image")" ) ]]; then
        fail "输出目录位于系统资源中，请使用独立工作目录: $BASE_IMAGE_DIR"
    fi
done
SYSROOT_PATH="$(realpath -m -- "${QPI_SYSROOT:-$ROOT_DIR/prebuilds/debian/sysroot}")"
for path in "$SYSROOT_PATH" "$UPDATE_IMG"; do
    [[ "$BASE_IMAGE_DIR" != "$path" && "$BASE_IMAGE_DIR" != "$path/"* && "$path" != "$BASE_IMAGE_DIR/"* ]] ||
        fail "输出与输入/sysroot 存在包含关系: $BASE_IMAGE_DIR"
done
[[ ! -e "$BASE_IMAGE_DIR" || -d "$BASE_IMAGE_DIR" ]] || fail "输出不是目录: $BASE_IMAGE_DIR"
if [[ -d "$BASE_IMAGE_DIR" && -n "$(ls -A -- "$BASE_IMAGE_DIR")" ]]; then
    fail "输出目录非空，拒绝修改原始 baseline（FORCE 不适用）: $BASE_IMAGE_DIR"
fi
if [ ! -x "$PACK_TOOL_DIR/rkImageMaker" ] || [ ! -x "$PACK_TOOL_DIR/afptool" ]; then
    echo "缺少打包工具: $PACK_TOOL_DIR/rkImageMaker / afptool"
    exit 1
fi

mkdir -p -- "$(dirname "$BASE_IMAGE_DIR")"
WORK_DIR="$(mktemp -d "$(dirname "$BASE_IMAGE_DIR")/.unpack.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
STAGE="$WORK_DIR/base_image"
mkdir -- "$STAGE"

echo "[1/3] rkImageMaker 解外层头..."
"$PACK_TOOL_DIR/rkImageMaker" -unpack "$UPDATE_IMG" "$WORK_DIR"

echo "[2/3] afptool 解分区..."
"$PACK_TOOL_DIR/afptool" -unpack "$WORK_DIR/firmware.img" "$WORK_DIR"

echo "[3/3] 校验并安装到 $BASE_IMAGE_DIR ..."
for f in package-file parameter.txt MiniLoaderAll.bin uboot.img misc.img \
         boot.img recovery.img rootfs.img oem.img userdata.img; do
    if [ -f "$WORK_DIR/$f" ]; then
        cp -- "$WORK_DIR/$f" "$STAGE/"
        echo "  + $f ($(du -h "$WORK_DIR/$f" | cut -f1))"
    fi
done

# package-file 兜底: 某些 update.img 解包后不带该文件, 缺了 afptool -pack 会失败
for f in parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img; do
    [[ -s "$STAGE/$f" && ! -L "$STAGE/$f" ]] || fail "必要文件缺失/为空/是链接: $f"
done
grep -q '^CMDLINE:.*mtdparts=' "$STAGE/parameter.txt" || fail "parameter.txt 缺少分区表"
bash "$TOOLS_DIR/gen-package-file.sh" --dir "$STAGE" --force || fail "package-file 生成失败"
[[ -s "$STAGE/package-file" ]] || fail "package-file 为空"
# 校验完成后整体安装；非空目标及并发产生的目标均不能覆盖。
if [[ -d "$BASE_IMAGE_DIR" ]]; then
    rmdir -- "$BASE_IMAGE_DIR" || fail "目标不再为空，未安装"
fi
mv -T --no-clobber -- "$STAGE" "$BASE_IMAGE_DIR"
[[ ! -e "$STAGE" ]] || fail "目标已存在，未安装: $BASE_IMAGE_DIR"
echo
echo "底包已生成: $BASE_IMAGE_DIR"

echo "注意: rootfs.img 约 6GB, 已按 .gitignore 排除, 不入 git 仓库"
