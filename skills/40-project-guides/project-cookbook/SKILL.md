---
name: project-cookbook
description: "Quectel PI M2 竞赛/毕设/课程设计参考方案：智能门禁、AI 相机、环境监测、RTSP/WebRTC 网关、GPIO 小车/机械臂、信息牌/kiosk；链接真实模板与工程，标明缺失依赖、实现和验收步骤，不声称六套完整可跑项目。WHEN: project, capstone, competition, course design, complete example, smart door, AI camera project, environment monitor, video gateway, robot car, 毕设, 竞赛, 课程设计, 完整例子, 案例, 做什么好, 门禁, 环境监测, 推流项目, 小车. DO NOT USE FOR: 单点功能（对应 app-*）、环境准备（sdk-env）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 项目参考方案，不是已完成项目交付包

本页提供**六类设计参考与集成路线**。仓库没有六套实现了识别/鉴权/传感协议/流服务/电机控制/GUI 的完整可跑工程；不得用省略函数或数据流图冒充成品。只有下面链接的源码/模板是实际存在的起点，仍需按设备与系统适配。

## 1. 真实代码入口与限制

| 入口 | 可复用内容 | 不能据此承诺 |
|---|---|---|
| [hello_demo](../../../projects/hello_demo/Makefile) | 现有 C 应用/Makefile | 外设已验证 |
| [M2-Linux smoke](../../../docs/examples/m2-linux-smoke/CMakeLists.txt) | Buildroot 应用构建起点 | Debian ABI 可混用或所有硬件通过 |
| [camera_demo](../../../docs/examples/camera_demo/main.c) | V4L2 流程参考 | 通用彩色采集：当前固定节点/RAW10/单平面，写 P5 包装原始数据，需修正格式与资源错误处理 |
| [12 个功能模板](../../../docs/templates) | hello/gpio/pwm/i2c/serial/camera/network/nvme/pcie/rtc/sysinfo/thread | camera_demo 是第 13 模板，或生成后可直接安全运行 |

build 下的缓存/二进制不是可信项目源码入口，也不是可复现交付。不要复制模板默认 GPIO、相机节点或未知写盘操作到用户项目。

## 2. 六类参考方案

| 方案 | 最小链路与技能 | 必须补齐 | 首次验收 |
|---|---|---|---|
| 教学识别/门禁演示 | [媒体](../../20-application/app-media/SKILL.md) → [AI](../../20-application/app-ai/SKILL.md) → [GPIO](../../20-application/app-gpio/SKILL.md) | 识别库/模型、授权逻辑、防重放、隔离驱动与安全状态；先用模拟输出不接真实门锁 | 固定测试输入下正确拒绝/允许并有审计日志；错误不触发输出 |
| AI 视觉相机 | 采集→预处理→RKNN→后处理→[视频](../../20-application/app-video/SKILL.md) | 匹配开发头文件/模型/标签、队列/线程、颜色与 stride、实际 RTSP 服务 | 单帧结果先对基线，再报整链路 FPS、延迟/丢帧及温度 |
| 环境监测站 | [总线](../../20-application/app-bus/SKILL.md) + [网络](../../20-application/app-net/SKILL.md) | 传感协议/CRC、单位/校准、HTTP/MQTT 库、鉴权/重试与数据存储 | 已知环境数据合理；传感器缺失、CRC 错/断网均明确报错 |
| RTSP/WebRTC 网关 | [视频](../../20-application/app-video/SKILL.md) + 网络 | 服务端/发布协议、鉴权、浏览器网关、并发/带宽预算 | 实际客户端可拉已配置 URL；浏览器另验信令/媒体与延迟 |
| 教学小车/机械臂 | 网络指令→状态机→GPIO/PWM→隔离电机驱动 | 合适电源/电平、急停、限位、指令超时、硬件失效保护 | 先断开负载验证控制与超时归安全状态，再在受控条件验硬件 |
| 信息牌/kiosk（墨水屏需另适配） | [GUI](../../30-advanced-quality/app-gui/SKILL.md) + 网络 + [服务](../../20-application/app-service/SKILL.md) | 真正 GUI 工程、显示后端/权限、刷新策略；墨水屏控制器协议与驱动 | 全屏/刷新、断网缓存、进程恢复及重启行为逐项验证 |

以上是预期验收要求，**不是已测结论**；以用户项目需求确定硬件清单、依赖许可证、系统和可复现实验步骤。

## 3. 集成中容易误用的事实

- SHT30 是命令式测量协议，不是 i2cget 地址 0x44 寄存器 0x00 读 word；发正确命令、等待转换、读 6 字节并检查每组 CRC/换算，具体参数依选定数据手册。AHT20 是另一套协议，不能共用伪寄存器读法。
- AI 当前 Debian sysroot 有 librknnrt，但无 rknn_api.h；模型/开发依赖逐项取得并核实，rknn_server 不是本地推理前提。
- rtph264pay→udpsink 不是 RTSP server；浏览器不因存在 RTSP URL 就能原生播放。DMABUF/io-mode=4 不保证全链路零拷贝。
- 先区分 MIPI、USB、IP 摄像头；节点/声卡/会话动态发现。RAW10 示例不是 ISP NV12 的直接替代。
- GPIO 必须按 gpiochip/base/占用和接线选，不能用摄像头复位、PCIe 电源或 40Pin 3V3 使能脚当空闲输出。电机/继电器不能直接由 SoC GPIO 驱动。
- Qt 的 host qmake 不会因 source build.sh 自动变交叉编译，服务/桌面能力亦不可跨 Debian/M2-Linux 假定。

## 4. 从参考方案到可交付工程

1. 按 [路由](../../00-start-here/qpi-sdk-index/SKILL.md) 分解模块；确认用户真实工程路径、系统与硬件，不先创建六个空壳目录。
2. 对每模块列“仓库已有/需取得/需实现/未验证”，先做只读发现，再由用户要求执行有界功能验证。
3. 按 [app-build](../../10-build-deploy/app-build/SKILL.md) 选择 12 模板之一或已有工程，只编正确目标。传感器读写、GPIO/PWM、网络发布都有副作用，不顺带启用/重启。
4. 单模块通过后再串联；包括错误处理、资源回收、断线/依赖缺失和恢复测试，不能只展示成功主循环。
5. 依系统安排 [服务](../../20-application/app-service/SKILL.md)/[rootfs 预置](../../10-build-deploy/sdk-rootfs/SKILL.md)，部署与现场测试转 [board-test](../../10-build-deploy/sdk-board-test/SKILL.md)；固件构建/烧录另按相应技能及授权。
6. 最终交付真实源码链接、依赖清单/版本、构建/启动/停止/恢复方法、测试数据与限制。没有模型、服务配置或实板验证就明确写缺项，不称“完整可跑”。
