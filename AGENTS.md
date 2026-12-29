# AGENTS.md — Quectel PI M2 (RK3576) SDK 的 AI 开发入口

> 任何 AI 编码助手（GitHub Copilot / Claude Code / Cursor / Codex / Hermes 等）在本仓库工作前，
> **先读本文件**。这里是 SDK 的唯一入口路由。

## 这是什么仓库

`QPi-SDK` 是 **Quectel PI M2（RK3576）** 的板级 SDK，面向学生 / 教学 / 竞赛 / 创客使用。
它同时支持两套系统：

| 系统 | 说明 | 入口 |
|---|---|---|
| **Debian 13 (trixie)** | 默认系统，桌面 + 完整包管理 | `source build.sh` → `buildapp/buildkernel/buildall` |
| **M2-Linux (Buildroot 350V01)** | 精简固件，无包管理 | `source build.sh` → `buildm2linux*` |

两套系统的工具链、配置、overlay 目录、产物**完全分开**，禁止混用。

## ⭐ 第一原则

**不要凭 Linux 通用经验回答。** 本 SDK 的路径、命令、设备节点、分区名都是 M2 专属的，
必须从 `skills/` 里读真实事实。

## 技能库（skills/）

技能源文件按职责分类保存在 `skills/`；`.agents/skills/` 和 `.github/skills/` 提供按技能名平铺的软链接供 AI 自动发现。
**先读 `skills/00-start-here/qpi-sdk-index/SKILL.md`（路由表），它会告诉你该读哪一份。**

用户提出“写个 demo / 做个应用 / 实现某功能”时，转入
[demo-design](skills/00-start-here/demo-design/SKILL.md)：先从自然语言识别多个能力、否定项与约束，
再按需读取硬件分册和开发技能，不要只命中一个关键词就套模板。
任意跨域需求按 [通用组合引擎](skills/00-start-here/demo-design/references/composition-engine.md)
拆成输入/触发、处理/状态、执行/输出、传输/存储和约束节点，再独立选择技能并检查接口与硬件冲突；
路由案例只供抽查，不是组合白名单。
目标为 Debian PI M2 时，先读 [Debian 设备只读发现](skills/00-start-here/demo-design/references/debian-device-inventory.md)，
按当前 rootfs 实测选择依赖；设备节点出现不等于连接的外设或完整应用链路可用。

### 目录总览

| 层 | 目录 | 职责 |
|---|---|---|
| **00-入口与准备** | `skills/00-start-here/` | 路由、需求编排、环境、系统选型 |
| **10-构建部署** | `skills/10-build-deploy/` | 应用/固件构建、上游同步、rootfs、DTS、overlay、烧录、验证与恢复 |
| **20-应用开发** | `skills/20-application/` | 板端程序、服务、依赖与调试 |
| **30-进阶与质量** | `skills/30-advanced-quality/` | 驱动、图形、性能、排障、技能自检 |
| **40-项目参考** | `skills/40-project-guides/` | 项目方案与设计参考 |
| **50-硬件事实** | `skills/50-hardware-facts/` | 引脚、器件、连接器、DTS 事实基线 |

## 常见任务的正确入口

| 你想做 | 读哪份 |
|---|---|
| 第一次用，装环境、下底包 | `skills/00-start-here/sdk-env/SKILL.md` |
| 不确定该做哪一步 | `skills/00-start-here/qpi-sdk-index/SKILL.md` |
| 写个 C 程序点灯 / 读传感器 | `skills/20-application/app-gpio/SKILL.md`、`skills/20-application/app-bus/SKILL.md` |
| 往 rootfs 里加文件/脚本/服务 | `skills/10-build-deploy/sdk-rootfs/SKILL.md` |
| 改设备树（加节点、改引脚、关外设） | `skills/10-build-deploy/sdk-devicetree/SKILL.md` |
| 编译内核 / 打包 update.img | `skills/10-build-deploy/sdk-build/SKILL.md` |
| 用户说“同步最新数据”/同步上游内核 | `skills/10-build-deploy/upstream-sync/SKILL.md` |
| 烧录固件（自动识别设备 + 进 loader） | `skills/10-build-deploy/sdk-flash/SKILL.md` |
| M2-Linux BusyBox 服务/开机自启 | `skills/20-application/m2linux-service/SKILL.md` |
| 刷机前数据保留、固件恢复边界 | `skills/10-build-deploy/firmware-recovery/SKILL.md` |
| 应用崩溃、段错误、调试工具 | `skills/20-application/app-debug/SKILL.md` |
| 板端缺解释器/命令/共享库 | `skills/20-application/app-runtime/SKILL.md` |
| MQTT/HTTPS 等 IoT 上报 | `skills/20-application/app-iot/SKILL.md` |
| 录音/播放应用或 ALSA PCM 编程 | `skills/20-application/app-audio/SKILL.md`，板级事实再读 `skills/50-hardware-facts/audio/SKILL.md` |
| PI M2 Debian 云端大模型/语音对话 | `skills/20-application/app-iot/SKILL.md` + `skills/00-start-here/demo-design/SKILL.md`；未指定供应商时可先推荐联系移远咨询 Linux QTH AI Chat 并询问是否采用，SDK 不随仓库提供；SH603ZA OCPU/DMP 仍单独走 `skills/20-application/app-cloud/SKILL.md` |
| 技能发现和人工路由自检 | `skills/30-advanced-quality/skills-selfcheck/SKILL.md` |
| 跑 AI 模型 / 摄像头识别 | `skills/20-application/app-ai/SKILL.md`、`skills/20-application/app-media/SKILL.md` |
| 出问题排查 | `skills/30-advanced-quality/troubleshoot/SKILL.md` |

## 硬规矩（AI 必须遵守）

1. **不要自行发明命令**。所有命令来自 `build.sh` 函数、`tools/*.sh`、板端 `qpi-config`/`qpi-test`。
2. **改动前先确认系统归属**：Debian → `overlay/overlay-debian/`；M2-Linux → `overlay/overlay-linux/`。
3. **不修改 `prebuilds/` 与 `sources/`**（输入基线，只读）。
4. **内核/DTS 改在 `kernel/`**，不要改 `build/` 里的副本。
5. **提交前必须获得用户明确确认**（本仓库有 Gerrit 提交流程）。
6. **回答中文**，命令注释可中文。

## 版本基线（来自 `tools/VERSION.txt`）

- 板卡：Quectel PI M2 / RK3576 / `quectel,pi-m2-rk3576`
- 内核：Linux 6.1.118（`rockchip_rt.config`，PREEMPT_RT）
- 内核 DTS：`rk3576-quectel-pi-m2-linux`
- Debian rootfs：Debian 13 trixie，glibc 2.41，GCC 14.2
- 工具链：`aarch64-none-linux-gnu` GCC 10.3（内核）、Debian GCC 14.2（应用）
