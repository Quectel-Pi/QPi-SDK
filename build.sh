#!/usr/bin/env bash
#
# Quectel M2 SDK 构建入口（source 后直接使用）
#
# 用法:
#   source build.sh
#   newapp <应用名> [模板]     # 从模板创建应用
#   buildapp <应用目录>        # 交叉编译应用
#   buildkernel / buildall     # 编译内核 / 完整固件
#   buildrootfs                # 应用 overlay 到 rootfs
#
# 命令帮助: buildhelp

_qpi_build_is_sourced() {
    [ "${BASH_SOURCE[0]}" != "$0" ]
}

QPI_SDK_TOPDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export QPI_SDK_TOPDIR
export TOPDIR="$QPI_SDK_TOPDIR"

# ---------------------------------------------------------------------------
# 应用交叉编译环境变量
# ---------------------------------------------------------------------------
export QPI_SYSROOT="$(realpath -m "${QPI_SYSROOT:-$QPI_SDK_TOPDIR/prebuilds/debian-sysroot}")"
export SYSROOT="$QPI_SYSROOT"
export CMAKE_TOOLCHAIN_FILE="$QPI_SDK_TOPDIR/tools/cmake/aarch64-m2-debian-toolchain.cmake"
export ARCH="arm64"

# --- M2 Debian 应用工具链自动检测 ---
# M2 Debian defconfig 使用 RK_DEBIAN_TRIXIE=y, rootfs.img 为 Debian trixie
# (glibc 2.41). SDK 自带 Linaro aarch64-none-linux-gnu binutils 2.36 无法链接
# trixie glibc 的 .relr.dyn 段; 官方源码树内的 13.2 是 aarch64-none-elf,
# 只能用于 bare-metal, 不能编译 Linux 用户态程序。
#
# 因此应用 SDK 默认使用 rootfs 内自带的 Debian GCC 14/binutils 2.44, 通过
# qemu wrapper 在 x86 主机上运行; 内核编译仍由 tools/build-kernel.sh 使用
# 官方 Linaro 10.3 工具链。
# 优先级:
#   1. 用户显式指定的 QPI_CROSS_COMPILE
#   2. SDK 内置 rootfs 工具链 wrapper: aarch64-linux-gnu-
#   3. 宿主 aarch64-linux-gnu- (兜底)
#   4. SDK 自带 aarch64-none-linux-gnu- (仅适合旧 sysroot/内核, 不推荐编 app)
ROOTFS_TOOLCHAIN="$QPI_SDK_TOPDIR/toolchains/m2-debian-rootfs-toolchain"
SDK_TOOLCHAIN="$QPI_SDK_TOPDIR/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu"
if [ -n "${QPI_CROSS_COMPILE:-}" ]; then
    export TOOLCHAIN=""
    export CROSS_COMPILE="$QPI_CROSS_COMPILE"
elif [ -x "$ROOTFS_TOOLCHAIN/bin/aarch64-linux-gnu-gcc" ]; then
    export TOOLCHAIN="$ROOTFS_TOOLCHAIN"
    export CROSS_COMPILE="aarch64-linux-gnu-"
elif command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
    export TOOLCHAIN=""
    export CROSS_COMPILE="aarch64-linux-gnu-"
elif [ -x "$SDK_TOOLCHAIN/bin/aarch64-none-linux-gnu-gcc" ]; then
    export TOOLCHAIN="$SDK_TOOLCHAIN"
    export CROSS_COMPILE="aarch64-none-linux-gnu-"
else
    echo "[build.sh] 警告: 未找到可用 aarch64 交叉编译器"
    export TOOLCHAIN=""
    export CROSS_COMPILE="aarch64-none-linux-gnu-"
fi
export QPI_TOOLCHAIN="$TOOLCHAIN"

if [ -n "$TOOLCHAIN" ] && [ -d "$TOOLCHAIN/bin" ]; then
    case ":$PATH:" in
        *":$TOOLCHAIN/bin:"*) ;;
        *) export PATH="$TOOLCHAIN/bin:$PATH" ;;
    esac
fi

export CC="${CROSS_COMPILE}gcc"
export CXX="${CROSS_COMPILE}g++"
export CPP="${CROSS_COMPILE}cpp"
export AR="${CROSS_COMPILE}ar"
export AS="${CROSS_COMPILE}as"
export LD="${CROSS_COMPILE}ld"
export NM="${CROSS_COMPILE}nm"
export OBJCOPY="${CROSS_COMPILE}objcopy"
export OBJDUMP="${CROSS_COMPILE}objdump"
export RANLIB="${CROSS_COMPILE}ranlib"
export READELF="${CROSS_COMPILE}readelf"
export STRIP="${CROSS_COMPILE}strip"

