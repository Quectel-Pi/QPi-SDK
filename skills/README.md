# Quectel PI M2 SDK 技能库

**48 个技能源已按职责实际归入 6 个分类目录；技能名入口仍平铺兼容，按需加载。**
入口是 [qpi-sdk-index](00-start-here/qpi-sdk-index/SKILL.md)；“写一个 demo / 做一个应用”由
[demo-design](00-start-here/demo-design/SKILL.md) 组合多个技能，不需要用户记住技能名称。

## 如何从一句话走到工程

> “做个摄像头录像 demo，同时录麦克风，存在 TF 卡，不要推流。”

AI 应识别“视频采集＋音频采集＋复用/同步＋存储”，读取 camera/audio/storage 事实，
组合 app-media/app-video/app-storage；目标为 PI M2 Debian 板载麦克风时，必须再读 [app-audio](20-application/app-audio/SKILL.md)，核实音频应用路线和与录像管线的接口；排除推流和不必要的 AI 模型功能。
再确认相机类型、系统、实际设备与开发依赖，生成工程、编译、部署并记录测试证据。
关键词只是线索，还要处理否定、可选项、隐含依赖和需求变更。

参见 [编排流程](00-start-here/demo-design/SKILL.md) 和 [能力映射](00-start-here/demo-design/references/capabilities.json)。

任意跨域需求按 [通用组合引擎](00-start-here/demo-design/references/composition-engine.md) 编排：从自然语言抽取输入、处理、输出、传输和约束节点，再对每个节点独立选择技能并连接接口。目标为 Debian PI M2 时，先参考[板端只读能力发现](00-start-here/demo-design/references/debian-device-inventory.md)核实目标 rootfs；具体组合案例只做回归抽查，不是路由白名单。

## 分类目录

技能源文件已实际移动到以下目录，不只是索引分组。每项技能仍保留独立目录和 `SKILL.md`，叶子目录名与 frontmatter 的 `name` 一致。

| 分类 | 内容 |
|---|---|
| `00-start-here/`（4） | 入口路由、需求编排、环境准备、系统选型： [qpi-sdk-index](00-start-here/qpi-sdk-index/SKILL.md)、[demo-design](00-start-here/demo-design/SKILL.md)、[sdk-env](00-start-here/sdk-env/SKILL.md)、[sdk-dual-system](00-start-here/sdk-dual-system/SKILL.md) |
| `10-build-deploy/`（9） | 应用/固件构建、rootfs、DTS、overlay、上游同步、烧录、上板验证、恢复： [app-build](10-build-deploy/app-build/SKILL.md)、[sdk-build](10-build-deploy/sdk-build/SKILL.md)、[upstream-sync](10-build-deploy/upstream-sync/SKILL.md)、[sdk-rootfs](10-build-deploy/sdk-rootfs/SKILL.md)、[sdk-devicetree](10-build-deploy/sdk-devicetree/SKILL.md)、[sdk-overlays](10-build-deploy/sdk-overlays/SKILL.md)、[sdk-flash](10-build-deploy/sdk-flash/SKILL.md)、[sdk-board-test](10-build-deploy/sdk-board-test/SKILL.md)、[firmware-recovery](10-build-deploy/firmware-recovery/SKILL.md) |
| `20-application/`（14） | [app-gpio](20-application/app-gpio/SKILL.md)、[app-bus](20-application/app-bus/SKILL.md)、[app-audio](20-application/app-audio/SKILL.md)、[app-media](20-application/app-media/SKILL.md)、[app-video](20-application/app-video/SKILL.md)、[app-ai](20-application/app-ai/SKILL.md)、[app-net](20-application/app-net/SKILL.md)、[app-iot](20-application/app-iot/SKILL.md)、[app-cloud](20-application/app-cloud/SKILL.md)、[app-storage](20-application/app-storage/SKILL.md)、[app-service](20-application/app-service/SKILL.md)、[m2linux-service](20-application/m2linux-service/SKILL.md)、[app-runtime](20-application/app-runtime/SKILL.md)、[app-debug](20-application/app-debug/SKILL.md) |
| `30-advanced-quality/`（5） | [kernel-driver](30-advanced-quality/kernel-driver/SKILL.md)、[app-gui](30-advanced-quality/app-gui/SKILL.md)、[performance](30-advanced-quality/performance/SKILL.md)、[troubleshoot](30-advanced-quality/troubleshoot/SKILL.md)、[skills-selfcheck](30-advanced-quality/skills-selfcheck/SKILL.md) |
| `40-project-guides/`（1） | [project-cookbook](40-project-guides/project-cookbook/SKILL.md)：项目参考方案。 |
| `50-hardware-facts/`（15） | [peripherals-overview](50-hardware-facts/peripherals-overview/SKILL.md)、[40pin](50-hardware-facts/40pin/SKILL.md)、[audio](50-hardware-facts/audio/SKILL.md)、[camera](50-hardware-facts/camera/SKILL.md)、[debug-fct](50-hardware-facts/debug-fct/SKILL.md)、[display](50-hardware-facts/display/SKILL.md)、[ethernet](50-hardware-facts/ethernet/SKILL.md)、[fan-thermal](50-hardware-facts/fan-thermal/SKILL.md)、[led](50-hardware-facts/led/SKILL.md)、[pcie](50-hardware-facts/pcie/SKILL.md)、[power-pm](50-hardware-facts/power-pm/SKILL.md)、[rtc-keys](50-hardware-facts/rtc-keys/SKILL.md)、[storage](50-hardware-facts/storage/SKILL.md)、[usb](50-hardware-facts/usb/SKILL.md)、[wireless](50-hardware-facts/wireless/SKILL.md) |

