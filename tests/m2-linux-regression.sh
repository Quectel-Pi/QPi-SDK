#!/usr/bin/env bash
# Host-only tests; no download, flashing, or deletion of existing build output.
set -euo pipefail
TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export LC_ALL=C PAGER=cat DEBUGFS_PAGER=cat
mkdir -p "$TOP/build/m2-linux/validation"
WORK="$(mktemp -d "$TOP/build/m2-linux/validation/regression.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
for tool in git rsync mkfs.ext4 debugfs sha256sum; do
    command -v "$tool" >/dev/null || fail "missing $tool"
done

# Linux entrypoints must not modify the parent Debian shell.
(
    source "$TOP/build.sh" >/dev/null
    before="$(declare -p CC SYSROOT CFLAGS CMAKE_TOOLCHAIN_FILE PATH)"
    buildm2linux help >/dev/null
    buildm2linux kernel-status >/dev/null
    if buildm2linux source-all >"$WORK/rejected.log" 2>&1; then fail 'removed command accepted'; fi
    [[ "$before" == "$(declare -p CC SYSROOT CFLAGS CMAKE_TOOLCHAIN_FILE PATH)" ]] || fail 'parent environment changed'
)
echo 'PASS: entrypoints and parent environment'

# System inputs share a parent directory, but must never share a scan root.
(
    fixture="$WORK/overlay-sdk"
    mkdir -p "$fixture/tools" "$fixture/overlay/overlay-debian/etc" "$fixture/overlay/overlay-linux/etc"
    cp "$TOP/tools/build-rootfs.sh" "$fixture/tools/"
    printf 'Debian only\n' > "$fixture/overlay/overlay-debian/etc/debian-only.conf"
    printf 'Linux only\n' > "$fixture/overlay/overlay-linux/etc/linux-only.conf"
    printf 'not a rootfs file\n' > "$fixture/overlay/overlay-debian/README.md"
    truncate -s 32M "$WORK/debian-input.img"
    mkfs.ext4 -q -F "$WORK/debian-input.img"
    before="$(sha256sum "$WORK/debian-input.img")"
    unset OVERLAY_DIR
    bash "$fixture/tools/build-rootfs.sh" apply "$WORK/debian-input.img" > "$WORK/debian-overlay.log" 2>&1
    [[ "$(debugfs -R 'cat /etc/debian-only.conf' "$fixture/build/rootfs-overlay.img" 2>/dev/null)" == 'Debian only' ]] || fail 'Debian default overlay directory'
    for path in /etc/linux-only.conf /overlay-debian /overlay-linux /README.md; do
        if debugfs -R "stat $path" "$fixture/build/rootfs-overlay.img" 2>&1 | grep -q 'Inode:'; then fail "Debian input leaked: $path"; fi
    done
    [[ "$before" == "$(sha256sum "$WORK/debian-input.img")" ]] || fail 'Debian baseline modified'
    set -- status
    unset QPI_M2_LINUX_OVERLAY_DIR QPI_M2_LINUX_REMOVE_LIST
    source "$TOP/tools/build-m2-linux-from-base.sh" >/dev/null
    [[ "$OVERLAY_DIR" == "$TOP/overlay/overlay-linux" ]] || fail 'Linux default overlay directory'
    [[ "$REMOVE_LIST" == "$OVERLAY_DIR/REMOVE.txt" ]] || fail 'Linux deletion list directory'
    ROOTFS_IMG="$WORK/linux-input.img"
    truncate -s 32M "$ROOTFS_IMG"
    mkfs.ext4 -q -F "$ROOTFS_IMG"
    apply_overlay > "$WORK/linux-default-overlay.log"
    [[ "$(debugfs -R 'cat /etc/hello.txt' "$ROOTFS_IMG" 2>/dev/null)" == 'hello111' ]] || fail 'Linux migrated user file'
    for path in /overlay-debian /overlay-linux /README.md /REMOVE.txt; do
        if debugfs_has_path "$path"; then fail "Linux input leaked: $path"; fi
    done
)
echo 'PASS: Debian/Linux default directories, isolation and migrated user files'

# A stale automatic default from an older shell must not break packaging.
(
    export QPI_M2_LINUX_E2FSCK="$TOP/prebuilds/m2-linux-host-tools/bin/e2fsck"
    set -- status
    source "$TOP/tools/build-m2-linux-from-base.sh" > /dev/null 2> "$WORK/legacy-e2fsck.log"
    [[ "$E2FSCK_BIN" == "$TOP/tools/m2-linux-host-tools/bin/e2fsck" ]] || fail 'legacy e2fsck path not migrated'
    [[ -z "${QPI_M2_LINUX_E2FSCK:-}" ]] || fail 'automatic default exported as user override'
    run_e2fsck -V > "$WORK/e2fsck-version.log" 2>&1
)
(
    export QPI_M2_LINUX_E2FSCK="$WORK/custom-e2fsck"
    set -- status
    source "$TOP/tools/build-m2-linux-from-base.sh" >/dev/null
    [[ "$E2FSCK_BIN" == "$QPI_M2_LINUX_E2FSCK" ]] || fail 'explicit custom e2fsck ignored'
)
echo 'PASS: legacy e2fsck migration and explicit override preservation'

