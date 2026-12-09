#!/usr/bin/env bash
# M2-Linux uses the delivered kernel/ sources, never a developer's SDK worktree.
set -euo pipefail
SDK_TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KERNEL="$SDK_TOP/kernel"
OUT="$SDK_TOP/build/m2-linux/kernel"
ACTION="${1:-all}"
CONFIG_DIR="$KERNEL/arch/arm64/configs"
FRAGMENTS=(rk3576.config cma.config quectel-pwm-fan.config quectel-exfat.config rockchip_rt.config qpi_m2_linux.config)
DTS=rk3576-quectel-pi-m2-linux
fail() { echo "ERROR: $*" >&2; exit 1; }
case "$ACTION" in
    status)
        printf 'Kernel source: %s\nBuild source mirror: %s\nKernel output: %s\nConfig fragment: %s\n' \
            "$KERNEL" "$OUT" "$OUT" "$CONFIG_DIR/qpi_m2_linux.config"
        exit 0 ;;
    help|-h|--help)
        echo '用法: buildm2linux menuconfig|kernel|kernel-all|kernel-prepare|kernel-status'
        exit 0 ;;
    prepare|menuconfig|kernel|all) ;;
    *) fail "不支持的内核操作: $ACTION" ;;
esac
# Do not inherit the Debian application sysroot or compiler flags.
unset CC CXX CPP LD AR AS NM STRIP OBJCOPY OBJDUMP READELF RANLIB
unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS SYSROOT STAGING_DIR
unset KBUILD_OUTPUT KCONFIG_CONFIG KBUILD_SRC MAKEFLAGS MFLAGS
unset PKG_CONFIG PKG_CONFIG_SYSROOT_DIR PKG_CONFIG_LIBDIR PKG_CONFIG_PATH
unset HOSTCC HOSTCXX HOSTCFLAGS HOSTCXXFLAGS HOSTLDFLAGS LLVM LLVM_IAS
unset KCFLAGS KCPPFLAGS KAFLAGS CFLAGS_KERNEL CFLAGS_MODULE LDFLAGS_MODULE
export LC_ALL=C
TC="${TOOLCHAIN_DIR:-$SDK_TOP/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu}"
TC="$(realpath "$TC")"
export ARCH=arm64 CROSS_COMPILE="$TC/bin/aarch64-none-linux-gnu-"
[[ -x "${CROSS_COMPILE}gcc" ]] || fail "缺少随 SDK 发布的内核工具链: ${CROSS_COMPILE}gcc"
[[ -f "$KERNEL/Makefile" ]] || fail "缺少仓库内核源码: $KERNEL"
for cfg in "${FRAGMENTS[@]}"; do
    [[ -f "$CONFIG_DIR/$cfg" ]] || fail "缺少配置片段: $cfg"