export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/aarch64-linux-gnu/pkgconfig:$SYSROOT/usr/share/pkgconfig:$SYSROOT/usr/lib/pkgconfig"
export PKG_CONFIG_PATH="$PKG_CONFIG_LIBDIR"
export CFLAGS="--sysroot=$SYSROOT -I$SYSROOT/usr/include -I$SYSROOT/usr/include/aarch64-linux-gnu"
export CXXFLAGS="$CFLAGS"
export CPPFLAGS="$CFLAGS"
export LDFLAGS="--sysroot=$SYSROOT -B$SYSROOT/usr/lib/aarch64-linux-gnu -L$SYSROOT/usr/lib/aarch64-linux-gnu -L$SYSROOT/lib/aarch64-linux-gnu"

QPI_TEMPLATES_DIR="$QPI_SDK_TOPDIR/docs/templates"
QPI_PROJECTS_DIR="$QPI_SDK_TOPDIR/projects"

_qpi_available_templates() {
    find "$QPI_TEMPLATES_DIR" -mindepth 1 -maxdepth 1 -type d -printf '%f ' 2>/dev/null
}

# ---------------------------------------------------------------------------
# 应用开发
# ---------------------------------------------------------------------------

# 从模板创建新应用: newapp <名称> [模板名]
newapp() {
    local name="${1:-}"
    local template="${2:-hello}"

    if [ -z "$name" ]; then
        echo "用法: newapp <应用名> [模板名]"
        echo "可用模板: $(_qpi_available_templates)"
        return 1
    fi
    case "$name" in
        *[!a-zA-Z0-9_]*) echo "ERROR: 应用名仅限字母/数字/下划线"; return 1 ;;
    esac

    local tpl_dir="$QPI_TEMPLATES_DIR/$template"
    local dst_dir="$QPI_PROJECTS_DIR/$name"
    if [ ! -d "$tpl_dir" ]; then
        echo "ERROR: 模板不存在: $template"
        echo "可用模板: $(_qpi_available_templates)"
        return 1
    fi
    if [ -d "$dst_dir" ]; then
        echo "ERROR: 已存在: $dst_dir"
        return 1
    fi

    mkdir -p "$dst_dir"
    local f
    for f in main.c Makefile CMakeLists.txt; do
        [ -f "$tpl_dir/$f" ] && cp "$tpl_dir/$f" "$dst_dir/"
    done

    # 替换模板占位符: PROJECT_NAME/MESSAGE 用应用名, 其余用 template.json 默认值
    python3 - "$tpl_dir/template.json" "$dst_dir" "$name" <<'PY'
import json, os, sys
tpl_json, dst, name = sys.argv[1:4]
vals = {}
if os.path.isfile(tpl_json):
    for k, v in json.load(open(tpl_json, encoding="utf-8")).get("variables", {}).items():
        d = v.get("default")
        if d is None and v.get("options"):
            o = v["options"][0]
            d = o.get("value", o.get("label")) if isinstance(o, dict) else o
        vals[k] = "" if d is None else str(d)
vals["PROJECT_NAME"] = name
vals["MESSAGE"] = "Hello from " + name
for f in ("main.c", "Makefile", "CMakeLists.txt"):
    p = os.path.join(dst, f)
    if not os.path.isfile(p):
        continue
    s = open(p, encoding="utf-8").read()
    for k, v in vals.items():
        s = s.replace("{{%s}}" % k, v)
    open(p, "w", encoding="utf-8").write(s)
PY

    if grep -rq '{{[A-Z_0-9]*}}' "$dst_dir"; then
        echo "WARN: 仍有未替换占位符:"
        grep -rn '{{[A-Z_0-9]*}}' "$dst_dir"
    fi

    echo "已创建应用: $dst_dir"
    echo "编译: buildapp $dst_dir"
}