职责边界：入口只路由；demo-design 编排；app-* 讲开发工作流；外设分册保存硬件事实；
sdk-* 负责构建/定制/部署。不要在每份文档重复引脚、设备编号和同一套教程。

## 已有资产与能力边界

### 组合生成的交付标准

读取技能后，AI 应交付一个顶层工程，而不是几个孤立 demo。每个必需节点列明实际实现/依赖和公开接口，每条数据或控制边落实格式、所有权、时间、容量、取消与错误语义；不存在现成模块时按真实 API 生成，缺协议/硬件依据时明确阻塞。

开发完成必须按 [组合 Demo 验收流程](00-start-here/demo-design/SKILL.md)实际完整编译、探测设备；设备匹配且获准时自动部署产物与运行资源并自测，发现问题则修复、重新构建、部署和复测。无设备或存在阻塞时报告真实状态，不把未测当通过。

按[技能自检](30-advanced-quality/skills-selfcheck/SKILL.md)分别报告生成、目标编译、集成和实板状态。发现/路由正确不等于工程可用；当前板的只读发现不等于功能验收；mock 不代替真实节点。每次发布用一个未列入路由案例、依赖可获得的新组合执行生成验收，不通过增加组合白名单来凑覆盖率。

| 项目 | 当前状态 |
|---|---|
| 工程模板 | [docs/templates](../docs/templates) 共 12 个：camera、gpio、hello、i2c、network、nvme、pcie、pwm、rtc、serial、sysinfo、thread；不代表每个外设组合均已实测 |
| 音频应用 | PI M2 Debian 板载 MIC/扬声器应用需同时读 [app-audio](20-application/app-audio/SKILL.md) 与 [audio](50-hardware-facts/audio/SKILL.md)：PulseAudio-compatible client 路线、移远 NS/AEC adapter 合同和板载硬件事实。[实时录放示例](../docs/examples/audio-record-playback/README.md) 直接采集并低增益播放，不保存录音文件 |
| 云端连接 | 按 [app-iot](20-application/app-iot/SKILL.md) 选择 MQTT、HTTP(S)、WebSocket 或厂商 SDK；移远 Linux QTH SDK 需联系移远获取，本仓库不提供。大模型/语音组合还需 [demo-design](00-start-here/demo-design/SKILL.md)，Debian 示例状态见 [debian-qth-aichat](../docs/examples/debian-qth-aichat/README.md)。[qth-cloud-demo](../docs/examples/qth-cloud-demo/README.md) 与 [qth-llm-chat](../docs/examples/qth-llm-chat/README.md) 是 SH603ZA OCPU/QTH 示例，不可当作 Debian M2 组件 |
| 相机模板 | 支持 NV12/NV12M、单/多平面、有界等待；默认导出 PNG 和元数据，可选原始 NV12。须发现实际节点并验收真实画面，范围见 [app-media](20-application/app-media/SKILL.md)，不含 JPEG/预览/RKNN |
| 综合项目 | [project-cookbook](40-project-guides/project-cookbook/SKILL.md) 为参考方案，不是六个完整可运行工程 |
| RKNN / Qt / 媒体插件 | 运行库存在不等于头文件、模型、交叉 SDK 或插件齐全，须逐项确认 |
| Debian rootfs | 文件新增/覆盖、软链接和 REMOVE.txt 删除清单均支持并回读验证；流程与边界见 [sdk-rootfs](10-build-deploy/sdk-rootfs/SKILL.md) |
| 自动烧录 | [qpi-flash](../tools/flash/qpi-flash.sh) 仅整包、安全拒绝歧义设备，分区和备份暂不支持；模拟通过不等于实机通过 |