done
mkdir -p "$OUT"
command -v flock >/dev/null || fail '缺少 flock（util-linux）'
exec 9>"$SDK_TOP/build/m2-linux/.kernel.lock"
flock -n 9 || fail '已有 M2-Linux 内核任务运行，请等待完成后重试'
source "$SDK_TOP/tools/m2-linux-kernel-source.sh"
sync_kernel_source
# Vendor modules contain source-relative include paths, so build in this
# disposable mirror rather than O= from the original Debian source tree.
kmake() { make -C "$KERNEL" ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" "$@"; }
config_hash="$(cat "$CONFIG_DIR/rockchip_linux_defconfig" "${FRAGMENTS[@]/#/$CONFIG_DIR/}" | sha256sum | cut -d' ' -f1)"
if [[ ! -f "$OUT/.config" || "$ACTION" == prepare || ! -f "$OUT/.qpi-config.sha256" || "$(cat "$OUT/.qpi-config.sha256")" != "$config_hash" ]]; then
    kmake rockchip_linux_defconfig "${FRAGMENTS[@]}"
    printf '%s\n' "$config_hash" > "$OUT/.qpi-config.sha256"
fi
if [[ "$ACTION" == prepare ]]; then
    echo "[OK] M2-Linux 内核配置已生成: $OUT/.config"
    exit 0
fi
if [[ "$ACTION" == menuconfig ]]; then
    before="$(mktemp "$OUT/.config-before.XXXXXX")"
    cp "$OUT/.config" "$before"
    trap 'rm -f "$before"' EXIT
    kmake menuconfig
    # Persist only changed symbols to a tracked, M2-only fragment.
    awk '
        function key(s) { sub(/^# /,"",s); sub(/=.*/,"",s); sub(/ is not set$/,"",s); return s }
        FNR == NR { if ($0 ~ /^CONFIG_.*=/ || $0 ~ /^# CONFIG_.* is not set$/) old[key($0)]=$0; next }
        /^CONFIG_.*=/ || /^# CONFIG_.* is not set$/ { if (old[key($0)] != $0) print }
    ' "$before" "$OUT/.config" > "$OUT/menuconfig-changes.config"
    if [[ -s "$OUT/menuconfig-changes.config" ]]; then
        # Replace existing keys rather than appending contradictory definitions.
        awk '
            function key(s) { sub(/^# /,"",s); sub(/=.*/,"",s); sub(/ is not set$/,"",s); return s }
            FNR == NR { changed[key($0)]=1; next }
            !($0 ~ /^CONFIG_.*=/ || $0 ~ /^# CONFIG_.* is not set$/) || !(key($0) in changed) { print }
        ' "$OUT/menuconfig-changes.config" "$CONFIG_DIR/qpi_m2_linux.config" > "$OUT/.fragment-new"
        cat "$OUT/menuconfig-changes.config" >> "$OUT/.fragment-new"
        cat "$OUT/.fragment-new" > "$CONFIG_DIR/qpi_m2_linux.config"
        rm -f "$OUT/.fragment-new"
        # The changed fragment is synced and regenerated on the next build.
        rm -f "$OUT/.qpi-config.sha256"
    fi
    echo "[OK] 配置改动已保存到 kernel/arch/arm64/configs/qpi_m2_linux.config，请随代码提交。"
    exit 0
fi
targets=(Image "rockchip/$DTS.dtb")
if grep -q '^CONFIG_MODULES=y$' "$OUT/.config"; then targets+=(modules); fi
kmake -j"${JOBS:-$(nproc)}" "${targets[@]}"
# Install into a generated overlay, never the Debian kernel tree or baseline.
MODULE_OVERLAY="$OUT/rootfs-overlay"
MODULE_STAGE="$(mktemp -d "$OUT/.modules.XXXXXX")"
trap 'rm -rf "$MODULE_STAGE"' EXIT
mkdir -p "$MODULE_STAGE/lib/modules"
if grep -q '^CONFIG_MODULES=y$' "$OUT/.config"; then
    kmake modules_install INSTALL_MOD_PATH="$MODULE_STAGE" INSTALL_MOD_STRIP=1 DEPMOD=true
fi
find "$MODULE_STAGE/lib/modules" -type l \( -name build -o -name source \) -delete
if grep -q '^CONFIG_MODULES=y$' "$OUT/.config" && grep -q '^CONFIG_AIC_WLAN_SUPPORT=[ym]$' "$OUT/.config"; then
    # 350V01's startup scripts insmod these flat paths rather than modprobe.
    for module in aic8800_bsp aic8800_fdrv aic8800_btlpm; do
        module_path="$OUT/drivers/net/wireless/aic8800/$module/$module.ko"
        [[ -s "$module_path" ]] || fail "未生成配套 Wi-Fi/BT 模块: $module_path"
        install -m 0644 "$module_path" "$MODULE_STAGE/lib/modules/$module.ko"
    done
fi
if ! grep -q '^CONFIG_MODULES=y$' "$OUT/.config"; then
    echo '[WARN] 已关闭 CONFIG_MODULES，基线依赖 insmod 的 Wi-Fi/BT 不可用。'
elif command -v depmod >/dev/null; then
    depmod -b "$MODULE_STAGE" "$(cat "$OUT/include/config/kernel.release")"
else
    echo '[WARN] 未找到 depmod（kmod）；已安装模块，但未生成 modules.dep。'
fi
rm -rf "$MODULE_OVERLAY"
mv "$MODULE_STAGE" "$MODULE_OVERLAY"
trap - EXIT
[[ -x "$OUT/scripts/resource_tool" ]] || fail '内核构建未生成 scripts/resource_tool'
(
    cd "$OUT"
    resources=("arch/arm64/boot/dts/rockchip/$DTS.dtb")
    for logo in quectel_720p.bmp quectel_720p_kernel.bmp; do
        [[ ! -f "$KERNEL/$logo" ]] || resources+=("$KERNEL/$logo")
    done
    "$OUT/scripts/resource_tool" "${resources[@]}"
)
sed -e "s~@KERNEL_DTB@~$OUT/arch/arm64/boot/dts/rockchip/$DTS.dtb~" \
    -e "s~@KERNEL_IMG@~$OUT/arch/arm64/boot/Image~" \
    -e "s~@RESOURCE_IMG@~$OUT/resource.img~" \
    "$SDK_TOP/tools/boot/boot-m2-linux.its" > "$OUT/boot.its"
"$SDK_TOP/tools/boot/mkimage" -f "$OUT/boot.its" -E -p 0x800 "$OUT/boot.img"
echo "[OK] M2-Linux boot 镜像: $OUT/boot.img"
echo "[OK] 配套模块 rootfs 覆盖目录: $MODULE_OVERLAY"
echo '上板需同时更新 boot 和配套 rootfs；仅刷 boot 不会更新板端模块。'
if [[ "$ACTION" == all ]]; then
    QPI_M2_LINUX_BOOT_IMAGE="$OUT/boot.img" \
    QPI_M2_LINUX_MODULE_OVERLAY="$MODULE_OVERLAY" \
    QPI_M2_LINUX_DTB="$OUT/arch/arm64/boot/dts/rockchip/$DTS.dtb" \
        bash "$SDK_TOP/tools/build-m2-linux-from-base.sh" all
fi