# Use a tiny ext4 image to test overlay operations without touching the baseline.
(
    set -- status
    source "$TOP/tools/build-m2-linux-from-base.sh" >/dev/null
    ROOTFS_IMG="$WORK/test.img"
    OVERLAY_DIR="$WORK/overlay"
    REMOVE_LIST="$OVERLAY_DIR/REMOVE.txt"
    mkdir -p "$OVERLAY_DIR/etc" "$OVERLAY_DIR/var/empty"
    printf 'root file\n' > "$OVERLAY_DIR/root-file"
    printf 'overlay data\n' > "$OVERLAY_DIR/etc/test.conf"
    cp "$OVERLAY_DIR/etc/test.conf" "$OVERLAY_DIR/etc/removed.conf"
    chmod 4755 "$OVERLAY_DIR/root-file"
    ln -s /etc/test.conf "$OVERLAY_DIR/test-link"
    ln -s test.conf "$OVERLAY_DIR/etc/relative-link"
    printf '/etc/removed.conf\n/var/empty\n/nonexistent\n' > "$REMOVE_LIST"
    truncate -s 32M "$ROOTFS_IMG"
    mkfs.ext4 -q -F "$ROOTFS_IMG"
    apply_overlay > "$WORK/overlay.log"
    apply_deletions >> "$WORK/overlay.log"
    [[ "$(debugfs -R 'cat /etc/test.conf' "$ROOTFS_IMG" 2>/dev/null)" == 'overlay data' ]] || fail 'overlay content'
    debugfs -R 'stat /root-file' "$ROOTFS_IMG" 2>/dev/null | grep -q 'Mode:  04755' || fail 'setuid mode not preserved'
    debugfs -R 'stat /test-link' "$ROOTFS_IMG" 2>/dev/null | grep -q 'Fast link dest: "/etc/test.conf"' || fail 'absolute symlink reversed'
    debugfs -R 'stat /etc/relative-link' "$ROOTFS_IMG" 2>/dev/null | grep -q 'Fast link dest: "test.conf"' || fail 'relative symlink reversed'
    if debugfs_has_path /etc/removed.conf || debugfs_has_path /var/empty; then fail 'deletion failed'; fi
    # Repeat to verify replacement/idempotence, including existing symlinks.
    apply_overlay >> "$WORK/overlay.log"
    apply_deletions >> "$WORK/overlay.log"
    debugfs -w -R 'mkdir /usr' "$ROOTFS_IMG" >/dev/null 2>&1
    debugfs -w -R 'mkdir /usr/lib' "$ROOTFS_IMG" >/dev/null 2>&1
    debugfs -w -R 'symlink /lib usr/lib' "$ROOTFS_IMG" >/dev/null 2>&1
    mkdir -p "$OVERLAY_DIR/lib/modules"
    printf 'module data\n' > "$OVERLAY_DIR/lib/modules/test.ko"
    apply_overlay >> "$WORK/overlay.log"
    [[ "$(debugfs -R 'cat /usr/lib/modules/test.ko' "$ROOTFS_IMG" 2>/dev/null)" == 'module data' ]] || fail 'merged-/usr overlay'
    run_e2fsck -fn "$ROOTFS_IMG" > "$WORK/e2fsck.log" 2>&1 || fail 'ext4 integrity'
    if (check_path_syntax '/bad\path') 2>/dev/null; then fail 'backslash accepted'; fi
)
echo 'PASS: root files, content, modes, symlinks, deletions and ext4 integrity'

# A source mirror must include uncommitted sources and remove deleted files.
(
    SDK_TOP="$WORK/repo"
    mkdir -p "$SDK_TOP/kernel"
    git -C "$SDK_TOP" init -q
    printf '.config\n*.o\n' > "$SDK_TOP/kernel/.gitignore"
    printf 'old\n' > "$SDK_TOP/kernel/driver.c"
    printf 'Debian config\n' > "$SDK_TOP/kernel/.config"
    source "$TOP/tools/m2-linux-kernel-source.sh"
    sync_kernel_source > "$WORK/mirror.log"
    [[ ! -e "$KERNEL/.config" ]] || fail 'Debian config copied'
    printf 'new\n' > "$SDK_TOP/kernel/driver.c"
    sync_kernel_source >> "$WORK/mirror.log"
    cmp "$SDK_TOP/kernel/driver.c" "$KERNEL/driver.c"
    rm "$SDK_TOP/kernel/driver.c"
    sync_kernel_source >> "$WORK/mirror.log"
    [[ ! -e "$KERNEL/driver.c" && -f "$SDK_TOP/kernel/.config" ]] || fail 'source deletion or Debian isolation'
)
echo 'PASS: incremental source mirror and Debian isolation'

# Exercise download/extraction/checksum against a local fixture, without network.
(
    fixture="$WORK/download-sdk"
    mkdir -p "$fixture/tools" "$WORK/partitions"
    cp "$TOP/tools/fetch-m2-linux-firmware-base.sh" "$fixture/tools/"
    for name in parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img; do
        printf 'fixture %s\n' "$name" > "$WORK/partitions/$name"
    done
    tar -czf "$WORK/firmware.tar.gz" -C "$WORK/partitions" .
    export QPI_M2_LINUX_BASE_URL="file://$WORK/firmware.tar.gz"
    export QPI_M2_LINUX_BASE_SHA256="$(sha256sum "$WORK/firmware.tar.gz" | cut -d' ' -f1)"
    unset QPI_M2_LINUX_BASE_FIRMWARE
    bash "$fixture/tools/fetch-m2-linux-firmware-base.sh" > "$WORK/fetch.log" 2>&1
    cmp "$WORK/partitions/rootfs.img" "$fixture/prebuilds/m2-linux-350V01-base/rootfs.img"
    bash "$fixture/tools/fetch-m2-linux-firmware-base.sh" >> "$WORK/fetch.log" 2>&1
    if QPI_M2_LINUX_BASE_FIRMWARE="$fixture/prebuilds/base_image" bash "$fixture/tools/fetch-m2-linux-firmware-base.sh" > /dev/null 2>&1; then
        fail 'Debian baseline accepted'
    fi
)
echo 'PASS: local download, checksum, extraction, reuse and Debian baseline protection'
echo 'PASS: all host regression tests'