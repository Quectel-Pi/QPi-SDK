# PI M2 Debian 实时麦克风到扬声器 Demo

本程序从指定 PulseAudio-compatible source 直接采集 PCM，并实时写入指定 sink。**不创建音频文件、不缓存整段录音、不联网。**实现依据仓库的 [app-audio](../../../skills/20-application/app-audio/SKILL.md)、[audio 硬件说明](../../../skills/50-hardware-facts/audio/SKILL.md) 和 [app-build](../../../skills/10-build-deploy/app-build/SKILL.md)。

## 安全边界

- 16 kHz、单声道、S16LE；默认运行 5 秒，最大 30 秒。
- 默认软件增益 1%，硬上限 2%；只缩放 PCM，不改系统 mixer。
- 实时 MIC→扬声器可能产生声学反馈。先用耳机或确认扬声器低音量，避免麦克风正对扬声器；首次测试保持短时、低增益。
- 必须显式指定 source、sink 并传入 `--confirm-live-audio`；不使用 root、不自动切换路由、不静默回退默认设备。
- `pa_simple` 的同步读写按 20 ms PCM 块串接；不会生成临时录音文件。`dropped_frames` 当前恒为 0（同步写入遇错即退出，不丢弃后继续）。

## 构建

在 SDK 根目录：

```bash
source build.sh
buildapp docs/examples/audio-record-playback
```

目标程序名为 `audio_live_loopback`，实际输出位置以 buildapp 的完成提示为准。示例只交付应用源码，不附带独立测试套件；交叉编译成功不等于板端音频功能通过。

## 板端运行

以拥有当前音频会话 socket 的普通桌面用户运行。先枚举设备名：

```bash
pactl info
pactl list short sources
pactl list short sinks
```

选择当前实际的麦克风 source 和扬声器 sink，短时低增益启动：

```bash
./audio_live_loopback --source <MIC_SOURCE> --sink <SPEAKER_SINK> \
  --confirm-live-audio --duration 2 --gain 0.01
```

正常会显示 source/sink 和结束帧统计；2 秒、16 kHz 时目标为 32000 captured/played frames。按 Ctrl+C 或超时可停止。source/sink 不可用时程序报错退出。程序没有音频文件可导出；请勿把帧数统计当作人耳听感验证。

从电脑部署时，使用构建日志中的实际程序路径，按 [板端验证流程](../../../skills/10-build-deploy/sdk-board-test/SKILL.md) 推送到已确认的目标板。必须从实际音频会话的普通用户环境启动，不使用其他设备的 UID、socket 或端点名。

## 模块划分

| 模块 | 文件 | 职责 |
|---|---|---|
| 参数配置 | `src/config.c` | 解析设备、时长、增益及实时回环确认 |
| 音频 I/O | `src/audio_io.c` | 打开指定 Pulse source/sink，逐块采集、缩放并播放 |
| 应用编排 | `src/main.c` | 安装停止信号、调用音频模块并输出统计 |

各逻辑模块独立 `.c` 文件，`main.c` 仅负责编排。