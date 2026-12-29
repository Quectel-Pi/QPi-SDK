#!/usr/bin/env bash
# ============================================================================
# Quectel PI M2 (RK3576) Kernel SDK - 一键构建脚本
# ============================================================================
# 功能: 编译内核 → 生成 FIT boot.img → 替换底包 boot 分区 → 重新打包 update.img
#
# 用法:
#   ./tools/build-kernel.sh        # 一键构建完整固件
#   ./tools/build-kernel.sh kernel-fit # 编译内核并生成 FIT boot.img
#   ./tools/build-kernel.sh menuconfig
#   ./tools/build-kernel.sh check  # buildenv 内部环境检查
#
# 产物:
#   build/result/update.img   # 可直接烧录的完整固件 (替换了 boot 分区)
#   build/result/boot.img     # 内核 boot 镜像；安全烧录入口仅支持整包
#   build/overlays/           # 编译的设备树 overlays (.dtbo, 写入 U-Boot 与系统使用目录)
#
# 环境变量:
#   TOOLCHAIN_DIR             # 指定工具链目录 (默认自动检测)
#   JOBS                      # 并行编译数 (默认 nproc)
#   QPI_UBOOT_IMAGE           # 显式指定配套 M2 U-Boot；默认使用 base_image/uboot.img
# ============================================================================
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$TOOLS_DIR/.." && pwd)"
KERNEL_DIR="$ROOT_DIR/kernel"
WIFIBT_SOURCE="$KERNEL_DIR/drivers/net/wireless/aic8800"
WIFIBT_FIRMWARE="$ROOT_DIR/external/rkwifibt/firmware/aic/sdio"
BASE_IMAGE_DIR="$ROOT_DIR/prebuilds/debian/base_image"
PACK_TOOL_DIR="$TOOLS_DIR/pack_tools"
BOOT_DIR="$TOOLS_DIR/boot"
WORK_DIR="$ROOT_DIR/build"
IMAGE_DIR="$WORK_DIR/Image"
RESULT_DIR="$WORK_DIR/result"

# --- 板级常量 (来自 M2 Debian defconfig: rockchip_rk3576_quectel_pi_m2_debian_defconfig) ---
DTS_NAME="rk3576-quectel-pi-m2-linux"          # RK_KERNEL_DTS_NAME
DEFCONFIG="rockchip_linux_defconfig"           # RK_KERNEL_CFG
# 与官方 M2 构建 (mk-kernel.sh do_make_kernel_config) 保持一致:
#   芯片级 fragment (POSSIBLE_FRAGMENTS 机制自动发现) → defconfig 声明 → RT → Panfrost
#   - rk3576.config        芯片级配置 (Mali Bifrost 等)
#   - RK_KERNEL_CFG_FRAGMENTS (对齐
#     device/rockchip/.chips/rk3576/rockchip_rk3576_quectel_pi_m2_debian_defconfig):
#       cma.config quectel-pwm-fan.config quectel-container.config
#       quectel-exfat.config quectel-joystick.config
#   - rockchip_rt.config   RT 优化 (关闭温控降频/DMC动态调频/SWAP 等, 官方自动追加)
#   - rockchip_panfrost.config  Debian trixie GNOME-on-Wayland 用主线 Panfrost 替代
#                              libmali 专有驱动 (官方 RK_DEBIAN_TRIXIE 时自动追加),
#                              否则 GNOME 无法用 GBM/KMS 硬件加速 → 界面卡顿
#   - quectel-overlays.config  (当前 SDK 特有: 启用 DT overlay 支持)
#   - quectel-swap.config     (与当前 M2 Debian defconfig 的 POST fragment 对齐)
#
# ⚠️ 不要加 rockchip-debug.config !
#   它会打开 CONFIG_KPROBES / CONFIG_KALLSYMS_ALL / CONFIG_FTRACE 等, 导致内核
#   struct module 布局与官方量产内核不同。rootfs 里 aic8800_bsp.ko 等模块是官方
#   内核编译的预编译产物, 加载时 mod_sysfs_setup 按错误的偏移取字段 → Oops:
#     Unable to handle kernel paging request ...
#     pc : mod_sysfs_setup+0x228/0x67c   Comm: insmod  Modules linked in: aic8800_bsp(O+)
#   因此默认 fragment 必须与官方逐项一致, 需要调试配置请显式用
#   FORCE_DEFCONFIG=1 之外的方式单独验证。
KERNEL_FRAGMENTS_CHIP="rk3576.config"
KERNEL_FRAGMENTS="cma.config quectel-pwm-fan.config quectel-container.config quectel-exfat.config quectel-joystick.config"
KERNEL_FRAGMENTS_RT="rockchip_rt.config"
KERNEL_FRAGMENTS_GPU="rockchip_panfrost.config"
# 官方配置之后追加 SDK 本地 overlay 定制，不引入调试结构布局差异。
KERNEL_FRAGMENTS_SDK="quectel-overlays.config"
KERNEL_FRAGMENTS_POST="quectel-swap.config"
# 完整 merge 集合 (顺序与官方一致: 后 merge 的生效)
KERNEL_FRAGMENTS_ALL="$KERNEL_FRAGMENTS_CHIP $KERNEL_FRAGMENTS $KERNEL_FRAGMENTS_RT $KERNEL_FRAGMENTS_GPU $KERNEL_FRAGMENTS_SDK $KERNEL_FRAGMENTS_POST"
FIT_ITS="boot-debian.its"                      # RK_BOOT_FIT_ITS_NAME

