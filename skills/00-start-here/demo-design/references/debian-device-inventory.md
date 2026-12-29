# Debian 目标板只读能力发现

本文件是 Debian PI M2 demo 的**只读预检**，用于回答“这块正在运行的板现在有哪些设备/运行时能力”。它不取代 camera/audio/display/wireless/RTC 等硬件事实技能，也不代表采集、播放、连接、写时钟或执行器动作已授权。

## 使用约定

- 目标系统明确为 Debian 时不再重复询问系统；从目标板执行下方命令。通过 ADB 时先 `adb devices -l`，只选唯一且已确认的设备；存在多个、offline 或身份不明时停止。不要照抄会话中的 transport ID。
- 先运行只读发现，再从真实节点选择功能技能及依赖。`/dev/video*`、声卡、DRM connector 或蓝牙控制器存在，只证明内核/软件枚举到了对象，不证明外设已插入、链路正常、权限可用或应用闭环可用。
- 用 `command -v`、实际工具 `--help`、`gst-inspect-1.0 <element>` 和 `dpkg-query` 核实板端能力；不可从开发主机或其他 sysroot 推断目标 rootfs 有同样工具、插件、头文件或库。
- 分享输出前脱敏 IP、SSID、MAC、主机名、蓝牙设备名和用户路径。网络/媒体命令的状态可能随时间变化。

## 只读命令

### 系统与身份

```sh
cat /etc/os-release
uname -a
cat /proc/1/comm
tr '\0' '\n' </proc/device-tree/model
tr '\0' '\n' </proc/device-tree/compatible
```

### 摄像头与媒体拓扑

```sh
v4l2-ctl --list-devices
ls -l /dev/video* /dev/media* 2>/dev/null
for d in /dev/media*; do
    [ -e "$d" ] || continue
    echo "=== $d ==="
    media-ctl -p -d "$d"
done
# 仅在已从上方列表确认真实 capture 节点后，将变量设为对应节点再查询：
CAPTURE=             # 填入上面枚举并确认过的真实 capture 节点，例如实际存在的 /dev/videoN
: "${CAPTURE:?先设置已确认的 capture 节点}"
v4l2-ctl -d "$CAPTURE" --list-formats-ext
```

`media-ctl -p` 输出可能很长，应只查看与该节点对应的 media graph。须找到真实 sensor/UVC 输入及启用链路，不能把 CIF/ISP/VPS 网格点当成已连接摄像头。查询格式是只读；`v4l2-ctl --stream-*`、`gst-launch`、`qpi-test camera ...` 会打开采集、预览或写文件，另按用户请求进行有限测试。

### 屏幕 / 图形会话

```sh
ls -l /sys/class/drm
for f in /sys/class/drm/card*-*/status; do
    [ -r "$f" ] && printf '%s: ' "$f" && cat "$f"
done
for f in /sys/class/drm/card*-*/modes; do
    [ -r "$f" ] && printf '=== %s ===\n' "$f" && cat "$f"
done
printf 'uid=%s runtime=%s wayland=%s display=%s\n' "$(id -u)" "$XDG_RUNTIME_DIR" "$WAYLAND_DISPLAY" "$DISPLAY"
find /run/user -maxdepth 2 -type s -name 'wayland-*' 2>/dev/null
```

检查当前用户的会话，不硬编码 `card0`、UID 或 `wayland-0`。`status=connected` 和 `modes` 不能证明 compositor 已显示画面；改背光、切 mode、启动 sink 都不是只读操作。

### 音频

```sh
cat /proc/asound/cards
aplay -l
arecord -l
# 仅在已经确认声卡编号后设置变量并查询：
CARD=                # 填入 cat /proc/asound/cards 中确认的 card 编号
: "${CARD:?先设置已确认的 ALSA card 编号}"
amixer -c "$CARD" scontrols
pactl info
wpctl status
```

最后两项仅在命令存在、当前用户有对应桌面音频会话时有意义。先识别 ALSA PCM 的 owner；不得在发现阶段播放、录音、改变 mixer 或停止 PulseAudio/PipeWire。

### Wi-Fi / 蓝牙 / 以太网

```sh
ip -brief link
ip -brief address
ip route
rfkill list
nmcli device status
iw dev
# 仅在已经确认无线接口名后设置变量并查询：
WIFI_IF=             # 填入 iw dev 已发现的接口名
: "${WIFI_IF:?先设置已发现的 Wi-Fi 接口名}"
iw dev "$WIFI_IF" link
bluetoothctl list
bluetoothctl show
bluetoothctl devices
systemctl --no-pager status NetworkManager bluetooth.service
```

这些查询不扫描 Wi-Fi、不配对蓝牙、不连接网络。扫描、配对、连接、改 profile/路由和 rfkill 操作需另行确认；看到 `Powered: yes` 不代表已配对音频设备或 A2DP/HFP 可用。

### RTC 与时钟

```sh
ls -l /sys/class/rtc
for f in /sys/class/rtc/rtc*/name /sys/class/rtc/rtc*/date /sys/class/rtc/rtc*/time /sys/class/rtc/rtc*/since_epoch; do
    [ -r "$f" ] && printf '%s: ' "$f" && cat "$f"
done
hwclock --show
timedatectl status
```

仅读取。不得在预检中运行 `hwclock --systohc`、`timedatectl set-*` 或写 `wakealarm`。RTC 与系统时间相等也不等于已由 NTP 同步；先核对 UTC/本地时区和同步状态。

### 媒体工具与插件

```sh
gst-inspect-1.0 --version
gst-inspect-1.0 v4l2src
gst-inspect-1.0 waylandsink
gst-inspect-1.0 mpph264enc
gst-inspect-1.0 mppvideodec
command -v v4l2-ctl media-ctl gst-launch-1.0 ffmpeg pactl wpctl nmcli bluetoothctl hwclock qpi-test
dpkg-query -W gstreamer1.0-tools gstreamer1.0-plugins-good bluez network-manager
```

某个 `gst-inspect` 报找不到 element 是依赖证据，不要用安装建议掩盖它。MPP 插件被发现也不等于特定格式、分辨率、caps 或端到端 pipeline 已验证。头文件/链接库另从 Debian app SDK/sysroot 核实。

### qpi-test 帮助

```sh
qpi-test --help
```

以目标板的 `--help` 为准。实际外设测试不是只读操作：例如有的版本中 `qpi-test camera off` 会全局结束 GStreamer 进程，不用于停止单个 Demo。录音、播放、预览、写文件和调节背光应单独确认，采用有限时长和明确的恢复方式。

## 按核对结果选用技能

**技能路由建议**：先读本预检，再按需求图只读相应事实/流程：MIPI → `camera`，USB/UVC → `usb`，媒体采集/显示/音频枚举 → `app-media`，PI M2 Debian 板载 MIC/扬声器应用 → `app-audio` + `audio`（PulseAudio-compatible client profile；降噪/AEC 按移远算法 adapter 合同核实），其它音频硬件/系统按实际 profile 选择，录像/编解码/推流 → `app-video`，GUI/session → `app-gui` + `display`，Wi-Fi/蓝牙连通性 → `app-net` + `wireless`，RTC 用户应用 → `app-bus` + `rtc-keys`，涉及唤醒再加 `power-pm`。未知相机/音频外设来源时先标注未确认，不机械加载所有模块。

I2C sysfs 中的传感器候选名称不代表已经接入。MIPI 来源以启用的媒体 sensor 链路为依据；采集格式以 V4L2 实际协商结果为准。纯抓帧不需要引入推理、显示或推流。
