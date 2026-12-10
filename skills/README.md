# Quectel PI M2 SDK 技能库

**45 个技能，保留一级标准目录，按职责分层、按需加载。**
入口是 [qpi-sdk-index](qpi-sdk-index/SKILL.md)；“写一个 demo / 做一个应用”由
[demo-design](demo-design/SKILL.md) 组合多个技能，不需要用户记住技能名称。

## 如何从一句话走到工程

> “做个摄像头录像 demo，同时录麦克风，存在 TF 卡，不要推流。”

AI 应识别“视频采集＋音频采集＋复用/同步＋存储”，读取 camera/audio/storage 事实，
组合 app-media/app-video/app-storage；排除推流和不必要的 AI 模型功能。
再确认相机类型、系统、实际设备与开发依赖，生成工程、编译、部署并记录测试证据。
关键词只是线索，还要处理否定、可选项、隐含依赖和需求变更。

参见 [编排流程](demo-design/SKILL.md) 和 [能力映射](demo-design/references/capabilities.json)。

## 分层目录

以下是**逻辑分层**，不再物理套多层目录，以免破坏客户端对 name/SKILL.md 的发现。

| 层 | 技能 |
|---|---|
| 入口与准备 | [qpi-sdk-index](qpi-sdk-index/SKILL.md)、[demo-design](demo-design/SKILL.md)、[sdk-env](sdk-env/SKILL.md)、[sdk-dual-system](sdk-dual-system/SKILL.md) |
| 构建部署与恢复 | [app-build](app-build/SKILL.md)、[sdk-build](sdk-build/SKILL.md)、[sdk-rootfs](sdk-rootfs/SKILL.md)、[sdk-devicetree](sdk-devicetree/SKILL.md)、[sdk-overlays](sdk-overlays/SKILL.md)、[sdk-flash](sdk-flash/SKILL.md)、[firmware-recovery](firmware-recovery/SKILL.md)、[sdk-board-test](sdk-board-test/SKILL.md) |
| 应用开发与运行 | [app-gpio](app-gpio/SKILL.md)、[app-bus](app-bus/SKILL.md)、[app-media](app-media/SKILL.md)、[app-video](app-video/SKILL.md)、[app-ai](app-ai/SKILL.md)、[app-net](app-net/SKILL.md)、[app-iot](app-iot/SKILL.md)、[app-storage](app-storage/SKILL.md)、[app-service](app-service/SKILL.md)、[m2linux-service](m2linux-service/SKILL.md)、[app-runtime](app-runtime/SKILL.md)、[app-debug](app-debug/SKILL.md) |
| 进阶、排障与质量 | [kernel-driver](kernel-driver/SKILL.md)、[app-gui](app-gui/SKILL.md)、[performance](performance/SKILL.md)、[project-cookbook](project-cookbook/SKILL.md)、[troubleshoot](troubleshoot/SKILL.md)、[skills-selfcheck](skills-selfcheck/SKILL.md) |
| 硬件事实 | [peripherals-overview](peripherals-overview/SKILL.md)、[40pin](40pin/SKILL.md)、[audio](audio/SKILL.md)、[camera](camera/SKILL.md)、[display](display/SKILL.md)、[ethernet](ethernet/SKILL.md)、[fan-thermal](fan-thermal/SKILL.md)、[led](led/SKILL.md)、[pcie](pcie/SKILL.md)、[power-pm](power-pm/SKILL.md)、[rtc-keys](rtc-keys/SKILL.md)、[storage](storage/SKILL.md)、[usb](usb/SKILL.md)、[wireless](wireless/SKILL.md)、[debug-fct](debug-fct/SKILL.md) |

职责边界：入口只路由；demo-design 编排；app-* 讲开发工作流；外设分册保存硬件事实；
sdk-* 负责构建/定制/部署。不要在每份文档重复引脚、设备编号和同一套教程。

## 已有资产与能力边界

| 项目 | 当前状态 |
|---|---|
| 工程模板 | [docs/templates](../docs/templates) 共 12 个：camera、gpio、hello、i2c、network、nvme、pcie、pwm、rtc、serial、sysinfo、thread；不代表每个外设组合均已实测 |
| 相机模板 | 是待适配参考；格式及彩色处理限制见 [app-media](app-media/SKILL.md)，不能承诺任意相机直接出正常彩照 |
| 综合项目 | [project-cookbook](project-cookbook/SKILL.md) 为参考方案，不是六个完整可运行工程 |
| RKNN / Qt / 媒体插件 | 运行库存在不等于头文件、模型、交叉 SDK 或插件齐全，须逐项确认 |
| Debian rootfs | 普通新增文件可回读验证；现有文件替换、软链、持久删除的流水线限制见 [sdk-rootfs](sdk-rootfs/SKILL.md) |
| 自动烧录 | [qpi-flash](../tools/flash/qpi-flash.sh) 仅整包、安全拒绝歧义设备，分区和备份暂不支持；模拟通过不等于实机通过 |

## AI 客户端接入

源码统一在本目录；仓库提供 .agents/skills 和 .github/skills 指向它的相对软链。
不同客户端的扫描位置、软链支持、重复目录去重与技能机制不同，**不保证任意 AI 自动调用**。
当前会话发现成功也不能代替别人机器的检查。根入口见 [AGENTS.md](../AGENTS.md)。

接入自检：检查软链目标是否随仓库一起交付 → 在客户端确认技能列表 → 发出路由用例，
查看是否实际读取 demo-design 及对应分册。无技能机制时，让 AI 手动先读 AGENTS 和入口文件。
不要复制维护两份技能源码，也不要为了工具接入额外调用外部模型 API。

## 文档维护与验证

- 每个技能一个一级目录和 SKILL.md；name 与目录名一致，description 描述触发与排除范围。
- 正文写前提、执行、风险、证据与下一步；不强制凑“至少五个故障”或每个原理后硬塞命令。
- 详细映射/案例放 references，真正可复用源码放 templates/scripts，引用实际存在资源。
- 命令与硬件事实必须回源核实；版本历史记录要标时间，不当作当前设备固定编号。
- 文档检查不能代替实际技能调用或设备功能验证，交付时须明确验证层次和未完成项。