## AI 客户端接入

从远程仓库克隆完整 QPi-SDK，并在 AI 客户端打开仓库根目录。只下载 `skills/` 可阅读文档，但无法获得其中引用的 `AGENTS.md`、构建脚本、模板、示例和第三方适配资产。底包、工具链和 sysroot 按 [环境准备](00-start-here/sdk-env/SKILL.md)获取和验证，不依赖维护者已有的下载或构建目录。

源码统一在本目录的分类文件夹中；`.agents/skills/` 与 `.github/skills/` 各提供按技能名平铺的兼容软链接，链接到唯一分类源文件夹。
不同客户端的扫描位置、软链支持、重复目录去重与技能机制不同，**不保证任意 AI 自动调用**。
当前会话发现成功也不能代替别人机器的检查。根入口见 [AGENTS.md](../AGENTS.md)。

发布时把分类源目录与两套**相对软链接**一起纳入同一版本，并在另一路径全新克隆检查，不能用工作区里未跟踪的文件作为已交付证据。优先使用 Git 克隆；若客户端或解压工具不保留/不跟随软链接，直接从仓库根目录让 AI 读入口文档，不手动复制出第二套源码。

接入自检：检查两个发现目录下 48 个技能名链接及目标是否随仓库交付 → 在客户端确认技能列表 → 发出路由用例，
查看是否实际读取 demo-design 及对应分册。无技能机制时，让 AI 手动先读 AGENTS 和入口文件。
不要复制维护两份技能源码，也不要为了工具接入额外调用外部模型 API。

## 文档维护与验证

- 每个技能在分类目录内有独立子目录和 SKILL.md；name 与子目录名一致，description 描述触发与排除范围。
- 正文写前提、执行、风险、证据与下一步；不强制凑“至少五个故障”或每个原理后硬塞命令。
- 详细映射/案例放 references，真正可复用源码放 templates/scripts，引用实际存在资源。
- 命令与硬件事实必须回源核实；版本历史记录要标时间，不当作当前设备固定编号。
- 文档用仓库相对路径引用资产，外置 SDK、模型目录、设备节点和会话由实际环境发现或显式配置。板端标准接口和标好的历史证据可保留；不要写入维护者主目录、本机缓存、真实设备身份或凭据。
- 文档检查不能代替实际技能调用或设备功能验证，交付时须明确验证层次和未完成项。