---
name: app-media
description: "Quectel PI M2 媒体应用：MIPI-DSI/原生 HDMI 显示、V4L2 摄像头拍照取帧、ALSA 录音放音、qpi-test；先枚举 video/DRM/声卡并区分 MIPI、USB、网络相机和 Wayland 需求。WHEN: display, HDMI, MIPI DSI, V4L2, camera capture, ALSA, aplay, arecord, qpi-test audio, qpi-test camera, waylandsink, /dev/dri, 显示, 屏幕不显示, 摄像头拍照, 录音, 放音, 没有声音, 分辨率设置. DO NOT USE FOR: 录像推流（app-video）、AI（app-ai）、屏和相机 DTS 适配（display/camera）、GPIO（app-gpio）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 媒体应用：先枚举，再单项验证

## 1. 只读发现

```bash
v4l2-ctl --list-devices
ls /dev/media* /dev/dri/* 2>/dev/null
for f in /sys/class/drm/card*-*/status; do
    [[ -f "$f" ]] || continue
    printf '%s: ' "$f"; cat "$f"
done
ls /sys/class/backlight 2>/dev/null
cat /proc/asound/cards
aplay -l
arecord -l
cat /proc/bus/input/devices
```

按实际节点再查询 capture capabilities、格式、尺寸和 media graph。DRM card、video、media、input event 和 ALSA card 编号/名称都不能写死；历史 /dev/video33 或 video51 仅是某版镜像的枚举记录，不是接口契约。

## 2. qpi-test 的能力与边界

用户请求功能测试时，先在**目标板**查看 qpi-test --help，再选对应子命令；工具可能驱动背光/播放声音/写照片/启动或停止管线，不当成只读全量诊断。

- 当前 sysroot 的工具内嵌有 display backlight、audio speaker 等项；外设分册还记录 camera on/shot/mp4 等。以目标工具帮助为准，不能臆造 audio test speaker 等层级。
- display backlight 是背光测试，不是通用“开/关”；display mode 是模式信息，不应宣称自动切分辨率。
- **不是所有 qpi-test 都需 Wayland**。预览、看图、视频显示需要可访问的 compositor；背光/状态等不以 Wayland 为前提。音频可能依赖用户音频服务/路由，而非 Wayland。
- camera shot/mp4 在当前工具内嵌管线里使用 tee 同时预览，因而这些具体实现也可能需要 Wayland；纯 V4L2 到文件、纯 ALSA 到文件不需要。
- qpi-test 失败只能说明该测试路径失败，不能直接断言硬件损坏；其内部固定节点可能与当前枚举不符。camera off 等操作可能影响其他管线，不盲目调用。

## 3. 显示

M2 有 J1201 DSI（触摸/背光同连接器）与 J1401 原生 HDMI；**载板无独立 HDMI PHY IC 不等于 SoC 内部没有 HDMI PHY**，详见 [display](../display/SKILL.md)。

从连接器 status/modes、背光 brightness/max_brightness、驱动日志及真实输入设备判断；不能固定 card0-DSI-1、card0-HDMI-A-1 或 backlight 名称。改亮度前保存原值，范围≤max_brightness；不要默认 echo 200 到猜测节点。

Wayland 会话发现及 UID/socket 权限按 [app-gui](../app-gui/SKILL.md)。模式列表不等于已应用模式，连接器 connected 也不证明画面正常。

## 4. 摄像头：三类来源分开

| 来源 | 发现与依赖 |
|---|---|
| MIPI CSI | J1002/I2C4 或 J1001/I2C5；查 sensor→CSI/CIF→ISP media graph、驱动、ISP/3A 调校与当前格式，见 camera 分册 |
| USB UVC | 用 lsusb -t 与 V4L2 capabilities 对应 USB 设备；可能输出 MJPEG/YUYV，不能套 MIPI NV12 |
| 网络/IP | URL、协议、鉴权与解码；不是本地 /dev/video，除非另行建立虚拟设备 |

用户要求采集后：选择确认的 capture 节点 → 查询 list-formats-ext → 请求受支持格式/尺寸 → **读取实际返回格式** → 有界采集到新文件 → 检查字节数/stride/内容。不固定 1920×1080 或 30fps；MPP/ISP 格式协商失败时先缩小 caps，不能强填帧率掩盖问题。

代码需要区分单平面/多平面 API、buffer 数量/长度、bytesused、stride、色彩格式、超时；检查 ioctl/mmap/stream 错误并在各分支释放已分配资源。RAW10、NV12、JPEG 不是可互换数据。

[camera 模板](../../docs/templates/camera/main.c) 和 [camera_demo](../../docs/examples/camera_demo/main.c) 当前固定 RAW10、单平面，并把原始字节包装为 P5 灰度头（虽扩展名为 ppm），**不等于正确去 Bayer/彩色图像转换，也不保证适配 ISP mainpath**。只可作待适配参考，不直接宣称“生成正常照片”。

## 5. 音频

硬件依据 [audio](../audio/SKILL.md)：ES8389 + AW8010、HDMI 音频及相关路由。按 /proc/asound/cards、aplay/arecord -l 选实际 card ID/device；先枚举 amixer 的 controls/scontents，不固定 card0、CARD=es8389 或 Playback 控件。

ALSA 直通与 PipeWire/PulseAudio 会话路径分开验证：设备 busy 先查 owner，不停止整个桌面音频服务。测试需用户同意，先保存音量/路由、从低音量开始、有限录音时长并选择新文件，结束后恢复。采样率/声道/格式按设备 capabilities 协商；无声不只可能是音量，也可能是 PA、电源、耳机检测或路由。

## 交付与依据

记录真实节点、格式/声卡/路由、工具帮助版本、执行命令、文件大小和视觉/听觉检查结果；未上板写明未验证。

相关：[camera](../camera/SKILL.md)、[display](../display/SKILL.md)、[audio](../audio/SKILL.md)、[视频](../app-video/SKILL.md)、[AI](../app-ai/SKILL.md)、[编译](../app-build/SKILL.md)。
