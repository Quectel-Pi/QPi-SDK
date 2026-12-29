---
name: app-audio
description: "PI M2 Debian 音频应用开发：板载麦克风采集、扬声器播放和与云端语音 adapter 组合；按当前工作区实际可用的音频实现和厂商 SDK 进行集成。WHEN: audio app, record audio, play audio, microphone app, speaker app, audio capture, audio playback, voice chat, 语音对话, 录音程序, 播放程序, 板载麦克风, 板载扬声器. DO NOT USE FOR: 音频硬件/DTS/供电事实（audio）、摄像头（app-media/camera）、SH603ZA OCPU 连云（app-cloud）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# PI M2 Debian 音频应用

本技能负责应用层音频 I/O；板级器件和路由事实看 [audio](../../50-hardware-facts/audio/SKILL.md)，通用媒体发现看 [app-media](../app-media/SKILL.md)。

## 目标与依赖发现

- 默认目标是 PI M2 Debian、板载 MIC 输入、板载扬声器输出。音频流使用当前桌面用户会话的 PulseAudio-compatible server（板端可由 `pipewire-pulse` 提供），不要用 root 绕过会话权限。
- 先检查当前工作区和用户明确提供的参考工程中是否有音频实现、QTH Linux SDK、头文件及目标架构运行库；仅使用当前实际可访问的资料，不假定所有使用者都有同一份外部 Demo 或路径。
- 如果有可访问的参考工程，核实其公开 API、模块职责、目标 ABI、依赖和构建用法后复用；没有时，按已纳入项目的 SDK 或用户指定的正式依赖开展。缺少必要 API/库时说明具体阻塞项，不虚构调用，也不反复索取已在工作区可见的材料。
- Linux QTH AI Chat 语音链路通常为 PCM → 云服务要求的编码 → QTH AI Chat → 解码 → PulseAudio-compatible playback；必须以当前 SDK 和服务合同核验格式、初始化及会话事件。不要误用 SH603ZA OCPU/DMP skill。
- 不把外部预编译 `.so`、凭据、产品身份或服务地址擅自复制进仓库。参考源码中若有硬编码身份/凭据，只能视为安全风险，不得照搬；由用户在目标设备安全配置。

## 最短开发流程

1. 读用户给定工程和构建文件；检查参考资产是否存在。已有工程优先增量集成，不另造空壳。
2. 只读确认桌面音频会话和实际 source/sink：`pactl info`、`pactl list short sources`、`pactl list short sinks`。`pa_simple_new()` 的设备参数可用于选择实际 PulseAudio 端点；打开失败应报错，不要静默切到未知默认设备。
3. 根据需求实现独立的 AudioSource/AudioSink；只录音、回放或本地处理时不加入云 SDK、codec 或会话模块。复用[实时录放工程](../../../docs/examples/audio-record-playback/README.md)前核对其配置、公开接口和副作用；它是本地 I/O 参考，不是通用云端组件。
4. 只有需求包含云端语音时，按 [app-iot](../app-iot/SKILL.md)确认服务并实现 adapter、所需编码/解码和会话状态。QTH 仅在确认采用且 SDK/API 可用时接入；网络建链与业务 session ready 分别处理。Opus 等格式由实际服务合同决定，不能作为本地音频的必需依赖。
5. 依 [app-build](../../10-build-deploy/app-build/SKILL.md) 构建，依 [sdk-board-test](../../10-build-deploy/sdk-board-test/SKILL.md) 做有限上板验证。没有目标板/云凭据时只报告已完成层级，不声称端到端通过。

## 可组合的音频组件合同

生成工程时将以下合同落实为公开头文件和真实实现，不要求所有工程使用相同函数名，也不把本节的角色名当作已有库 API。

| 边界 | 必须落实 |
|---|---|
| 配置 | 实际 source/sink、采样率、声道、sample format、块大小、缓冲上限；设备端点由当前会话发现，不硬编码 UID 或默认设备 |
| PCM 数据 | data、有效字节数、帧数、采样率/声道/格式、时间戳及其时钟来源；区分音频帧和字节，不能假定 NUL 结尾 |
| 所有权 | 明确 read 返回的数据有效期、write 是否复制、谁释放；跨线程不得传递下一次读取会覆盖的裸指针 |
| 生命周期 | open/read 或 write/stop/close；停止可唤醒阻塞 worker，并有截止时间；调用者创建的资源由调用者释放 |
| 错误 | 区分设备/会话不可用、格式不支持、超时、取消和 I/O 失败；实际处理帧数单独返回，失败不能记为完整成功 |
| 组合 | 音频模块不打开云连接；codec、存储、网络和业务状态通过公开合同连接；慢操作不得阻塞实时采集 |

现有实现若不能提供有界取消，先明确此限制并补齐实现或选择受支持的异步路径，不能只给阻塞调用外套一个 stop 标志。顶层停止时须证明 worker 能结束，不能在仍使用资源时释放对象。

## 模块组织要求

用户要求一模块一个源码文件时，严格使用一个逻辑模块对应一个 `.c` 实现文件，接口放对应 `.h`；`main.c` 只负责编排。建议按实际需要划分 `audio_io.c`、`cloud_qth.c`、`conversation.c`、`config.c`，不要为凑文件创建空模块，也不要把音频、云端和状态机揉成一个文件。模块高内聚、通过公开 API 低耦合；构建文件显式列出各模块。

音频实时路径只处理固定 PCM 块；网络/codec 不阻塞 PulseAudio capture worker，跨线程队列必须有界并有满载策略。本地任务停止采集/播放并 join worker 后释放资源；包含云端节点时再禁止新上行、按合同取消会话并排空或丢弃播放队列。

## DSP 与安全边界

- 除非用户明确要求，不增加移远 NS/AEC、唤醒词或持续监听。需要 NS/AEC 时将它作为单独可选 DSP 模块，使用真实获准实现；PipeWire/WebRTC 配置和 QTH 会话标志不能冒称本地移远算法已经运行。
- 凭据不得放源码、命令行、日志或聊天中；读取用户安全配置。不要默认录音落盘；录音、扬声器发声、网络外发和更改系统音频路由均采用有限测试并遵循用户授权。
- QTH adapter 的通用音频集成注意事项见 [语音集成参考](references/qth-voice-integration.md)；按当前实际 SDK/API 复核，不依赖某个外部 Demo 的文件布局。

交付说明构建命令、实际设备端点、启动/停止方法、返回状态和证据层级。增加云端语音时按 [app-iot](../app-iot/SKILL.md) 核对服务合同和当前可用 SDK；本仓库不假定存在特定厂商 adapter。