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

Debian PI M2 demo 的共用只读预检命令见 [Debian 设备发现参考](../../00-start-here/demo-design/references/debian-device-inventory.md)。设备枚举不能代替下方逐项验证。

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

- 以目标工具帮助为准，不能臆造 `audio test speaker` 等层级。2026-12-29 的 Debian 13.7 样板帮助将 `qpi-test audio speaker` 描述为板载麦克风录音、耳机回放，不能据子命令名将它当成板载扬声器验收。
- display backlight 是背光测试，不是通用“开/关”；display mode 是模式信息，不应宣称自动切分辨率。
- **不是所有 qpi-test 都需 Wayland**。预览、看图、视频显示需要可访问的 compositor；背光/状态等不以 Wayland 为前提。音频可能依赖用户音频服务/路由，而非 Wayland。
- camera shot/mp4 在当前工具内嵌管线里使用 tee 同时预览，因而这些具体实现也可能需要 Wayland；纯 V4L2 到文件、纯 ALSA 到文件不需要。
- qpi-test 失败只能说明该测试路径失败，不能直接断言硬件损坏；其内部固定节点可能与当前枚举不符。该样板帮助明确 `qpi-test camera off` 使用 `killall gst-launch-1.0`；常规停止优先退出本次启动的测试，不影响其他管线。

## 3. 显示

M2 有 J1201 DSI（触摸/背光同连接器）与 J1401 原生 HDMI；**载板无独立 HDMI PHY IC 不等于 SoC 内部没有 HDMI PHY**，详见 [display](../../50-hardware-facts/display/SKILL.md)。

从连接器 status/modes、背光 brightness/max_brightness、驱动日志及真实输入设备判断；不能固定 card0-DSI-1、card0-HDMI-A-1 或 backlight 名称。改亮度前保存原值，范围≤max_brightness；不要默认 echo 200 到猜测节点。

Wayland 会话发现及 UID/socket 权限按 [app-gui](../../30-advanced-quality/app-gui/SKILL.md)。模式列表不等于已应用模式，连接器 connected 也不证明画面正常。

## 4. 摄像头：三类来源分开

| 来源 | 发现与依赖 |
|---|---|
| MIPI CSI | J1002/I2C4 或 J1001/I2C5；查 sensor→CSI/CIF→ISP media graph、驱动、ISP/3A 调校与当前格式，见 camera 分册 |
| USB UVC | 用 lsusb -t 与 V4L2 capabilities 对应 USB 设备；可能输出 MJPEG/YUYV，不能套 MIPI NV12 |
| 网络/IP | URL、协议、鉴权与解码；不是本地 /dev/video，除非另行建立虚拟设备 |

用户要求采集后：选择确认的 capture 节点 → 查询 list-formats-ext → 请求受支持格式/尺寸 → **读取实际返回格式** → 有界采集到新文件 → 检查字节数/stride/内容。不固定 1920×1080 或 30fps；MPP/ISP 格式协商失败时先缩小 caps，不能强填帧率掩盖问题。

代码需要区分单平面/多平面 API、buffer 数量/长度、bytesused、stride、色彩格式、超时；检查 ioctl/mmap/stream 错误并在各分支释放已分配资源。RAW10、NV12、JPEG 不是可互换数据。

### ISP 采集与组合模块合同

先以 QUERYCAP 的 device_caps 选择 VIDEO_CAPTURE 或 VIDEO_CAPTURE_MPLANE，再按实际支持格式选择像素布局。多平面 API 不等于像素必定分散：NV12 可以使用一个内存 plane，NV12M（fourcc NM12）通常分为 Y/UV 两个内存 plane；S_FMT 后必须重新读取 num_planes、bytesperline 和 sizeimage。不能把 NV12M 当作连续 NV12，不能使用请求尺寸代替驱动返回尺寸。

2026-12-25 对当前 PI M2 的只读查询：`/dev/video33` 为 rkisp_mainpath、Video Capture Multiplanar，当前为 1920x1080 NM12、两内存 plane；ENUM_FMT 同时列出 NV12 和 NM12 等格式，尺寸步进为 8。这是当前节点的证据，不是其他设备的固定编号，也不证明已经取到帧。

| 模块边界 | 必须实现 |
|---|---|
| 配置 | 设备路径、受支持格式/尺寸、帧数上限、每帧超时和输出策略；拍摄、预览、推理分别启用 |
| 帧元数据 | 实际宽高、fourcc、每 plane 的 stride/长度/data_offset、有效字节数、时间戳和时钟标志 |
| 所有权 | DQBUF 到 QBUF 之间才能消费映射数据；交给慢速处理前复制或明确持有，归还后不得再读裸指针 |
| 容量与失败 | 按 REQBUFS 实际数量分配，校验 index/bytesused/offset；超时、断开、坏帧、写文件失败均向顶层传播 |
| 停止 | 非阻塞采集加有界等待/取消；统一 STREAMOFF、逐 plane munmap、释放缓冲和关闭设备，部分初始化失败也清理 |
| 组合 | CameraSource 只提供帧；图像转换、RKNN、显示和存储各自独立，不把模型或 Wayland 变成纯取帧的必需依赖 |