JOBS="${JOBS:-$(nproc)}"

# ----------------------------------------------------------------------------
# 颜色输出
# ----------------------------------------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
log_info() { echo -e "${CYAN}[INFO]${NC} $1"; }
log_ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_err()  { echo -e "${RED}[ERROR]${NC} $1"; }

# 两个 Debian 入口使用同一锁。子进程只继承 FD，不以环境标记绕锁。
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
    # 同一个 open-file-description 可重入；伪造但未持锁的 FD 仍须真正取得锁。
    flock -n -x 9 || { log_err "已有 Debian 内核/rootfs 任务运行" >&2; return 1; }
    export QPI_DEBIAN_LOCK_FD=9
}

# ----------------------------------------------------------------------------
# 片段过滤: 只返回 kernel/arch/arm64/configs/ 下真实存在的片段
#   发布 SDK 必须提供完整配置片段，缺失时中止，不能默默丢掉功能。
# ----------------------------------------------------------------------------
resolve_kernel_fragments() {
    local cfgdir="$KERNEL_DIR/arch/arm64/configs" f
    local out="" skipped=""
    for f in $KERNEL_FRAGMENTS_ALL; do
        if [ -f "$cfgdir/$f" ]; then
            out="$out $f"
        else
            skipped="$skipped $f"
        fi
    done
    if [ -n "$skipped" ]; then
        log_err "缺少必需配置片段:$skipped" >&2
        return 1
    fi
    echo "$out"
}

# ----------------------------------------------------------------------------
# 工具链自动检测
#   优先: $TOOLCHAIN_DIR
#   其次: SDK 内 toolchain/
# ----------------------------------------------------------------------------
find_toolchain() {
    local tc=""
    if [ -n "${TOOLCHAIN_DIR:-}" ]; then
        tc="$TOOLCHAIN_DIR"
    elif [ -d "$ROOT_DIR/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu" ]; then
        tc="$ROOT_DIR/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu"
    fi

    if [ -z "$tc" ] || [ ! -x "$tc/bin/aarch64-none-linux-gnu-gcc" ]; then
        log_err "未找到 aarch64 交叉编译工具链!" >&2
        echo "  请通过以下任一方式提供:" >&2
        echo "    1. export TOOLCHAIN_DIR=<工具链目录>" >&2
        echo "    2. 将工具链放入 $ROOT_DIR/toolchains/" >&2
        return 1
    fi
    echo "$tc"
}

# 内核 DTB 同时供 U-Boot 显示驱动使用，不能只校验 Linux 内核。
resolve_uboot_image() {
    local image="${QPI_UBOOT_IMAGE:-}"
    if [ -n "${QPI_UBOOT_IMAGE:-}" ]; then
        image="$QPI_UBOOT_IMAGE"
    elif [ -f "$BASE_IMAGE_DIR/uboot.img" ]; then
        # Keep U-Boot paired with the rootfs/package-file currently being built.
        # tools/boot/uboot-m2.img is a verified fallback for older base packages.
        image="$BASE_IMAGE_DIR/uboot.img"
    elif [ -f "$BOOT_DIR/uboot-m2.img" ]; then
        image="$BOOT_DIR/uboot-m2.img"
    fi
    [ -n "$image" ] && [ -f "$image" ] || {
        log_err "缺少配套 U-Boot: ${image:-<未指定且无可用默认镜像>}" >&2
        return 1
    }
    realpath "$image"
}

