---
name: qpi-sdk-index
description: "Quectel PI M2 SDK 入口路由：第一次使用、不确定该读哪个 skill、需求跨外设或跨构建部署阶段时使用。写 demo、做应用或新增功能转 demo-design 做多能力编排，单一操作按任务分流。WHEN: 从哪开始, SDK入门, 该用哪个技能, 跨技能, 规划, 路由, getting started, which skill. DO NOT USE FOR: 已明确的单项操作直接执行对应 skill，不重复展开所有文档。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.2.0"
---

# SDK 路由：先分任务，再按需加载

## 任务入口

| 意图 | 必读入口 | 后续条件 |
|---|---|---|
| 写 demo、做应用、毕设、综合项目、给现有应用加功能 | [demo-design](../demo-design/SKILL.md) | 语义识别多个能力，再选事实分册和开发流程 |
| 仅查找/编译已有工程 | [app-build](../../10-build-deploy/app-build/SKILL.md) | 保留用户给定根目录，不默认 GPIO |
| 首次环境准备、工具链/下载问题 | [sdk-env](../sdk-env/SKILL.md) | 不需要先刷机才能开始开发 |
| Debian / M2-Linux 选型 | [sdk-dual-system](../sdk-dual-system/SKILL.md) | 两系统的环境与产物严格隔离 |
| rootfs 任意路径放文件、覆盖/删除、预置服务 | [sdk-rootfs](../../10-build-deploy/sdk-rootfs/SKILL.md) | 先读当前流水线限制；服务再读 app-service |
| DTS、加节点、引脚、电源、外设开关 | [sdk-devicetree](../../10-build-deploy/sdk-devicetree/SKILL.md) | 先查对应硬件分册，不从示例猜空闲脚 |
| dtbo、已有复用开关 | [sdk-overlays](../../10-build-deploy/sdk-overlays/SKILL.md) | 编译/打包与启动时启用是不同阶段 |
| 编译内核、FIT、固件、menuconfig | [sdk-build](../../10-build-deploy/sdk-build/SKILL.md) | DTS 经 Kbuild 后还须进入 FIT |
| 烧录、Loader、Maskrom、备份/分区刷写咨询 | [sdk-flash](../../10-build-deploy/sdk-flash/SKILL.md) | 当前自动脚本仅整包；危险动作需另行明确授权 |
| 烧录前风险、userdata 保留、故障恢复/回滚 | [firmware-recovery](../../10-build-deploy/firmware-recovery/SKILL.md) | 不提供可靠分区备份；保留数据需求不满足时应停止 |
| 部署、上板冒烟、qpi-test | [sdk-board-test](../../10-build-deploy/sdk-board-test/SKILL.md) | 先核实帮助和设备身份；测试不等于只读 |
| 不开机、无声、黑屏、报错 | [troubleshoot](../../30-advanced-quality/troubleshoot/SKILL.md) | 先保存证据，不默认清理构建或重刷 |
| 程序崩溃、卡死、core、系统调用跟踪 | [app-debug](../../20-application/app-debug/SKILL.md) | 先核实符号、工具、权限与磁盘空间 |
| 板端缺命令/解释器/共享库 | [app-runtime](../../20-application/app-runtime/SKILL.md) | 区分主机 SDK、目标 sysroot 和板端 rootfs |
| MQTT、HTTPS、WebSocket 设备上云 | [app-iot](../../20-application/app-iot/SKILL.md) | 先确认真实库、TLS、协议和平台参数 |
| 使用移远云 QTH / SH603ZA OCPU 连云 | [app-cloud](../../20-application/app-cloud/SKILL.md) | 仅在目标运行环境确为 QTH 时调用；移远账号、网络/首次配网另行确认 |
| PI M2 Debian 云端大模型/语音对话 | [app-iot](../../20-application/app-iot/SKILL.md) + [demo-design](../demo-design/SKILL.md) | 服务未定时可推荐联系移远咨询 Linux QTH AI Chat 并询问是否采用；SDK 不随仓库提供，可并行实现无关模块。服务和接口合同已明确时直接按其实现，不能把 SH603ZA OCPU/DMP 当成 Debian 适配器 |
| PI M2 Debian 板载 MIC/扬声器录放、音频应用、降噪/AEC | [app-audio](../../20-application/app-audio/SKILL.md) + [audio](../../50-hardware-facts/audio/SKILL.md) | 固定 PulseAudio-compatible 应用路线及移远 NS/AEC adapter 条件；媒体发现/测试补 [app-media](../../20-application/app-media/SKILL.md)。USB/蓝牙/HDMI/其他系统是不同 profile，按需求重选 |
| 性能、温度、降频、稳定性 | [performance](../../30-advanced-quality/performance/SKILL.md) | 建基线和退出条件，不默认长时间压测 |
| 写驱动 | [kernel-driver](../../30-advanced-quality/kernel-driver/SKILL.md) | 源码在 kernel，不改 build 副本 |
| 检查技能目录/客户端发现与路由 | [skills-selfcheck](../../30-advanced-quality/skills-selfcheck/SKILL.md) | 必须在目标 AI 客户端人工验证；仓库不交付测试脚本 |

