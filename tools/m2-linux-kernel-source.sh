#!/usr/bin/env bash
# Sourced by the Linux builder. Never clean or write the Debian in-tree build.
sync_kernel_source() {
    local source_dir="$SDK_TOP/build/m2-linux/kernel"
    local manifest="$SDK_TOP/build/m2-linux/kernel-source.files"
    local current combined path
    command -v rsync >/dev/null || fail '缺少 rsync，请安装后重试'
    rsync --help | grep -- '--delete-missing-args' >/dev/null || fail 'rsync 不支持 --delete-missing-args，请升级 rsync'
    command -v git >/dev/null || fail '缺少 git，请安装后重试'
    [[ "$(git -C "$SDK_TOP" rev-parse --show-toplevel)" == "$SDK_TOP" ]] || fail '请在完整的 QPi-SDK Git 仓库中构建'
    mkdir -p "$source_dir"
    current="$(mktemp "$SDK_TOP/build/m2-linux/.kernel-files.XXXXXX")"
    combined="${current}.sync"
    # Git supplies the file list, not the contents: modified and new non-ignored
    # sources are copied from disk, including uncommitted DTS/driver changes.
    if ! git -C "$SDK_TOP/kernel" ls-files --cached --others --exclude-standard -z -- . > "$current"; then
        rm -f "$current"
        fail '无法枚举仓库内核源码'
    fi
    cat "$current" > "$combined"
    [[ ! -f "$manifest" ]] || cat "$manifest" >> "$combined"
    # Previous paths are included so deletions/renames disappear from the mirror.
    # No --delete of the original tree and no hard links to Debian build files.
    sort -zu "$combined" -o "$combined"
    # Checksums also detect same-size edits made within one filesystem timestamp.
    if ! rsync -a --checksum --from0 --files-from="$combined" --delete-missing-args \
        "$SDK_TOP/kernel/" "$source_dir/"; then
        rm -f "$current" "$combined"
        fail '内核源码同步失败（未改动原 kernel/）'
    fi
    mv -f "$current" "$manifest"
    rm -f "$combined"
    KERNEL="$source_dir"
    echo "[OK] 本仓库内核源码已同步到独立构建目录: $KERNEL"
}