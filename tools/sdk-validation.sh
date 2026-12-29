#!/usr/bin/env bash
# 主机检查、本地输入盘点及官方候选下载；不是回归套件。
set -euo pipefail
SDK_TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PARTIAL_INPUT=""

usage() {
    cat <<'HELP'
用法:
  bash tools/sdk-validation.sh [host]
  bash tools/sdk-validation.sh inputs
  bash tools/sdk-validation.sh refresh-inputs OFFICIAL_RELEASES.tsv
  bash tools/sdk-validation.sh --help
host    仅 Shell 语法与已安装编译器版本检查；不编译、不联网，不是回归测试。
inputs  仅本地输入及 SHA256 盘点，不判断是否最新。
refresh-inputs 完整校验非空官方 TSV，再输入 DOWNLOAD 确认，才建目录下载。
TSV 四列（TAB 分隔）：组件名、版本号、HTTPS URL、官方 SHA256；允许空行/#注释。
组件候选目录（STAMP 为本次时间戳）：
  debian-base:                prebuilds/debian/downloads/candidates/STAMP
  m2-linux-base/m2-linux-sdk: prebuilds/linux/downloads/candidates/STAMP
  kernel-toolchain:           toolchains/downloads/candidates/STAMP
内核工具链是两系统共享宿主资源，不归入 Debian/Linux 底包目录。
候选不可覆盖，不解压、激活或替换基线；无官方来源/哈希证据时不得下载。
仅接受上述模式和参数；不包含构建、烧录、应用自测或设备操作。
HELP
}
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
log() { printf '[INFO] %s\n' "$*"; }
pass() { printf '[PASS] %s\n' "$*"; }
skip() { printf '[SKIP] %s\n' "$*"; }

host_checks() {
    local file compiler
    log 'Shell 语法检查（不是回归测试）'
    bash -n "$SDK_TOP/build.sh"
    while IFS= read -r -d '' file; do
        bash -n "$file"
    done < <(find "$SDK_TOP/tools" -type f -name '*.sh' -print0)
    pass 'Shell 语法检查'
    for compiler in \
        "$SDK_TOP/toolchains/m2-debian-rootfs-toolchain/bin/aarch64-linux-gnu-gcc" \
        "$SDK_TOP/toolchains/m2-debian-rootfs-toolchain/bin/aarch64-linux-gnu-g++" \
        "$SDK_TOP/prebuilds/linux/app-sdk/bin/aarch64-buildroot-linux-gnu-gcc" \
        "$SDK_TOP/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin/aarch64-none-linux-gnu-gcc"; do
        if [[ -x "$compiler" ]]; then
            "$compiler" --version || fail "编译器版本检查失败：$compiler"
            pass "编译器可执行：$compiler（不证明编译/链接或 ABI 兼容）"
        else
            skip "编译器未安装：$compiler"
        fi
    done
}

input_inventory() {
    local path
    log '现有输入清单（仅本地盘点，不证明为供应商最新发布）'
    for path in \
        "$SDK_TOP/prebuilds/debian/base_image/SOURCE-INFO.txt" \
        "$SDK_TOP/prebuilds/linux/firmware-base/SOURCE-INFO.txt" \
        "$SDK_TOP/prebuilds/linux/downloads/m2_buildroot_sdk.tar.gz" \
        "$SDK_TOP/prebuilds/linux/downloads/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz"; do
        [[ -e "$path" ]] || continue
        ls -ldh "$path"
        if [[ -f "$path" ]]; then sha256sum "$path"; fi
    done
    for path in "$SDK_TOP/prebuilds/debian/base_image" "$SDK_TOP/prebuilds/linux/firmware-base" "$SDK_TOP/prebuilds/debian/sysroot" "$SDK_TOP/prebuilds/linux/app-sdk" "$SDK_TOP/toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu" "$SDK_TOP/tools/boot/uboot-m2.img"; do
        [[ -e "$path" ]] || { skip "不存在：$path"; continue; }
        ls -ldh "$path"
    done
    log '固定 URL 不等于 latest 接口，本地 SHA256 不等于官方发布哈希。'
    log 'Debian rootfs/sysroot 与 M2-Linux 分区包/应用 SDK 独立；内核工具链为共享宿主资源。'
    log '核实官方版本、板型/系统、URL 和 SHA256 后才能准备候选，不覆盖当前基线。'
}

