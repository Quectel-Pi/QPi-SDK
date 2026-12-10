---
name: app-video
description: "Quectel PI M2 视频流媒体：GStreamer V4L2/MPP/Wayland、摄像头预览、MP4 录像、H264/H265 硬编硬解、USB/MIPI/IP 输入，区分 RTP 与 RTSP server、ffmpeg/MediaMTX/gst-rtsp-server 集成和延迟测量。WHEN: GStreamer, gst-launch-1.0, MPP, RTSP, RTP, streaming, MP4, v4l2src, waylandsink, mppvideodec, mpph264enc, USB camera, 实时预览, 录像, 推流到浏览器, 硬编, 硬解, 视频卡顿, 延迟. DO NOT USE FOR: 单纯拍照（app-media）、AI（app-ai）、相机硬件适配（camera）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 视频管线：能力发现与逐段连接

## 1. 先发现插件、输入与会话

```bash
gst-inspect-1.0 --version
gst-inspect-1.0 v4l2src
gst-inspect-1.0 mpph264enc
gst-inspect-1.0 mppvideodec
gst-inspect-1.0 waylandsink
v4l2-ctl --list-devices
```

检查插件是否存在、sink/src pad caps、属性和 io-mode 枚举；不猜发行版包名安装。软件编码并非一概不可用，先按任务性能预算和实际插件测试选方案。

输入分类沿用 [媒体技能](../app-media/SKILL.md)：MIPI 要查 ISP/media graph；UVC 可能给 MJPEG/YUYV；IP 摄像头要从 RTSP/HTTP 等 URL 接入并处理鉴权/解码。不能都套 /dev/video33、NV12、固定 30fps。

预览选择真实 Wayland UID/socket，见 [GUI](../app-gui/SKILL.md)；**无显示的采集、编码到文件、网络传输本身不要求 Wayland**。

## 2. 最小验证顺序

用户要求运行后逐步执行，每步限定帧数/时长并保存日志：

1. 已枚举 capture 节点和支持格式 → 先到 fakesink，确认取帧成功。
2. 原始格式 → 可用显示 sink，必要时转换。只约束已核实支持的 caps；M2 MIPI 的精确 framerate 约束曾造成 not-negotiated，不默认添加。
3. 相同输入 → 已验证的 MPP encoder → parser → 文件或网络端。检查编码后的 caps/关键帧与接收端兼容。
4. 播放本地视频先发现容器/codec，再选 demux/parser/decoder，不把所有 MP4 当 H264。

io-mode=4 在 V4L2 中表示 DMABUF；**不能保证端到端零拷贝、最优性能或下游可导入**。核对 memory feature、DMABUF 导入、stride/色彩、转换与 sink；必要的 videoconvert 不能为了“零拷贝”口号删除。

## 3. 录像与格式细节

- MP4 基本链路为受支持的输入 → H264 encoder → h264parse → qtmux/mp4mux → filesink，具体 caps/属性通过 gst-inspect 确认。
- 使用新文件，事先确认空间/权限；有界采集，正常发送 EOS 并等待 mux 完成。gst-launch 的 -e 有助信号退出时发送 EOS，**不是断电或 kill -9 后文件完整的保证**。
- num-buffers 是帧数，不能未测帧率就说必为 10 秒。录像后检查文件元数据、解码和时长，编出文件不等于画面正确。
- JPEG：mppjpegdec 是**解码器**；编码选实际存在的 mppjpegenc/jpegenc，不能在编码表里列解码器。

## 4. RTP 不等于 RTSP 服务

rtph264pay → udpsink 只发送 RTP/UDP。**不会监听 RTSP、处理 DESCRIBE/SETUP/PLAY，也不会凭空提供 rtsp://板子:8554/live**；接收方还需匹配的 payload/clock-rate/SDP 等信息。

真正提供 RTSP 的路线分别核实：

| 路线 | 必须补齐的部分 |
|---|---|
| gst-rtsp-server 应用 | 安装开发/运行依赖，创建 server、mount path、media factory 和命名 payloader，确认监听与权限 |
| MediaMTX 等服务器 | 确认版本、配置、鉴权和发布协议；选择已支持的 RTSP publisher 或显式配置的 RTP 接收源，不把本地 UDP 自动当发布源 |
| ffmpeg 推送 | 核实 ffmpeg -encoders 中真实 encoder、输入格式及服务端支持 RTSP publish；h264_rkmpp 并非所有 ffmpeg 包都提供 |

这些服务器/完整工程**不因 sysroot 有 GStreamer 就自动存在**。先写清配置/启动方式和真实 URL，验证监听、发布和客户端拉流后才提供给用户。

浏览器一般不原生播放 RTSP，需实际搭建 WebRTC/HLS 等网关并验证 codec、信令、端口、鉴权与延迟；不能仅给 VLC URL 就称“浏览器推流完成”。

## 5. 性能与排障

将 capture→preprocess→encode→transport→decode→display 分段计时，记录实际帧率/丢帧、队列、温度和 CPU。减小 queue/leaky 可能丢帧或影响画质/同步，按业务验收，不提供万能低延迟参数。

not-negotiated 先查双方 caps/memory/帧率；绿屏查 stride、layout、色彩和 buffer 生命周期；no element 查插件加载日志及架构。不要盲装包、停桌面、杀其他 gst 进程或关温控。

## 依据与交付

板级历史管线见 [camera](../camera/SKILL.md)，可核实当前 `$SYSROOT/usr/bin/qpi-test` 的内嵌管线作为线索，但不是所有镜像的保证；不把自动提取的本地二进制当作 Git 文档链接。交付真实输入节点/URL、协商 caps、已安装插件、完整服务端配置、输出文件/拉流结果及未验证项。

相关：[app-media](../app-media/SKILL.md)、[app-net](../app-net/SKILL.md)、[app-ai](../app-ai/SKILL.md)、[项目参考方案](../project-cookbook/SKILL.md)。