参考 [Quectel-Pi 风格迁移demo](https://github.com/Quectel-Pi/demo-rknn-style-transfer/tree/de8492b6bd1cb72b9f0fbd684e87fb1bd0917f23) 的 `oil_painting_cam.py`：v4l2src → NV12 → videoconvert → RGB appsink，处理后由 RGBA appsrc → waylandsink 输出；采集端未固定 framerate。这个实例可用于学习组合边界，不代表每个镜像具备相同插件、模型、库和用户会话。

采用 GStreamer 时通过 GstVideoInfo/GstVideoFrame 读取实际 caps、plane 和 stride；不要照搬固定宽高乘三的 reshape，也不要在 unmap 后继续使用引用映射内存的数组。慢速推理放 worker，用有界最新帧策略；录像需要另选完整性策略。显示 PTS 使用实际时间基，不能用推理帧计数除以名义采集帧率假装实时同步。

参考demo的启动脚本会按名称停止进程并默认桌面用户；生成新工程不得照搬这些副作用。只停止本应用拥有的管线/进程，运行用户和 Wayland socket 实际发现；纯抓帧到文件不要求 Wayland。推理能力另读 app-ai，预览/录像/流媒体另读 app-video，不把参考项目的性能数值当本次实测。

[camera 模板](../../../docs/templates/camera/main.c)使用可配置 V4L2 NV12/NV12M 采集，按 capability 选择单/多平面 API，逐 plane 映射，默认保存 `frameN.png` 和 `frameN.txt`。默认不指定设备，必须按实际发现传入 `--device`；默认请求 640x480、一帧、每帧 3000ms 超时，读取驱动返回尺寸。`--format nv12|nv12m` 选择采集格式，`--output png|nv12` 选择文件格式；另支持 `--width`、`--height`、`--frames`、`--timeout-ms`、`--output-dir` 和 `--help`。输出目录须已存在，拒绝覆盖。

从 MIPI 的 `rkisp_mainpath` 读到的 NV12 已经经过 ISP；模板不把 NV12 再送回 ISP，也不自行初始化 3A。应用侧用 `libswscale` 按协商的 YCbCr 编码和量化范围转 RGB，再用 `libpng` 写 PNG；构建和运行需要对应的 Debian 目标库。模板不做 JPEG、预览或 RKNN。选择 `--output nv12` 时输出无行填充的原始 Y+UV，按元数据中的实际尺寸解释，长度应为 width*height*3/2。部分失败返回非零且清理本次未完成文件；取消返回 130，成功打印 `Done: captured=N`。

```bash
source build.sh
newapp my_camera camera
buildapp projects/my_camera
```

从构建日志取得真实可执行文件路径，按 sdk-board-test 推送到新的应用专属目录。运行 `./app --help`（也可用 `-h`）查看所有参数、默认值、节点发现命令和抓图示例；帮助不会打开设备。以下是获准采集后的**参数示例**，其中 app 是已部署的实际可执行文件，CAPTURE 是已确认的节点，OUTPUT 是已创建的新输出目录；不能直接照抄占位值。

```sh
./app --device "$CAPTURE" --width 640 --height 480 --frames 1 \
  --format nv12 --output png --timeout-ms 3000 --output-dir "$OUTPUT"
```

实际记录格式/plane/stride、返回码和元数据，用图像工具解码并查看 PNG；不把非空文件或退出 0 当成画面正常。NM12 使用 `--format nv12m`；不支持的布局明确失败。排查 3A 时先确认目标镜像的服务名称；Debian 样板为 `rkaiq_3A.service`，除 `systemctl status` 外，还须用 `journalctl -b -u rkaiq_3A.service` 核对当前传感器的 IQ 文件和采集时引擎启停日志。

[旧 camera_demo](../../../docs/examples/camera_demo/main.c)仍为 RAW10/单平面/P5 参考，与更新后的模板不同；不得据其文件名直接宣称彩色照片正常，也不要把旧程序原样作为 ISP 模块接入。

## 5. 音频

硬件依据 [audio](../../50-hardware-facts/audio/SKILL.md)：ES8389 + AW8010、HDMI 音频及相关路由。应用层 PCM 录音/播放实现流程见 [app-audio](../app-audio/SKILL.md)。底层 ALSA card/device 与 mixer 只用于硬件发现/诊断：PI M2 Debian 板载 MIC/扬声器应用须通过 PulseAudio-compatible server 选 source/sink，不把 ALSA card ID 当作应用设备名；先枚举 amixer 的 controls/scontents，不固定 card0、CARD=es8389 或 Playback 控件。

ALSA 直通与 PipeWire/PulseAudio 会话路径分开验证：设备 busy 先查 owner，不停止整个桌面音频服务。测试需用户同意，先保存音量/路由、从低音量开始、有限录音时长并选择新文件，结束后恢复。采样率/声道/格式按设备 capabilities 协商；无声不只可能是音量，也可能是 PA、电源、耳机检测或路由。

## 交付与依据

记录真实节点、格式/声卡/路由、工具帮助版本、执行命令、文件大小和视觉/听觉检查结果；未上板写明未验证。

相关：[camera](../../50-hardware-facts/camera/SKILL.md)、[display](../../50-hardware-facts/display/SKILL.md)、[audio](../../50-hardware-facts/audio/SKILL.md)、[视频](../app-video/SKILL.md)、[AI](../app-ai/SKILL.md)、[编译](../../10-build-deploy/app-build/SKILL.md)。