refresh_inputs() {
    local manifest="$1" line component version url expected archive root destdir stamp
    local candidate actual archive_list required answer i tab=$'\t' pattern
    local -a components=() versions=() urls=() hashes=() archives=() roots=()
    local -A seen=() destinations=()
    [[ -f "$manifest" && -r "$manifest" ]] || fail "发布清单不可读：$manifest"
    pattern="^([^${tab}]+)${tab}([^${tab}]+)${tab}([^${tab}]+)${tab}([^${tab}]+)$"
    # 全清单校验并固定在内存后才允许确认和创建目录。
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ -z "$line" || "$line" == \#* ]] && continue
        [[ "$line" =~ $pattern ]] || fail 'TSV 记录必须恰好为四个非空 TAB 分隔字段'
        component="${BASH_REMATCH[1]}" version="${BASH_REMATCH[2]}"
        url="${BASH_REMATCH[3]}" expected="${BASH_REMATCH[4]}"
        case "$component" in
            debian-base) root="$SDK_TOP/prebuilds/debian/downloads/candidates" ;;
            m2-linux-base|m2-linux-sdk) root="$SDK_TOP/prebuilds/linux/downloads/candidates" ;;
            kernel-toolchain) root="$SDK_TOP/toolchains/downloads/candidates" ;;
            *) fail "不支持的组件：$component" ;;
        esac
        [[ -z "${seen[$component]:-}" ]] || fail "组件重复：$component"
        seen[$component]=1
        [[ "$version" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail "版本字段不安全：$version"
        [[ "$url" =~ ^https://[^/[:space:]]+/[^[:space:]#]+$ ]] || fail "只接受无空白的 HTTPS 地址：$url"
        [[ "$expected" =~ ^[A-Fa-f0-9]{64}$ ]] || fail "必须提供官方 SHA256：$component"
        archive="${url%%\?*}"; archive="${archive##*/}"
        [[ "$archive" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail "下载文件名不安全：$archive"
        components+=("$component") versions+=("$version") urls+=("$url")
        hashes+=("$expected") archives+=("$archive") roots+=("$root")
    done < "$manifest"
    [[ ${#components[@]} -gt 0 ]] || fail '发布清单无有效记录，拒绝空清单'
    for required in curl sha256sum awk grep mkdir ln rm; do
        command -v "$required" >/dev/null || fail "候选下载需要 $required"
    done
    for component in "${components[@]}"; do
        case "$component" in
            debian-base|m2-linux-base) required=unzip ;;
            m2-linux-sdk|kernel-toolchain) required=tar ;;
        esac
        command -v "$required" >/dev/null || fail "归档校验需要 $required"
    done
    stamp="$(date +%Y%m%d-%H%M%S)"
    for root in "${roots[@]}"; do
        destdir="$root/$stamp"
        [[ ! -e "$destdir" && ! -L "$destdir" ]] || fail "候选目录已存在，拒绝覆盖：$destdir"
        destinations[$destdir]=1
    done
    printf '即将联网下载已核实的官方候选包；不替换基线。输入 DOWNLOAD 确认: ' >&2
    read -r answer || fail '未取得交互确认'
    [[ "$answer" == DOWNLOAD ]] || fail '用户取消'
    for destdir in "${!destinations[@]}"; do
        mkdir -p "${destdir%/*}"
        mkdir "$destdir" || fail "候选目录创建失败，拒绝复用：$destdir"
    done
    for ((i=0; i<${#components[@]}; i++)); do
        component="${components[i]}" version="${versions[i]}" url="${urls[i]}"
        expected="${hashes[i]}" archive="${archives[i]}"
        candidate="${roots[i]}/$stamp/$component-$version-$archive"
        [[ ! -e "$candidate" && ! -L "$candidate" && ! -e "$candidate.part" && ! -L "$candidate.part" ]] \
            || fail "候选文件已存在，拒绝覆盖：$candidate"
        PARTIAL_INPUT="$candidate.part"
        (set -o noclobber; : > "$PARTIAL_INPUT") || fail '候选临时文件创建失败'
        log "下载 $component $version: $url"
        curl -fL --retry 3 --connect-timeout 20 -o "$PARTIAL_INPUT" "$url" || fail "下载失败：$component"
        actual="$(sha256sum "$PARTIAL_INPUT" | awk '{print $1}')"
        [[ "${actual,,}" == "${expected,,}" ]] || fail "官方 SHA256 不匹配：$component expected=$expected actual=$actual"
        case "$component" in
            debian-base|m2-linux-base)
                unzip -tq "$PARTIAL_INPUT" >/dev/null || fail 'ZIP 完整性校验失败'
                archive_list="$(unzip -Z1 "$PARTIAL_INPUT")"
                if [[ "$component" == debian-base ]]; then
                    grep -Eq '(^|/)rootfs\.img$' <<< "$archive_list" || fail 'Debian 包缺少 rootfs.img'
                else
                    for required in parameter.txt MiniLoaderAll.bin uboot.img misc.img boot.img recovery.img rootfs.img oem.img userdata.img; do
                        grep -Eq "(^|/)${required//./\\.}$" <<< "$archive_list" || fail "M2-Linux 固件包缺少 $required"
                    done
                fi
                ;;
            m2-linux-sdk)
                archive_list="$(tar -tzf "$PARTIAL_INPUT")"
                grep -Fxq 'aarch64-buildroot-linux-gnu_sdk-buildroot/environment-setup' <<< "$archive_list" \
                    || fail 'M2-Linux SDK 归档结构不匹配'
                ;;
            kernel-toolchain) tar -tzf "$PARTIAL_INPUT" >/dev/null || fail '共享内核工具链归档完整性检查失败' ;;
        esac
        ln -T -- "$PARTIAL_INPUT" "$candidate" || fail "候选发布失败，拒绝覆盖：$candidate"
        rm -f -- "$PARTIAL_INPUT"
        PARTIAL_INPUT=""
        pass "$component $version sha256=$actual file=$candidate"
    done
    log '候选下载与校验完成，尚未解压/激活；仍需人工核对官方版本与配套关系。'
}

cleanup_input() { [[ -z "$PARTIAL_INPUT" ]] || rm -f -- "$PARTIAL_INPUT"; }
trap cleanup_input EXIT

main() {
    local mode="${1:-host}"
    [[ $# -eq 0 ]] || shift
    case "$mode" in
        -h|--help|help) [[ $# -eq 0 ]] || fail 'help 不接受其他参数'; usage ;;
        host|inputs)
            [[ $# -eq 0 ]] || fail "$mode 不接受参数"
            if [[ "$mode" == host ]]; then host_checks; else input_inventory; fi
            ;;
        refresh-inputs)
            [[ $# -eq 1 && "$1" != -* ]] || fail 'refresh-inputs 必须且只能提供一个官方发布清单 TSV'
            refresh_inputs "$1"
            ;;
        *) fail "未知模式：$mode；仅支持 host/inputs/refresh-inputs/help" ;;
    esac
}
main "$@"
