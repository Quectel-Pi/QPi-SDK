#!/usr/bin/env bash
# Fail-closed whole firmware upgrade; no automatic privilege or file selection.
set -euo pipefail
SDK_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
log() { printf '[INFO] %s\n' "$*"; }
usage() {
    cat <<'HELP'
Usage:
  bash tools/flash/qpi-flash.sh --status
  bash tools/flash/qpi-flash.sh --system debian|m2-linux --image FILE
       [--loader FILE] [--serial ADB_SERIAL] [--wait-seconds 1..120] [--yes]
Only whole update firmware (upgrade_tool UF) is supported. Image and system
must be explicit. --yes authorizes reboot loader, optional DB and UF (UF resets).
Partition writes, parameter files and backups are deliberately unsupported.
No implicit sudo/chmod, default image/loader, raw LBA writes or post-flash ADB.
HELP
}
MODE=flash SYSTEM= IMAGE= LOADER= SERIAL= YES=0 WAIT=30
need_value() { [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || die "参数 $1 缺少值"; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        --status) [[ "$MODE" = flash ]] || die "重复 --status"; MODE=status; shift ;;
        --system) need_value "$@"; [[ -z "$SYSTEM" ]] || die "重复 --system"; SYSTEM="$2"; shift 2 ;;
        --image) need_value "$@"; [[ -z "$IMAGE" ]] || die "重复镜像"; IMAGE="$2"; shift 2 ;;
        --loader) need_value "$@"; [[ -z "$LOADER" ]] || die "重复 --loader"; LOADER="$2"; shift 2 ;;
        --serial) need_value "$@"; [[ -z "$SERIAL" ]] || die "重复 --serial"; SERIAL="$2"; shift 2 ;;
        --wait-seconds) need_value "$@"; WAIT="$2"; shift 2 ;;
        --yes|-y) YES=1; shift ;;
        --part|-p|--backup|--parameter) die "不支持分区烧录、parameter 或备份：无法可靠核对设备布局、系统匹配及边界；请使用整包" ;;
        --help|-h) usage; exit 0 ;;
        -*) die "未知参数: $1" ;;
        *) [[ -z "$IMAGE" ]] || die "只能指定一个镜像"; IMAGE="$1"; shift ;;
    esac
done
[[ "$WAIT" =~ ^([1-9]|[1-9][0-9]|1[01][0-9]|120)$ ]] || die "--wait-seconds 必须为 1..120"
if [[ "$MODE" = status ]]; then
    [[ -z "$SYSTEM$IMAGE$LOADER$SERIAL" && "$YES" = 0 && "$WAIT" = 30 ]] || die "--status 不得与烧录参数混用"
else
    [[ "$SYSTEM" = debian || "$SYSTEM" = m2-linux ]] || die "必须显式 --system debian|m2-linux"
    [[ -n "$IMAGE" ]] || die "必须显式 --image FILE（不自动选择镜像）"
