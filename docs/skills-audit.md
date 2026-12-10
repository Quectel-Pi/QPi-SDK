# SDK 技能库审计与编排改造

> 本文保留 2026-12-10 前后历史审计结果。当前技能目录已扩充，且 `tests/` 脚本按仓库策略删除；历史自动化结果不可从当前 checkout 重跑。当前人工检查流程见 [skills-selfcheck](../skills/skills-selfcheck/SKILL.md)。

## 范围和结论

本轮针对前一版交付内容回源核查构建脚本、DTS、驱动及实际工程资产，并修正文档和主机烧录助手。
**前一版“格式检查通过”不能推出功能正确。** 历史审计时的 39 个技能分为路由、demo 编排、开发流程、
SDK 操作和硬件事实五类职责，不将每份技能都自动加载；随后新增了六项技能，当前共 45 项。

## 已发现并处理

| 问题 | 处理与边界 |
|---|---|
| 缺少从自然语言组合多个技能的流程 | 新增 [demo-design](../skills/demo-design/SKILL.md)、[能力映射](../skills/demo-design/references/capabilities.json)、[验收案例](../skills/demo-design/references/routing-cases.json)；含否定、可选、隐含依赖、连接来源、需求变更和资源冲突 |
| 总路由把所有 demo 默认当 GPIO，技能职责和教程重复 | 精简 [总路由](../skills/qpi-sdk-index/SKILL.md) 和 [索引](../skills/README.md)，保留一级目录；详细映射移到 references |
| 模板数写成 13，六种项目方案称完整可运行 | 按真实资产修正为 12；[项目参考](../skills/project-cookbook/SKILL.md) 说明缺项与真实已有工程 |
| 烧录主路径漏调用进入 Loader、解析/校验失败仍可能继续 | [脚本](../tools/flash/qpi-flash.sh) 改为默认拒绝不明确目标：显式系统/镜像，唯一设备，ADB 板型核实，确认后转 Loader，失败停止；分区与备份暂拒绝 |
| 默认挑 Debian 镜像/loader、整包当 raw 写，可能写错目标 | 不再自动选镜像和 loader，不使用整包 raw WL，不隐式提权、不额外 RD；SFI 只是信息解析，不证明真实性或系统匹配 |
| rootfs 文档承诺覆盖、软链、连续删除及自启均完整支持 | [sdk-rootfs](../skills/sdk-rootfs/SKILL.md) 改为明确当前限制；本轮没有修改 rootfs 生产实现，不宣称能力已补齐 |
| DTS 含 CPP include 却用直接 dtc 检查；示例占用电源/相机引脚 | 删除危险选脚示例；[设备树流程](../skills/sdk-devicetree/SKILL.md) 走 Kbuild/FIT，区分两系统 |
| overlay 与 runtime configfs/extlinux FDT 混淆 | [sdk-overlays](../skills/sdk-overlays/SKILL.md) 按实际 qpi-config 标记及 U-Boot 重启机制说明，自定义 dtbo 打包不保证被启用 |
| menuconfig 自动保存到片段、仓库没有 defconfig 等错误 | [构建说明](../skills/sdk-build/SKILL.md) 修正为基础 defconfig + fragments、菜单保存 .config、pack 重组 rootfs |
| GPIO/风扇模式、固定设备号、MHI ttyUSB 等错误及破坏命令 | 应用技能改为先查事实、发现设备、最小单项闭环；风扇使能不是温控手动/自动切换，写值可能被 notifier 覆盖 |
| RKNN/Qt/媒体依赖凭运行库就假定齐全、RTP称RTSP、DMABUF称全链路零拷贝 | 相应开发技能移除保证，明确头文件/模型/交叉工具/插件、协议及验证条件 |
| 服务自启循环解释、timer缺对应service、systemd套所有系统 | [服务流程](../skills/app-service/SKILL.md) 验证 PID1、显式 enable、完整 timer/service 配对 |
| 密码 echo 示例与无证据时长保证 | [环境流程](../skills/sdk-env/SKILL.md) 删除敏感示例及固定完成时长，注明实际检查范围 |

## 历史自动验证（不是当前可运行入口）

早期审计曾运行 `tests/skills-audit.rb`、`tests/qpi-flash-mock.sh` 与 M2-Linux 回归脚本，校验过当时的 YAML/链接、模板、能力映射和模拟烧录分支。相关脚本现已按用户要求删除，不能再给后来使用者提供这些命令，也不能把历史结果称为当前 SDK 的可重复验证。

路由案例期望仍不是执行结果。当前需按 [skills-selfcheck](../skills/skills-selfcheck/SKILL.md) 在目标 AI 客户端人工检查发现和路由；仅当真实执行时才能记录客户端版本、用例、实际读取文件及结果。文档自检不代替 shell/构建/设备功能验证。

### 本轮执行记录

- 历史检查时为 39 份技能、12 个模板；本次审计后技能目录增至 45 份，当前树须按入口逐项复核。
- 15 项能力映射、9 条路由静态案例曾经自洽；烧录模拟 46 项结果仅为历史记录，不能据此声称当前代码仍通过。
- 额外做了 3 条只读 AI 路由抽查：相机＋录音＋TF、纯录音、改 USB 相机并去录音。
   相机/音频主路由与否定项选择基本符合预期，但返回内容出现漏读 storage 事实依赖、
   擅自扩展格式/存储要求和未经核实的插件/总线建议。**因此不将抽查写成全通过。**
   已在 demo-design 补充事实读取清单、阻塞与设计选择区分及禁止臆造要求；后续仍需客户端复测。
- 复核时另发现旧上板验证文档仍有固定时长、全需 Wayland、可疑音频子命令及默认扫描建议，
   已重写 [sdk-board-test](../skills/sdk-board-test/SKILL.md)，以目标帮助和有界测试为准。

## 仍需完成或实板验收

1. **Debian rootfs 完整定制流水线尚未补齐**：覆盖前删除并回读、软链与权限元数据、持久删除清单、
   自定义 rootfs 正式接入打包；仅修改文档不能修复这些实现问题。
2. **烧录未实板验收**：Loader/Maskrom 不能仅凭 USB 模式自动证明 M2 板型；操作者需确认镜像/Loader 来源。
   热插拔竞态、USB 权限、实际 UF、复位启动和外设功能仍需单独授权与现场验证。
3. **分区/备份暂不自动化**：待建立设备身份绑定、真实分区布局与容量校验、文件来源匹配后再开放。
4. **应用示例未逐个上板**：已有相机模板的格式处理需适配；模型、第三方 SDK、媒体插件等必须实机发现并补齐。
5. **硬件历史资料不是当前状态快照**：保留原分册历史取证，但新工程不能照抄固定节点或旧配置。
6. **客户端接入不保证通用**：不同工具的技能发现、软链与优先级不同，交付时须完成客户端自检。

上述“未实际烧录、重启、格式化、录音录像或进行硬件驱动测试；未提交代码”是原审计阶段的历史记录，不代表之后的操作状态。