## 单一能力的开发技能与事实来源

| 能力 | 开发流程 | 硬件事实（按实际连接选择） |
|---|---|---|
| GPIO / PWM / LED / 风扇 / 外接执行器 | [app-gpio](../../20-application/app-gpio/SKILL.md) | [40pin](../../50-hardware-facts/40pin/SKILL.md)、[led](../../50-hardware-facts/led/SKILL.md)、[fan-thermal](../../50-hardware-facts/fan-thermal/SKILL.md)；外接舵机/电机需核对电源、电平、PWM 规格与安全停止 |
| I2C / SPI / UART / CAN / RTC | [app-bus](../../20-application/app-bus/SKILL.md) | [40pin](../../50-hardware-facts/40pin/SKILL.md)、[rtc-keys](../../50-hardware-facts/rtc-keys/SKILL.md) |
| 摄像头 / 显示 | [app-media](../../20-application/app-media/SKILL.md) | [camera](../../50-hardware-facts/camera/SKILL.md)、[display](../../50-hardware-facts/display/SKILL.md)、USB 来源再读 [usb](../../50-hardware-facts/usb/SKILL.md) |
| PI M2 Debian 板载音频应用 | [app-audio](../../20-application/app-audio/SKILL.md) + [audio](../../50-hardware-facts/audio/SKILL.md) | PulseAudio-compatible server/client API、板载 MIC source、speaker sink；媒体发现和 qpi-test 补 [app-media](../../20-application/app-media/SKILL.md) |
| 编解码 / 录像 / 推流 | [app-video](../../20-application/app-video/SKILL.md) | 按源和输出补相机/音频/网络事实 |
| Wi-Fi 联网 / 蓝牙配对或连接 | [app-net](../../20-application/app-net/SKILL.md) | [wireless](../../50-hardware-facts/wireless/SKILL.md)；蓝牙音频另加 [app-audio](../../20-application/app-audio/SKILL.md) 与 [audio](../../50-hardware-facts/audio/SKILL.md)，不能把控制器已启动当成音频链路可用 |
| RTC 读时钟 / 应用定时 | [app-bus](../../20-application/app-bus/SKILL.md) | [rtc-keys](../../50-hardware-facts/rtc-keys/SKILL.md)；要深睡定时唤醒再读 [power-pm](../../50-hardware-facts/power-pm/SKILL.md) |
| RKNN / 模型 / AI | [app-ai](../../20-application/app-ai/SKILL.md) | 确认开发依赖、模型及算子兼容，不仅检查运行库 |
| 网络 / 无线 / 蜂窝 | [app-net](../../20-application/app-net/SKILL.md) | [ethernet](../../50-hardware-facts/ethernet/SKILL.md)、[wireless](../../50-hardware-facts/wireless/SKILL.md)、[pcie](../../50-hardware-facts/pcie/SKILL.md) |
| TF / NVMe / 存储 | [app-storage](../../20-application/app-storage/SKILL.md) | [storage](../../50-hardware-facts/storage/SKILL.md)、[pcie](../../50-hardware-facts/pcie/SKILL.md) |
| 自启 / 服务 / 日志 | Debian → [app-service](../../20-application/app-service/SKILL.md)；M2-Linux → [m2linux-service](../../20-application/m2linux-service/SKILL.md) | 前者 systemd；后者 BusyBox init + `/etc/init.d/S??*`，先核实目标 |
| IoT 云端协议应用 | [app-iot](../../20-application/app-iot/SKILL.md) | 与网络连通性 `app-net` 区分，按需求选择通用协议或厂商 SDK；依赖必须在目标 SDK/rootfs 核实，移远 Linux QTH SDK 需联系获取 |
| 移远云 / QTH 连云 | [app-cloud](../../20-application/app-cloud/SKILL.md) | 模组 OpenCPU；账号需向移远申请，网络需已配置或完成首次 BLE 配网，底层连接由 SDK 托管 |
| 用户态崩溃和进程诊断 | [app-debug](../../20-application/app-debug/SKILL.md) | 与内核/驱动问题分流到 `kernel-driver` / `troubleshoot` |
| Qt / Wayland / GUI | [app-gui](../../30-advanced-quality/app-gui/SKILL.md) | [display](../../50-hardware-facts/display/SKILL.md) |

## 执行纪律

1. 明确目标系统；若不影响当前只读探索可先探索，不必反复问用户。
2. 先读事实，再读流程；只加载当前阶段所需文档，不把全部技能一次塞入上下文。
3. 工程创建/适配 → 主机编译 → 有授权的部署/运行 → 根据真实输出排障。
4. 源码、配置、产物分开；不修改 prebuilds 或 sources 输入基线。
5. 报告“已检查 / 已编译 / 已上板”的真实层次；没有日志和实测不能宣称功能通过。
6. 技能指导 AI 行为，不保证所有客户端自动发现；客户端接入见 [技能库说明](../../README.md)。