fi
check_file() {
    local path
    [[ -f "$1" && -r "$1" && -s "$1" ]] || die "文件不存在、不可读或为空: $1"
    path="$(realpath "$1")" || die "无法解析路径: $1"
    case "$SYSTEM:$path" in
        debian:"$SDK_ROOT"/build/m2-linux/*|debian:"$SDK_ROOT"/prebuilds/linux/*|debian:"$SDK_ROOT"/prebuilds/m2-linux-*/*|debian:"$SDK_ROOT"/prebuilds/downloads/m2-linux-350V01/*|debian:"$SDK_ROOT"/prebuilds/m2_buildroot_sdk.tar.gz|debian:"$SDK_ROOT"/prebuilds/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz|debian:"$SDK_ROOT"/sources/m2-linux/*)
            die "Debian 不得使用已知 M2-Linux 文件: $path" ;;
        m2-linux:"$SDK_ROOT"/build/Image/*|m2-linux:"$SDK_ROOT"/build/result/*|m2-linux:"$SDK_ROOT"/prebuilds/debian/*|m2-linux:"$SDK_ROOT"/prebuilds/base_image*/*|m2-linux:"$SDK_ROOT"/prebuilds/debian-sysroot*/*|m2-linux:"$SDK_ROOT"/prebuilds/sysroot*/*|m2-linux:"$SDK_ROOT"/prebuilds/base_image.zip|m2-linux:"$SDK_ROOT"/tools/sysroot*/*)
            die "M2-Linux 不得使用已知 Debian 文件: $path" ;;
    esac
    printf '%s\n' "$path"
}
command -v timeout >/dev/null 2>&1 || die "缺少 timeout；拒绝无超时执行"
if [[ "$MODE" = flash ]]; then
    command -v realpath >/dev/null 2>&1 || die "缺少 realpath"
    IMAGE="$(check_file "$IMAGE")"
    if [[ -n "$LOADER" ]]; then LOADER="$(check_file "$LOADER")"; fi
fi
case "$(uname -s)" in
    Linux) TOOL="$SDK_ROOT/tools/flash/linux/upgrade_tool" ;;
    Darwin) TOOL="$SDK_ROOT/tools/flash/mac/upgrade_tool" ;;
    *) die "不支持此主机平台" ;;
esac
[[ -x "$TOOL" ]] || die "工具不存在或不可执行（不自动 chmod）: $TOOL"
run_tool() { timeout --kill-after=5s 30s "$TOOL" "$@"; }
adb_cmd() { timeout --kill-after=2s 10s adb "$@"; }

# Match the bundled binary's LD format; unknown output is never a Loader.
scan_usb() {
    local out counts rows
    out="$(run_tool LD 2>&1)" || die "LD 失败（权限/通信/超时）；不会提权或继续: $out"
    counts="$(printf '%s\n' "$out" | sed -nE 's/^[[:space:]]*List of rockusb connected\(([0-9]+)\)[[:space:]]*$/\1/p')"
    [[ "$counts" =~ ^[0-9]+$ ]] || die "无法可靠解析 LD 数量: $out"
    rows="$(printf '%s\n' "$out" | grep -icE '^[[:space:]]*DevNo=' || :)"
    [[ "$counts" = 0 || "$counts" = 1 ]] || die "检测到多个 rockusb 设备，拒绝选择: $out"
    [[ "$rows" = "$counts" ]] || die "LD 数量与设备行不一致: $out"
    USB_MODE=none USB_ID=
    if [[ "$counts" = 1 ]]; then
        USB_ID="$(printf '%s\n' "$out" | grep -iE '^[[:space:]]*DevNo=')"
        if [[ "$USB_ID" =~ Mode=Loader([[:space:]]|$) ]]; then USB_MODE=loader
        elif [[ "$USB_ID" =~ Mode=Maskrom([[:space:]]|$) ]]; then USB_MODE=maskrom
        else die "未知 rockusb 模式: $USB_ID"; fi
    fi
    log "rockusb: $USB_MODE ${USB_ID:-}"
}
scan_adb() {
    local out rows count
    ADB_SERIAL= ADB_STATE=
    if ! command -v adb >/dev/null 2>&1; then return; fi
    out="$(adb_cmd devices 2>&1)" || die "adb devices 失败或超时: $out"
    printf '%s\n' "$out" | grep -q '^List of devices attached' || die "无法解析 adb devices: $out"
    rows="$(printf '%s\n' "$out" | awk '/^List of devices attached/{seen=1;next} seen && NF {print}')"
    count="$(printf '%s\n' "$rows" | awk 'NF{n++} END{print n+0}')"
    [[ "$count" -le 1 ]] || die "检测到多个 ADB 设备（包括 offline/unauthorized），拒绝选择"
    if [[ "$count" = 1 ]]; then
        read -r ADB_SERIAL ADB_STATE _ <<< "$rows"
        [[ "$ADB_STATE" = device ]] || die "ADB 设备不可用: $ADB_STATE"
        [[ -z "$SERIAL" || "$SERIAL" = "$ADB_SERIAL" ]] || die "ADB serial 不匹配"
    fi
    log "ADB: ${ADB_SERIAL:-none}"
}
verify_m2() {
    local compatible
    compatible="$(adb_cmd -s "$ADB_SERIAL" shell cat /proc/device-tree/compatible | tr '\000' '\n' | tr -d '\r')" || die "无法读取 ADB 板型"
    printf '%s\n' "$compatible" | grep -qx 'quectel,pi-m2-rk3576' || die "ADB 设备未确认为 Quectel PI M2，拒绝重启"
}
assert_loader() {
    local expected="$1"
    scan_usb
    [[ "$USB_MODE" = loader && "$USB_ID" = "$expected" ]] || die "Loader 设备改变或消失，停止"
    scan_adb
    [[ -z "$ADB_SERIAL" ]] || die "rockusb 与 ADB 同时存在，目标不唯一"
}
enter_loader() {
    local deadline
    if [[ "$USB_MODE" = none ]]; then
        [[ -n "$ADB_SERIAL" ]] || die "没有设备；请手工连接唯一 M2 后重试"
        verify_m2
        log "已核实 M2，ADB serial=$ADB_SERIAL；进入 Loader"
        adb_cmd -s "$ADB_SERIAL" reboot loader || die "ADB reboot loader 失败"
        deadline=$((SECONDS + WAIT))
        while :; do
            scan_usb
            [[ "$USB_MODE" != none ]] && break
            [[ "$SECONDS" -lt "$deadline" ]] || die "等待 Loader 超时"
            sleep 1
        done
    fi
    if [[ "$USB_MODE" = maskrom ]]; then
        [[ -n "$LOADER" ]] || die "Maskrom 需要显式 --loader FILE；不自动选择"
        scan_adb
        [[ -z "$ADB_SERIAL" ]] || die "DB 前发现 ADB 设备，目标不唯一"
        log "Maskrom: 下载指定 Loader 到 RAM"
        run_tool DB "$LOADER" || die "DB 失败；禁止继续烧录"
        deadline=$((SECONDS + WAIT))
        while :; do
            scan_usb
            [[ "$USB_MODE" = loader ]] && break
            [[ "$SECONDS" -lt "$deadline" ]] || die "DB 后未进入唯一 Loader，停止"
            sleep 1
        done
    fi
    [[ "$USB_MODE" = loader ]] || die "没有可用 Loader"
}
if [[ "$MODE" = status ]]; then
    scan_usb
    scan_adb
    exit 0
fi
# SFI parses firmware information; it is NOT an authenticity or system check.
log "解析整包固件信息（SFI 不是真实性或系统匹配验证）"
run_tool SFI "$IMAGE" || die "SFI 校验/解析失败；禁止重启、DB 或写入"
scan_usb
scan_adb
[[ -z "$SERIAL" || -n "$ADB_SERIAL" ]] || die "指定的 --serial 必须对应当前唯一 ADB 设备（不能选择 rockusb）"
[[ "$USB_MODE" = none || -z "$ADB_SERIAL" ]] || die "rockusb 与 ADB 同时存在，拒绝不明确目标"
[[ "$USB_MODE" != none || -n "$ADB_SERIAL" ]] || die "没有设备"
if [[ "$USB_MODE" = none ]]; then verify_m2; fi
[[ "$USB_MODE" != maskrom || -n "$LOADER" ]] || die "Maskrom 必须显式 --loader FILE"
log "系统声明: $SYSTEM；镜像: $IMAGE；Loader: ${LOADER:-未指定}"
log "整包将覆盖存储并由 UF 自动复位；操作者必须确认镜像/Loader 的 M2 板型及系统来源"
if [[ "$YES" != 1 ]]; then
    printf '授权 reboot loader / DB / UF 及复位？输入 FLASH 确认（60秒）: '
    ans=
    read -r -t 60 ans || die "未确认或等待确认超时"
    [[ "$ans" = FLASH ]] || die "已取消"
fi
initial_mode="$USB_MODE" initial_id="$USB_ID" initial_adb="$ADB_SERIAL"
scan_usb
scan_adb
[[ "$USB_MODE" = "$initial_mode" && "$USB_ID" = "$initial_id" && "$ADB_SERIAL" = "$initial_adb" ]] || die "确认期间设备发生变化"
enter_loader
target="$USB_ID"
assert_loader "$target"
run_tool SFI "$IMAGE" || die "写入前 SFI 失败；禁止 UF"
assert_loader "$target"
log "开始 UF（失败不自动重试或另行 RD）"
timeout --kill-after=5s 1800s "$TOOL" UF "$IMAGE" || die "UF 失败/超时；设备状态未知，请人工检查，不自动重试"
log "UF 返回成功（工具默认复位）；尚未验证板端启动及外设功能"