# 交叉编译应用: buildapp <目录> (自动识别 Makefile/CMake)
buildapp() {
    local dir="${1:-.}"
    local app_dir
    app_dir="$(cd "$dir" 2>/dev/null && pwd)" || { echo "ERROR: 目录不存在: $dir"; return 1; }

    # 模板目录含占位符，不能直接编译。
    if [[ "$app_dir" == "$QPI_TEMPLATES_DIR"/* ]]; then
        echo "ERROR: 这是模板目录，不能直接编译: $app_dir"
        echo "请先创建应用: newapp <应用名> <模板名>"
        echo "例如: newapp demo_gpio gpio && buildapp $QPI_PROJECTS_DIR/demo_gpio"
        return 1
    fi

    if [ -f "$app_dir/CMakeLists.txt" ] && grep -q '{{PROJECT_NAME}}' "$app_dir/CMakeLists.txt"; then
        echo "ERROR: 检测到未替换占位符 {{PROJECT_NAME}}: $app_dir/CMakeLists.txt"
        echo "请先用 newapp 从模板创建应用后再编译。"
        return 1
    fi
    if [ -f "$app_dir/Makefile" ] && grep -q '{{PROJECT_NAME}}' "$app_dir/Makefile"; then
        echo "ERROR: 检测到未替换占位符 {{PROJECT_NAME}}: $app_dir/Makefile"
        echo "请先用 newapp 从模板创建应用后再编译。"
        return 1
    fi

    if [ -f "$app_dir/CMakeLists.txt" ]; then
        local app_key build_dir
        app_key="$(printf '%s\n' "$app_dir" "$QPI_SYSROOT" "${QPI_CROSS_COMPILE:-default}" | sha256sum | cut -c1-12)"
        build_dir="$QPI_SDK_TOPDIR/build/debian/apps/$(basename "$app_dir")-$app_key"
        echo "[INFO] Debian 应用构建目录: $build_dir"
        cmake -S "$app_dir" -B "$build_dir" -DCMAKE_TOOLCHAIN_FILE="$CMAKE_TOOLCHAIN_FILE" || return 1
        cmake --build "$build_dir" || return 1
    elif [ -f "$app_dir/Makefile" ]; then
        (cd "$app_dir" && make) || return 1
    else
        echo "ERROR: 未找到 CMakeLists.txt 或 Makefile: $app_dir"
        return 1
    fi
}

# M2-Linux (Buildroot) 应用编译。单独子进程加载 Buildroot 工具链，避免污染
# source build.sh 默认建立的 M2-Debian 环境。
buildm2linuxapp() {
    bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-app.sh" "$@"
}

# M2-Linux 默认编译本仓库内核并打包，由 Kbuild 判定增量范围。
buildm2linux() {
    local action="${1:-build}"
    case "$action" in
        fetch|download) QPI_M2_LINUX_BASE_FIRMWARE="${QPI_M2_LINUX_BASE_FIRMWARE:-$QPI_SDK_TOPDIR/prebuilds/m2-linux-350V01-base}" bash "$QPI_SDK_TOPDIR/tools/fetch-m2-linux-firmware-base.sh" ;;
        help|-h|--help)
            echo "用法: buildm2linux [build]  # 本仓库内核增量编译并打包"
            echo "      buildm2linux menuconfig|kernel-prepare|kernel-status"
            echo "      buildm2linux kernel|kernel-all  # 仅编内核 / 编内核并打包"
            echo "      buildm2linux fetch|prepare|status  # 固件基线管理"
            echo "      buildm2linux rootfs  # 仅定制 rootfs 并打包（旧参数 all 仍兼容）"
            echo "      buildm2linux --explain  # 只显示构建路径"
            echo "固件 URL: https://developer.quectel.com/doc/files/m2-linux-base-img.zip"
            echo "下载输入保存在 prebuilds/；最终固件输出平铺在 build/m2-linux/firmware/。"
            echo "源码使用仓库 kernel/，输出位于 build/m2-linux/kernel/，不依赖个人 SDK 路径。"
            ;;
        build) bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-kernel.sh" all ;;
        --explain)
            echo 'M2-Linux: 同步本仓库 kernel/ → 独立编译 Image/DTB/boot → 定制基线 rootfs → 打包。'
            echo '源码副本及产物均在 build/m2-linux/，不会清理 Debian 的 kernel/ 构建文件。'
            ;;
        kernel-prepare) bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-kernel.sh" prepare ;;
        menuconfig) bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-kernel.sh" menuconfig ;;
        kernel-status) bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-kernel.sh" status ;;
        kernel-all) bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-kernel.sh" all ;;
        kernel) bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-kernel.sh" kernel ;;
        rootfs|prepare|check|status|all)
            [[ "$action" != rootfs ]] || action=all
            bash "$QPI_SDK_TOPDIR/tools/build-m2-linux-from-base.sh" "$action"
            ;;
        *)
            echo "ERROR: 不支持的 M2-Linux 操作: $action" >&2
            echo "本仓库仅支持应用编译、仓库内核编译及基线固件定制打包，不提供完整 Buildroot/U-Boot 源码构建。" >&2
            echo "运行 buildm2linux help 查看可用操作。" >&2
            return 2 ;;
    esac
}

# ---------------------------------------------------------------------------
# 内核 / 固件
# ---------------------------------------------------------------------------

# 一键配置构建环境:
#   1. 系统构建依赖缺失时自动安装 (sudo 密码只在终端提示中直接输入)
#   2. 下载 prebuilds/base_image；单独向选定的 Debian sysroot 提取，避免重复解包
#   3. 最后执行 build-kernel / build-rootfs 环境校验
buildenv() {
    local base_img="$QPI_SDK_TOPDIR/prebuilds/base_image"
    local sysroot_dir="$QPI_SYSROOT"

    echo "== [1/4] 检查 / 安装系统构建依赖 (sudo 密码从 stdin 读取) =="
    "$QPI_SDK_TOPDIR/tools/setup-deps.sh" install || {
        echo "[ERROR] 系统构建依赖安装失败 (请确认 sudo 密码/网络, 重新运行 buildenv)" >&2
        return 1
    }

    echo "== [2/4] 检查固件底包 base_image =="
    if [ -f "$base_img/package-file" ] && [ -f "$base_img/rootfs.img" ]; then
        echo "[OK] base_image 已存在, 跳过下载"
    else
        echo "[INFO] 缺少 base_image, 需下载 Quectel 编译资源包 (~5GB), 开始下载..."
        "$QPI_SDK_TOPDIR/tools/fetch-base-image.sh" --no-sysroot || {
            echo "[ERROR] base_image 下载/解压失败 (支持断点续传, 可直接重新运行)" >&2
            return 1
        }
    fi

    echo "== [3/4] 检查应用编译 sysroot =="
    if [ -s "$sysroot_dir/var/lib/dpkg/status" ] && [ -f "$sysroot_dir/usr/include/stdio.h" ]; then
        echo "[OK] sysroot 已存在, 跳过提取"
    elif [ -e "$sysroot_dir" ] || [ -L "$sysroot_dir" ]; then
        echo "[ERROR] sysroot 不完整，保留原目录，请先检查/备份: $sysroot_dir" >&2
        return 1
    elif [ "$sysroot_dir" = "$QPI_SDK_TOPDIR/prebuilds/debian-sysroot" ] &&
                 { [ -e "$QPI_SDK_TOPDIR/tools/sysroot" ] || [ -L "$QPI_SDK_TOPDIR/tools/sysroot" ] ||
                     [ -e "$QPI_SDK_TOPDIR/prebuilds/sysroot" ] || [ -L "$QPI_SDK_TOPDIR/prebuilds/sysroot" ]; }; then
        echo "[ERROR] 检测到旧 sysroot，请先运行 bash tools/migrate-sdk-layout.sh --apply；不会自动复制或覆盖。" >&2
        return 1
    elif [ -f "$base_img/rootfs.img" ]; then
        echo "[INFO] 从 base_image/rootfs.img 提取 sysroot ..."
        "$QPI_SDK_TOPDIR/tools/extract-sysroot.sh" "$base_img/rootfs.img" "$sysroot_dir" || {
            echo "[ERROR] sysroot 提取失败" >&2
            return 1
        }
    else
        echo "[ERROR] 缺少 rootfs.img, 无法生成 sysroot (请先解决 [2/4] base_image)" >&2
        return 1
    fi

    echo "== [4/4] 环境校验 =="
    bash "$QPI_SDK_TOPDIR/tools/setup-app-toolchain.sh" || return 1
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" check || return 1
    "$QPI_SDK_TOPDIR/tools/build-rootfs.sh" check || return 1
    echo "[OK] 构建环境配置完成"
}

buildkernel() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" kernel
}

buildboot() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" boot
}

buildoverlays() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" overlays
}

buildrootfs() {
    "$QPI_SDK_TOPDIR/tools/build-rootfs.sh" apply "$@"
}

buildall() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" all
}

# 只打包: 不编内核, 用现有 boot.img + 底包直接出 update.img
buildpack() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" pack
}

# ---------------------------------------------------------------------------
# 内核配置
# ---------------------------------------------------------------------------

buildmenuconfig() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" menuconfig
}

builddefconfig() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" defconfig
}

buildsavedefconfig() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" savedefconfig
}

# ---------------------------------------------------------------------------
# 其他
# ---------------------------------------------------------------------------

buildcheck() {
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" check || return 1
    "$QPI_SDK_TOPDIR/tools/build-rootfs.sh" check
}

buildclean() {
    "$QPI_SDK_TOPDIR/tools/build-rootfs.sh" clean
    "$QPI_SDK_TOPDIR/tools/build-kernel.sh" clean
}

buildhelp() {
    echo ""
    echo "============================================================"
    echo "  Quectel M2 SDK Build System"
    echo "============================================================"
    echo "  用法: source build.sh 后直接输入以下命令"
    echo ""
    echo "  ── 应用开发 (App) ──"
    echo "    newapp <名称> [模板]   从模板创建应用 (默认模板 hello)"
    echo "    buildapp <目录>        交叉编译应用 (自动识别 Makefile/CMake)"
    echo "    buildm2linuxapp <目录> 使用 M2-Linux/Buildroot SDK 编译应用"
    echo "    buildm2linux           Linux 内核/DTB + rootfs 定制 + update.img"
    echo "    buildm2linux rootfs    仅定制 rootfs 并打包 (兼容旧参数 all)"
    echo "    buildm2linux kernel-all 增量编译内核/DTB + 复用 350V01 rootfs 快速打包"
    echo "    buildm2linux menuconfig 修改本仓库 M2-Linux 专用内核配置"
    echo ""
    echo "  ── Debian 内核 / 固件（既有流程） ──"
    echo "    buildenv / setenv      一键配置构建环境 (依赖补齐/底包下载/校验)"
    echo "    buildkernel            编译内核"
    echo "    buildboot              生成 FIT boot.img"
    echo "    buildoverlays          编译设备树 overlays"
    echo "    buildrootfs            应用 overlay/overlay-debian/ 到 rootfs 工作副本"
    echo "    buildall               完整打包 update.img"
    echo "    buildpack              只打包 (不编内核, 秒级出 update.img)"
    echo ""
    echo "  ── 内核配置 ──"
    echo "    buildmenuconfig        内核 menuconfig"
    echo "    builddefconfig         恢复默认配置"
    echo "    buildsavedefconfig     保存精简 defconfig"
    echo ""
    echo "  ── 其他 ──"
    echo "    buildclean             清理构建产物"
    echo "============================================================"
    echo ""
}

# ---------------------------------------------------------------------------
# 入口: source 时打印帮助; 直接执行时按参数分发
# ---------------------------------------------------------------------------
if _qpi_build_is_sourced; then
    buildhelp
else
    cmd="${1:-help}"
    shift || true
    case "$cmd" in
        newapp|new) newapp "$@" ;;
        app|buildapp) buildapp "$@" ;;
        m2linuxapp|buildm2linuxapp) buildm2linuxapp "$@" ;;
        m2linux|buildm2linux) buildm2linux "$@" ;;
        setenv|buildenv) buildenv "$@" ;;
        # 兼容旧用法: 仅检查环境 (无副作用; 完整配置请用 buildenv/setenv)
        check|buildcheck)
            "$QPI_SDK_TOPDIR/tools/build-kernel.sh" check && \
            "$QPI_SDK_TOPDIR/tools/build-rootfs.sh" check
            ;;
        kernel|buildkernel) buildkernel "$@" ;;
        boot|buildboot) buildboot "$@" ;;
        overlays|buildoverlays) buildoverlays "$@" ;;
        rootfs|buildrootfs) buildrootfs "$@" ;;
        all|buildall) buildall "$@" ;;
        pack|buildpack) buildpack "$@" ;;
        menuconfig|buildmenuconfig) buildmenuconfig "$@" ;;
        defconfig|builddefconfig) builddefconfig "$@" ;;
        savedefconfig|buildsavedefconfig) buildsavedefconfig "$@" ;;
        clean|buildclean) buildclean "$@" ;;
        help|--help|-h) buildhelp ;;
        *) echo "ERROR: unknown command: $cmd"; buildhelp; exit 1 ;;
    esac
fi
