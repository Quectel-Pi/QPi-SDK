#!/usr/bin/env bash
# Explicit, non-destructive migration of historical generated resources.
# No network, extraction, compilation, deletion or overwriting.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:---check}"
case "$MODE" in
    --check|--apply) [[ $# -le 1 ]] || exit 2 ;;
    *) echo "用法: bash tools/migrate-sdk-layout.sh [--check|--apply]" >&2; exit 2 ;;
esac
dest="$ROOT/prebuilds/debian/sysroot"
sources=()
for path in "$ROOT/tools/sysroot" "$ROOT/prebuilds/sysroot" "$ROOT/prebuilds/debian-sysroot"; do
    if [[ -e "$path" || -L "$path" ]]; then sources+=("$path"); fi
done
if (( ${#sources[@]} > 1 )) ||
   { (( ${#sources[@]} > 0 )) && [[ -e "$dest" || -L "$dest" ]]; }; then
    echo "[ERROR] 多个 sysroot 并存，不自动合并或覆盖，请先比较内容:" >&2
    printf '  %s\n' "${sources[@]}" "$dest" >&2
    exit 1
fi
if (( ${#sources[@]} == 1 )); then
    src="${sources[0]}"
    [[ -d "$src" && ! -L "$src" ]] || {
        echo "[ERROR] 旧路径不是普通目录，请手工检查: $src" >&2; exit 1;
    }
    if [[ "$MODE" = --apply ]]; then
        mkdir -p "$(dirname "$dest")"
        mv -T --no-clobber -- "$src" "$dest"
        [[ ! -e "$src" && -d "$dest" ]] || { echo '[ERROR] 迁移未完成' >&2; exit 1; }
        echo "[OK] 已移动: $src -> $dest"
    else
        echo "[PLAN] $src -> $dest"
        echo "确认后运行: bash tools/migrate-sdk-layout.sh --apply"
    fi
else
    echo "[OK] 无旧 sysroot 待迁移（新默认: $dest）"
fi
echo '[NOTE] 旧 CMake 缓存不改写；buildapp 使用 build/debian/apps 下的新缓存。'
echo '[NOTE] 外部工程的自定义缓存须自行备份后重新配置，不能复用旧绝对路径。'