check_uboot_compatibility() {
    local image="$1" dtb="$2" identifiers rootfs_qpi_config
    command -v strings >/dev/null 2>&1 || { log_err "缺少 strings (binutils)"; return 1; }
    identifiers="$(strings "$image")"
    # 这是必要条件检查，不等于硬件验收或完整的二进制认证。
    if ! grep -Fq 'rk3576-quectel-pi-m2' <<<"$identifiers"; then
        log_err "U-Boot 未包含 M2 板型标识: $image"
        return 1
    fi
    if [ "$image" = "$BOOT_DIR/uboot-m2.img" ]; then
        (cd "$BOOT_DIR" && sha256sum -c uboot-m2.img.sha256) || return 1
    fi
    if [ -f "$dtb" ] && grep -aq 'waveshare,m2-auto-panel' "$dtb"; then
        local compatible
        for compatible in waveshare,m2-auto-panel waveshare,m2-auto-backlight; do
            if ! grep -Fq "$compatible" <<<"$identifiers"; then
                log_err "拒绝打包: DTB 启用自动识屏，但 U-Boot 不支持 $compatible"
                log_err "请使用 tools/boot/uboot-m2.img 或显式指定经验证的 QPI_UBOOT_IMAGE"
                return 1
            fi
        done
    fi
    # 新版 qpi-config 用 can0.enabled 标记；仅与实现启动期加载的 U-Boot 配套。
    if [ -s "$BASE_IMAGE_DIR/rootfs.img" ]; then
        rootfs_qpi_config="$(debugfs -R 'cat /usr/sbin/qpi-config' "$BASE_IMAGE_DIR/rootfs.img" 2>/dev/null || true)"
        if grep -Fq 'can0.enabled' <<<"$rootfs_qpi_config"; then
            for required in qpi_apply_can0_enable can0.enabled qpi-config/overlays; do
                if ! grep -Fq "$required" <<<"$identifiers"; then
                    log_err "rootfs qpi-config 支持 CAN0 标记，但 U-Boot 缺少 $required: $image"
                    log_err "请使用与 rootfs 同包的 base_image/uboot.img 或显式指定兼容 QPI_UBOOT_IMAGE"
                    return 1
                fi
            done
        fi
    fi
}

check_env() {
    [ -d "$KERNEL_DIR" ] || { log_err "缺少内核源码目录: $KERNEL_DIR"; return 1; }
    [ -d "$BASE_IMAGE_DIR" ] || { log_err "缺少底包目录: $BASE_IMAGE_DIR"; return 1; }
    ensure_package_file || return 1;
    [ -f "$BASE_IMAGE_DIR/package-file" ] || { log_err "缺少 $BASE_IMAGE_DIR/package-file"; return 1; }
    [ -x "$PACK_TOOL_DIR/afptool" ] || { log_err "缺少 $PACK_TOOL_DIR/afptool"; return 1; }
    [ -x "$PACK_TOOL_DIR/rkImageMaker" ] || { log_err "缺少 $PACK_TOOL_DIR/rkImageMaker"; return 1; }
    [ -f "$BOOT_DIR/$FIT_ITS" ] || { log_err "缺少 $BOOT_DIR/$FIT_ITS"; return 1; }
    [ -x "$BOOT_DIR/mkimage" ] || { log_err "缺少 $BOOT_DIR/mkimage (U-Boot FIT 打包工具)"; return 1; }
    [ -f "$WIFIBT_SOURCE/Makefile" ] || { log_err "缺少内核树 AIC8800 驱动源码: $WIFIBT_SOURCE"; return 1; }
    [ -d "$WIFIBT_FIRMWARE/aic8800D80" ] || { log_err "缺少配套 SDIO 固件: $WIFIBT_FIRMWARE"; return 1; }
    return 0
}

build_wifibt() {
    local tc="$1" driver="$WIFIBT_SOURCE" module
    [ -f "$KERNEL_DIR/Module.symvers" ] && [ -f "$KERNEL_DIR/.config" ] \
        || { log_err "请先配置并编译内核，再构建 AIC8800 模块"; return 1; }
    # 唯一源码位于 kernel/drivers/net/wireless/aic8800；复用当前内核配置和符号表。
    log_info "编译内核树中的 M2 AIC8800 WiFi/BT 驱动"
    make -C "$KERNEL_DIR" -j"$JOBS" M="$driver" \
        ARCH=arm64 CROSS_COMPILE="$tc/bin/aarch64-none-linux-gnu-" modules
    for module in aic8800_bsp aic8800_fdrv aic8800_btlpm; do
        [ -s "$driver/$module/$module.ko" ] \
            || { log_err "内核树模块未生成: $module"; return 1; }
    done
}

