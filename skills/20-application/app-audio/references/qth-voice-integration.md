# QTH 实时语音集成参考

本文件记录可复用的 API 集成检查项，不依赖某个外部 Demo、个人目录或固定 SDK 安装位置。主 [app-audio skill](../SKILL.md) 保持短小。

## 依赖发现

- 先在当前工作区、用户明确提供的参考工程及其构建文件中检查 QTH Linux SDK、AI Chat 头文件、目标架构 `.so`、Opus/PulseAudio 依赖和许可证说明。
- 外部资料不可访问时，不假设本机个人路径在远程克隆者环境中存在。仅将 SDK 根目录作为用户/构建环境提供的配置项（例如 `QTH_SDK_ROOT`），缺失时给出明确的依赖前置条件。
- 分别记录“API 头文件可见”“目标 ABI 编译通过”“链接 vendor library”“板端运行”“真实云端往返”的证据；mock 和 wrapper 编译不能替代后几层。

## 实时语音集成检查

1. 一般链路为 PulseAudio-compatible PCM capture → 服务要求的编码 → QTH AI Chat → 下行解码 → PulseAudio-compatible playback；VAD/ASR/LLM/TTS 是否由云端完成须按服务合同确认。
2. 运行时枚举并显式选择实际 source/sink；设备打开失败要报告，不要静默切换至未知默认端点。端点名称与 PipeWire/PulseAudio 路由属于动态状态，不写死历史观察结果。
3. QTH WebSocket connected 不等于 AI Chat session ready；仅在 SDK 定义的 session-ready 事件后发送音频。回调中的 `data + len` 可能只在回调期间有效，异步处理必须复制到有界队列。
4. 按实际协商的格式、采样率、声道、帧长和分包语义创建 codec；不要把某个示例的固定 Opus 参数当作通用合同。
5. 确认对应 SDK 版本的线程安全及 `Disconnect`/`Destroy` 回调生命周期。未确认 callback quiescence 前，不得并发释放 callback context。
6. 凭据、产品身份和服务地址不得硬编码进源码、日志或命令行；从受控的目标设备配置读取。
7. NS/AEC 不是语音对话的普遍前置条件。只有产品明确要求时才接入对应算法，并分别验证音频路由、算法实际运行及效果；配置标志不等于算法已生效。