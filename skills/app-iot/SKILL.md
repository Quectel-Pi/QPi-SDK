---
name: app-iot
description: "Quectel PI M2 设备侧 IoT 应用：设计 MQTT/HTTP(S)/WebSocket 客户端、TLS 身份验证、断网重连、消息缓存和数据上报；先核实 SDK 与 rootfs 中的实际库，不臆造可用 broker/平台包。WHEN: MQTT, HTTP API, HTTPS 上报, WebSocket, 设备接云, IoT 平台, 断网重连, 传感数据上报. DO NOT USE FOR: Wi-Fi/以太网连通性（app-net）、传感器总线读取（app-bus）、视频推流（app-video）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# IoT 客户端与数据上报

## 1. 先确认链路和目标平台

明确数据来源、协议（MQTT/HTTP(S)/WebSocket）、broker/API 地址、端口、TLS 要求、设备身份、上报频率、离线时长、数据敏感级别、消息丢失容忍度与目标系统。先用 [app-net](../app-net/SKILL.md) 验证接口、路由、DNS、目标端口和实际 TLS 时间/证书条件；“能 ping 通”不等于 MQTT/HTTPS API 可用。

如果需求来自 I2C/SPI/UART/CAN、相机或 NPU，先分别加载 [app-bus](../app-bus/SKILL.md)、相应硬件分册和开发流程；不要在网络线程中直接做长时间总线轮询或图像推理。

## 2. 库和系统依赖先盘点

M2-Linux 应用优先走 [buildm2linuxapp](../app-build/SKILL.md) 及发布 SDK。SDK 对比记录验证过 OpenSSL 开发环境，但**没有证明 Mosquitto/MQTT 客户端、libcurl 或 WebSocket 库在所有 SDK/rootfs 中存在**。开始编码前检查目标 sysroot 的头文件、库、`.pc`/CMake config、架构和传递依赖；之后在最终板端检查运行库、证书与时间数据。系统 package 管理器按目标实查，M2-Linux 不假定 apt/opkg。

优先选择一个可复现、目标 ABI 匹配的客户端库，声明版本、来源、许可证和交付方式。没有匹配 TLS 库时不要降级为明文或关闭证书校验；先补齐依赖或向用户说明阻塞。

## 3. 应用可靠性设计

- 连接建立与发布都设连接/读写超时；断线用有上限的指数退避并加随机抖动，避免无限 tight loop。
- MQTT 选择 QoS、retain、client ID 和 topic ACL 应基于平台合同；QoS 不是业务恰好一次处理保证。HTTP 请求需幂等键/重复提交策略，API 返回码与业务码分开处理。
- 离线缓存必须有容量上限、保留策略、掉电一致性和回放顺序；写盘频率与 eMMC 寿命、剩余空间一起评估。禁止无界队列或默认把整条消息无限写日志。
- TLS 校验服务器证书和主机名；私钥、token、Wi-Fi 密码不进源码、固件明文、命令行参数、日志或模型对话。配置权限按最小权限，凭据只从用户安全渠道注入。
- 上报数据先定义 schema、单位、时间戳、固件/应用版本、错误码和隐私字段；不上传无关序列号、MAC、位置或原始音视频。
- 多线程队列、优雅退出与信号处理必须有界；网络失败时设备本地采集策略应由需求决定，而非默认阻塞传感器。

## 4. 最小验证矩阵

1. 有效证书/主机名下成功连接、认证和一次最小消息往返。
2. 错误凭据、过期/不匹配证书、DNS 不可用、目标端口拒绝时安全失败，不泄露秘密、不无限重试。
3. 运行中断网后恢复，检查退避、队列上限、重复/丢失语义和恢复顺序。
4. 重启后只验证需求要求持久化的数据；若写入 userdata/TF/NVMe，遵循存储技能及用户授权。
5. 记录 broker/API、协议版本、库版本、时间、返回码和脱敏日志；没有真实服务端凭据时只报告本地构建或模拟检查，不称云端联调通过。

相关：[网络连接](../app-net/SKILL.md)、[运行时盘点](../app-runtime/SKILL.md)、[构建](../app-build/SKILL.md)、[环境监测参考方案](../project-cookbook/SKILL.md)。