# ----------------------------------------------------------------------------
# 兜底: 生成 package-file
#   afptool -pack 依赖底包目录里的 package-file (分区名 → 文件名映射)。
#   官方「Quectel_Pi_M2编译资源包」通常不带该文件 (它原本在 output/update/Image/
#   下)，因此用 gen-package-file 按 parameter.txt 生成并检查缺失分区。
#   已有清单只读验证映射；仅缺失清单时允许初始化，不覆盖已有内容。
# ----------------------------------------------------------------------------
ensure_package_file() {
    local pf="$BASE_IMAGE_DIR/package-file" expected name file
    [[ -f "$BASE_IMAGE_DIR/parameter.txt" && -s "$BASE_IMAGE_DIR/parameter.txt" && ! -L "$BASE_IMAGE_DIR/parameter.txt" ]] &&
        grep -q '^CMDLINE:.*mtdparts=' "$BASE_IMAGE_DIR/parameter.txt" || {
        log_err "parameter.txt 缺失/不是普通文件/缺少分区表"; return 1;
    }
    expected="$(bash "$TOOLS_DIR/gen-package-file.sh" --dir "$BASE_IMAGE_DIR" --print)" || {
        log_err "必需文件或非保留分区镜像缺失，不能生成完整清单"; return 1;
    }
    # 检查生成器要求的所有实际输入，不让已有清单绕过缺分区状态。
    while read -r name file _; do
        [[ -n "$name" && "$name" != \#* && "$file" != RESERVED && "$name" != package-file ]] || continue
        [[ -f "$BASE_IMAGE_DIR/$file" && -s "$BASE_IMAGE_DIR/$file" && ! -L "$BASE_IMAGE_DIR/$file" ]] || {
            log_err "分区输入缺失/为空/不是普通文件: $file"; return 1;
        }
    done <<< "$expected"
    if [[ ! -e "$pf" && ! -L "$pf" ]]; then
        log_warn "缺少 $pf，使用分区清单生成器初始化"
        printf '%s\n' "$expected" > "$pf" || return 1
        log_ok "已生成 $pf"
    fi
    [[ -f "$pf" && -s "$pf" && ! -L "$pf" ]] || { log_err "清单为空/不是普通文件: $pf"; return 1; }
    # 只读比较现有清单；忽略注释、排版和顺序，保留输入原文。
    cmp -s <(awk 'NF && $1 !~ /^#/ {print $1, $2}' "$pf" | LC_ALL=C sort) \
        <(awk 'NF && $1 !~ /^#/ {print $1, $2}' <<< "$expected" | LC_ALL=C sort) || {
        log_err "已有 package-file 与 parameter.txt 分区映射不一致（未修改底包）"; return 1;
    }
    return 0
}

# ----------------------------------------------------------------------------
# [1/4] 编译内核: defconfig + fragments → make <dts>.img
#   产物: arch/arm64/boot/Image, resource.img, boot.img(传统格式), zboot.img
# ----------------------------------------------------------------------------
build_kernel() {
    local tc="$1"
    local frags
    frags="$(resolve_kernel_fragments)" || return 1
    log_info "[1/4] 编译内核 ($DTS_NAME.img, -j$JOBS)"
    log_info "      defconfig: $DEFCONFIG +$frags"

    export ARCH=arm64
    export CROSS_COMPILE="$tc/bin/aarch64-none-linux-gnu-"
    export PATH="$tc/bin:$PATH"

    cd "$KERNEL_DIR"

    # 保留用户定制配置: 已存在 .config 时不覆盖 (menuconfig 修改可保留)
    # 如需强制恢复默认: FORCE_DEFCONFIG=1 ./tools/build-kernel.sh 或 make defconfig
    if [ -f .config ] && [ -z "${FORCE_DEFCONFIG:-}" ]; then
        log_info "检测到现有 .config, 保留定制配置"
        log_info "      (如需恢复默认: FORCE_DEFCONFIG=1 ./tools/build-kernel.sh 或 make defconfig)"
    else
        make "$DEFCONFIG" $frags
    fi
    make -j"$JOBS" "$DTS_NAME.img"

    # 校验产物
    [ -f "arch/arm64/boot/Image" ] || { log_err "内核编译失败: Image 未生成"; return 1; }
    [ -f "arch/arm64/boot/dts/rockchip/$DTS_NAME.dtb" ] || { log_err "内核编译失败: DTB 未生成"; return 1; }
    [ -f "resource.img" ] || { log_err "内核编译失败: resource.img 未生成"; return 1; }
    log_ok "内核编译完成: Image/Image.lz4/resource.img/dtb 已生成"

    # 编译内建设备树 overlays (dts/rockchip/ 下 Makefile 声明的 *.dtbo)
    local OV_SRC_DIR="$KERNEL_DIR/arch/arm64/boot/dts/rockchip"
    local OV_DTC="$KERNEL_DIR/scripts/dtc/dtc"
    local ov_targets
    ov_targets="$(cd "$OV_SRC_DIR" && grep -h 'dtb-.*+=' Makefile 2>/dev/null | grep -o '[a-z0-9_-]*\.dtbo' | sort -u)"
    if [ -n "$ov_targets" ] && [ -x "$OV_DTC" ]; then
        log_info "编译内建设备树 overlays (dtc)"
        local ov_n=0
        while IFS= read -r dtbo; do
            local dts="${dtbo%.dtbo}.dts"
            if [ -f "$OV_SRC_DIR/$dts" ]; then
                "$OV_DTC" -@ -I dts -O dtb -o "$OV_SRC_DIR/$dtbo" "$OV_SRC_DIR/$dts" \
                    || { log_err "overlay 编译失败: $dts"; return 1; }
                ov_n=$((ov_n+1))
            fi
        done <<< "$ov_targets"
        log_ok "内建设备树 overlays 编译完成: $ov_n 个 .dtbo"
    elif [ -n "$ov_targets" ]; then
        log_warn "内核 dtc 不存在: $OV_DTC (跳过内建 overlays)"
    else
        log_warn "内核 Makefile 未声明任何 .dtbo overlay"
    fi
    build_wifibt "$tc"
}

# ----------------------------------------------------------------------------
# [2/4] 按 Debian FIT 格式重新打包 boot.img
#   对齐官方 mk-fitimage.sh: mkimage -f boot-debian.its -E -p 0x800 boot.img
# ----------------------------------------------------------------------------
make_fit_boot() {
    log_info "[2/4] 按 Debian FIT 格式重新打包 boot.img"

    cd "$KERNEL_DIR"
    local kernel_img="$(realpath arch/arm64/boot/Image)"
    local kernel_dtb="$(realpath arch/arm64/boot/dts/rockchip/$DTS_NAME.dtb)"
    local resource_img="$(realpath resource.img)"
    local boot_img="$(realpath boot.img)"
    local tmp_its="$(mktemp)"

    cp "$BOOT_DIR/$FIT_ITS" "$tmp_its"
    sed -i -e "s~@KERNEL_DTB@~$kernel_dtb~" \
           -e "s~@KERNEL_IMG@~$kernel_img~" \
           -e "s~@RESOURCE_IMG@~$resource_img~" \
           -e "s~@RAMDISK_IMG@~$resource_img~" "$tmp_its"

    "$BOOT_DIR/mkimage" -f "$tmp_its" -E -p 0x800 "$boot_img"
    rm -f "$tmp_its"

    [ -f "$boot_img" ] || { log_err "FIT 打包失败: boot.img 未生成"; return 1; }
    log_ok "FIT boot.img 生成完成: $boot_img ($(du -h "$boot_img" | cut -f1))"
}

# ----------------------------------------------------------------------------
# [3/4] 组装 Image 目录 (替换 boot 分区)
#   对齐官方 mk-updateimg.sh: ln -rsf 底包 → 替换 boot.img
# ----------------------------------------------------------------------------
write_rootfs_file() {
    local image="$1" source="$2" destination="$3" verify
    verify="$(mktemp)"
    # debugfs 的 write 不覆盖已有文件，且部分错误仍返回 0；必须删除旧文件并回读校验。
    debugfs -w -R "rm $destination" "$image" </dev/null >/dev/null 2>&1 || true
    debugfs -w -R "write $source $destination" "$image" </dev/null >/dev/null 2>&1
    debugfs -R "dump $destination $verify" "$image" </dev/null >/dev/null 2>&1
    if ! cmp -s "$source" "$verify"; then
        rm -f "$verify"
        log_err "rootfs 写入校验失败: $destination"
        return 1
    fi
    rm -f "$verify"
}

assemble_image_dir() {
    local app_overlay="${OVERLAY_DIR:-$ROOT_DIR/overlay/overlay-debian}"
    app_overlay="$(realpath -m "$app_overlay")" || return 1
    # 在删除旧产物之前先校验选中的启动固件。
    local uboot_image
    uboot_image="$(resolve_uboot_image)" || return 1
    check_uboot_compatibility "$uboot_image" \
        "$KERNEL_DIR/arch/arm64/boot/dts/rockchip/$DTS_NAME.dtb" || return 1
    log_info "[3/5] 组装 Image 目录 (替换 boot 分区)"

    rm -rf "$IMAGE_DIR" "$RESULT_DIR"
    mkdir -p "$IMAGE_DIR" "$RESULT_DIR"
    cd "$IMAGE_DIR"

    # 底包全量链接进来 (符号链接, 不拷贝 6GB rootfs)
    ln -rsf "$BASE_IMAGE_DIR"/* .
    rm -f update.img update.raw.img boot.img

    # 只覆盖工作目录链接，不写穿底包 uboot.img。
    rm -f uboot.img
    cp "$uboot_image" uboot.img
    log_ok "已选择配套 M2 U-Boot: $uboot_image"

    # 替换为刚编译的 FIT boot.img; 没有则沿用底包 boot.img (供 pack 纯打包使用)
    if [ -f "$KERNEL_DIR/boot.img" ]; then
        cp -f "$KERNEL_DIR/boot.img" boot.img
        log_ok "Image 目录就绪: boot.img 已替换 ($(du -h boot.img | cut -f1))"
    else
        [ -f "$BASE_IMAGE_DIR/boot.img" ] || { log_err "底包也缺少 boot.img"; return 1; }
        ln -rsf "$BASE_IMAGE_DIR/boot.img" boot.img
        log_warn "未找到 $KERNEL_DIR/boot.img, 沿用底包 boot.img ($(du -h boot.img 2>/dev/null | cut -f1))"
    fi

    # 使用内核树中唯一的 AIC8800 源码构建的三个模块。
    local modules=() module
    if [ -f "$KERNEL_DIR/boot.img" ]; then
        for module in aic8800_bsp aic8800_fdrv aic8800_btlpm; do
            local ko="$WIFIBT_SOURCE/$module/$module.ko"
            [ -f "$ko" ] || { log_err "缺少配套 WiFi/BT 模块: $ko，请先编译内核"; return 1; }
            modules+=("$ko")
        done
    fi

    # 写入 overlays 和配套模块到 rootfs 工作副本，底包只读。
    local ov_src="$WORK_DIR/overlays"
    if [ "${#modules[@]}" -gt 0 ] || { [ -d "$ov_src" ] && compgen -G "$ov_src/*.dtbo" >/dev/null; }; then
        command -v debugfs >/dev/null 2>&1 || { log_err "需要 debugfs 才能写入 overlays"; return 1; }
        # 复制 rootfs 工作副本，用户 overlay 在模块安装后应用。
        cp --reflink=auto --remove-destination -T rootfs.img "$WORK_DIR/rootfs-overlay.img"
        # /boot/overlays 供系统侧查看；配套 U-Boot 从 /usr/share/qpi-config/overlays 加载启动期 overlay。
        debugfs -w -R "mkdir /boot" "$WORK_DIR/rootfs-overlay.img" < /dev/null > /dev/null 2>&1 || true
        debugfs -w -R "mkdir /boot/overlays" "$WORK_DIR/rootfs-overlay.img" < /dev/null > /dev/null 2>&1 || true
        debugfs -w -R "mkdir /usr/share" "$WORK_DIR/rootfs-overlay.img" < /dev/null > /dev/null 2>&1 || true
        debugfs -w -R "mkdir /usr/share/qpi-config" "$WORK_DIR/rootfs-overlay.img" < /dev/null > /dev/null 2>&1 || true
        debugfs -w -R "mkdir /usr/share/qpi-config/overlays" "$WORK_DIR/rootfs-overlay.img" < /dev/null > /dev/null 2>&1 || true
        for dtbo in "$ov_src"/*.dtbo; do
            [ -f "$dtbo" ] || continue
            write_rootfs_file "$WORK_DIR/rootfs-overlay.img" "$dtbo" "/boot/overlays/$(basename "$dtbo")"
            write_rootfs_file "$WORK_DIR/rootfs-overlay.img" "$dtbo" "/usr/share/qpi-config/overlays/$(basename "$dtbo")"
            log_info "  overlay 已写入并校验: $(basename "$dtbo")"
        done
        debugfs -w -R "mkdir /usr/lib/modules" "$WORK_DIR/rootfs-overlay.img" </dev/null >/dev/null 2>&1 || true
        for module in "${modules[@]}"; do
            write_rootfs_file "$WORK_DIR/rootfs-overlay.img" "$module" "/usr/lib/modules/$(basename "$module")"
            log_info "  配套模块已写入并校验: $(basename "$module")"
        done
        if [ "${#modules[@]}" -gt 0 ]; then
            # 官方 post-wifibt.sh 将 sdio/*/* 平铺到 /lib/firmware；Debian /lib -> usr/lib。
            debugfs -w -R "mkdir /usr/lib/firmware" "$WORK_DIR/rootfs-overlay.img" </dev/null >/dev/null 2>&1 || true
            local firmware count=0
            for firmware in "$WIFIBT_FIRMWARE"/*/*; do
                [ -f "$firmware" ] || continue
                write_rootfs_file "$WORK_DIR/rootfs-overlay.img" "$firmware" "/usr/lib/firmware/$(basename "$firmware")"
                count=$((count + 1))
            done
            [ "$count" -gt 0 ] || { log_err "没有可安装的配套 SDIO 固件"; return 1; }
            log_ok "已安装并逐个回读校验 $count 个配套 SDIO 固件文件"
        fi
        local rc=0
        e2fsck -f -y "$WORK_DIR/rootfs-overlay.img" > /dev/null 2>&1 || rc=$?
        [ "$rc" -lt 4 ] || { log_err "e2fsck 发现未修复错误 ($rc)"; return 1; }
        rm -f rootfs.img
        cp -f "$WORK_DIR/rootfs-overlay.img" rootfs.img
        log_ok "overlays 已写入 rootfs /boot/overlays 与 /usr/share/qpi-config/overlays (底包未污染)"
    else
        log_info "跳过 overlays 写入 (无 .dtbo 产物)"
    fi

    # 用户覆盖和删除必须最后执行，避免模块/固件安装恢复已删除的路径。
    local app_entries=""
    if [ -d "$app_overlay" ]; then
        app_entries="$(find "$app_overlay" -mindepth 1 \
            \( -type f -o -type l -o -type d \) \
            ! -path "$app_overlay/README.md" ! -name '*.dts' ! -name '*.dtbo' -printf x -quit)" || return 1
    fi
    if [ -n "$app_entries" ]; then
        log_info "应用 Debian 用户文件、软链接和删除清单 ..."
        if ! OVERLAY_DIR="$app_overlay" "$TOOLS_DIR/build-rootfs.sh" apply "$IMAGE_DIR/rootfs.img"; then
            log_err "应用层 overlay 写入或删除校验失败"
            return 1
        fi
        rm -f rootfs.img
        cp --reflink=auto "$WORK_DIR/rootfs-overlay.img" rootfs.img
        log_ok "用户 overlay 已写入最终 rootfs (底包未污染)"
    else
        log_info "跳过应用层 overlay ($app_overlay 下无 rootfs 定制输入)"
    fi
}

# ----------------------------------------------------------------------------
# [4/5] 重新打包 update.img
#   对齐官方 mk-updateimg.sh: afptool -pack → rkImageMaker -RK3576
# ----------------------------------------------------------------------------
pack_update_img() {
    log_info "[4/5] 重新打包 update.img"

    cd "$IMAGE_DIR"
    local tag="RK$(dd if=MiniLoaderAll.bin bs=1 count=4 skip=21 status=none | rev)"
    log_info "      TAG=$tag, afptool -pack ..."

    "$PACK_TOOL_DIR/afptool" -pack ./ "$RESULT_DIR/update.raw.img"
    "$PACK_TOOL_DIR/rkImageMaker" "-$tag" MiniLoaderAll.bin \
        "$RESULT_DIR/update.raw.img" "$RESULT_DIR/update.img" \
        -os_type:androidos

    [ -f "$RESULT_DIR/update.img" ] || { log_err "打包失败: update.img 未生成"; return 1; }
    cp -f boot.img "$RESULT_DIR/boot.img"
    cp -f uboot.img "$RESULT_DIR/uboot.img"

    log_ok "打包完成!"
    echo
    echo "======================================================"
    echo " 产物:"
    echo "   $RESULT_DIR/update.img  完整固件 ($(du -h "$RESULT_DIR/update.img" | cut -f1))"
    echo "   $RESULT_DIR/boot.img    单独内核镜像 ($(du -h "$RESULT_DIR/boot.img" | cut -f1))"
    echo "======================================================"
}

# ----------------------------------------------------------------------------
# [3/5] 编译设备树 overlays
#   来源: overlay/overlay-debian/*.dts (一级目录) + kernel overlay 目录
#   产物: build/result/overlays/*.dtbo (打包时写入 rootfs 的系统与 U-Boot overlay 目录)
# ----------------------------------------------------------------------------
build_overlays() {
    log_info "[3/5] 编译设备树 overlays"

    local SRC_DIR="$ROOT_DIR/overlay/overlay-debian"
    local KERNEL_OV_DIR="$KERNEL_DIR/arch/arm64/boot/dts/rockchip"
    # 独立输出目录 (不被 assemble_image_dir 的 rm -rf RESULT_DIR 影响)
    local OUT_DIR="$WORK_DIR/overlays"
    mkdir -p "$OUT_DIR"
    rm -f "$OUT_DIR"/*.dtbo 2>/dev/null || true

    local n=0

    # 1) overlay/overlay-debian/ 下的 .dts
    if [ -d "$SRC_DIR" ]; then
        for dts in "$SRC_DIR"/*.dts; do
            [ -f "$dts" ] || continue
            local base
            base="$(basename "$dts" .dts)"
            log_info "  overlay: $base.dts"
            # 用 dtc 编译 (先检查系统 dtc, 否则用内核 scripts/dtc)
            local dtc_bin
            dtc_bin="$(command -v dtc || true)"
            if [ -z "$dtc_bin" ] && [ -x "$KERNEL_DIR/scripts/dtc/dtc" ]; then
                dtc_bin="$KERNEL_DIR/scripts/dtc/dtc"
            fi
            if [ -z "$dtc_bin" ]; then
                log_err "未找到 dtc (device tree compiler)。安装: sudo apt install device-tree-compiler"
                return 1
            fi
            "$dtc_bin" -@ -I dts -O dtb -o "$OUT_DIR/$base.dtbo" "$dts" \
                || { log_err "overlay 编译失败: $dts"; return 1; }
            n=$((n+1))
        done
    fi

    # 2) 只复制当前 Makefile 声明的 M2 overlay，避免打包历史残留产物。
    if [ -d "$KERNEL_OV_DIR" ]; then
        local name
        while IFS= read -r name; do
            [ -n "$name" ] || continue
            local dtbo="$KERNEL_OV_DIR/$name"
            [ -f "$dtbo" ] || { log_err "缺少 $name，请先编译内核"; return 1; }
            cp -f "$dtbo" "$OUT_DIR/"
            n=$((n+1))
        done < <(grep -oE 'rk3576-quectel-pi-m2-[a-z0-9_-]+\.dtbo' "$KERNEL_OV_DIR/Makefile" | sort -u)
    fi

    if [ "$n" -eq 0 ]; then
        log_warn "没有可编译的 overlays (overlay/overlay-debian/*.dts 为空, 内核无 .dtbo 产物)"
    else
        log_ok "overlays 编译完成: $OUT_DIR ($n 个 .dtbo)"
    fi
}

cmd_menuconfig() {
    local tc
    tc="$(find_toolchain)" || return 1
    export ARCH=arm64
    export CROSS_COMPILE="$tc/bin/aarch64-none-linux-gnu-"
    export PATH="$tc/bin:$PATH"

    cd "$KERNEL_DIR"
    # 首次进入自动加载默认配置 (与官方 M2 一致的完整 fragment 集合)
    local frags
    frags="$(resolve_kernel_fragments)" || return 1
    [ -f .config ] || make "$DEFCONFIG" $frags
    make menuconfig

    log_ok "menuconfig 配置已保存到 kernel/.config"
    echo "  下次 ./tools/build-kernel.sh 或 make 会保留此配置 (增量编译)"
    echo "  固化修改: make savedefconfig 生成精简 defconfig"
}

main() {
    local mode="${1:-all}"
    case "$mode" in
        all|check|menuconfig|kernel-fit) acquire_debian_lock || exit 1 ;;
    esac
    check_env || exit 1

    case "$mode" in
        check)
            local tc
            tc="$(find_toolchain)" || exit 1
            local uboot_image
            uboot_image="$(resolve_uboot_image)" || exit 1
            check_uboot_compatibility "$uboot_image" \
                "$KERNEL_DIR/arch/arm64/boot/dts/rockchip/$DTS_NAME.dtb" || exit 1
            log_ok "工具链: $tc"
            log_ok "配套 U-Boot: $uboot_image"
            log_ok "环境检查通过 (内核源码/底包/打包工具/FIT工具 均就绪)"
            ;;
        menuconfig)
            cmd_menuconfig
            ;;
        kernel-fit)
            local tc
            tc="$(find_toolchain)" || exit 1
            build_kernel "$tc"
            make_fit_boot
            ;;
        all)
            local tc
            tc="$(find_toolchain)" || exit 1
            build_kernel "$tc"
            make_fit_boot
            build_overlays
            assemble_image_dir
            pack_update_img
            ;;
        *)
            log_err "未知命令: $mode (支持: all | check | menuconfig | kernel-fit)"
            exit 1
            ;;
    esac
}

main "$@"
