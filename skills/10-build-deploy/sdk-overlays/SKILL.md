---
name: sdk-overlays
description: "Quectel PI M2 设备树 overlay：核对内建 dtbo、自定义无 CPP overlay 编译与 Debian rootfs 打包；板端 qpi-config 标记由配套 U-Boot 在下次启动应用，不是运行时 configfs。自定义 dtbo 需另证启动加载支持。WHEN: device tree overlay, dtbo, disable uart, disable i2c, qpi-config, overlay compile, 设备树覆盖, 启用外设. DO NOT USE FOR: 内核驱动（kernel-driver）、板级 DTS 参数修改（sdk-devicetree）、普通 GPIO（app-gpio）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 设备树 Overlay：编译、打包和启动加载分开验证

## 1. 实际机制

本板已支持的外设开关由 `qpi-config` 写标记文件，**配套 U-Boot 在重启后的启动阶段应用 dtbo**，不是 Linux 运行时 configfs 热加载。
不能把 extlinux 的基础 `FDT` 当成 overlay 列表，不能凭内核有 overlay 配置就宣称运行时加载可用。
仓库没有完整 U-Boot 源码；预编译 U-Boot 的标识/哈希检查只是必要条件，不是自定义 overlay 加载能力的证明。

qpi-config 来自 sysroot，当前版本可在 `$SYSROOT/usr/sbin/qpi-config` 核实；该自动提取资源不随 Git 提交，不使用本地副本链接。部署前还必须检查板端版本；不要为查帮助误发写配置命令。

| 板端命令形式 | 当前已核实行为 |
|---|---|
| `qpi-config {i2c3\|i2c7\|spi1\|uart1} {enable\|disable}` | root 执行；disable 创建 /etc/qpi-config/对应外设.disabled，enable 删除标记；重启后由配套 U-Boot 应用 |
| `qpi-config can0 {enable\|disable}` | 新版 M2 固件支持；写入/删除 `/etc/qpi-config/can0.enabled`，需配套 U-Boot 与 `can0-enable` DTBO 并重启；旧固件未必支持 |
| `qpi-config usb0 {host\|peripheral}` | 独立 USB 模式配置，需重启生效；另见 USB 分册，不用于任意 overlay |

花括号/竖线表示可选项，不能原样作为 shell 命令执行。当前没有通用 `overlay enable <name>` 或 `pwm2 enable` 命令；CAN0 开关只在新版固件提供。
DTBO 存在不代表旧版 qpi-config/U-Boot 具备对应启用能力；部署前核对三者版本配套。
2026-12-29 的 Debian 13.7 样板中，CAN0 DTBO 已存在，但板端 `qpi-config --help` 未列出 CAN0；不可仅凭文件存在就按上表执行 CAN0 切换。

## 2. Debian 的来源和产物

| 来源 | 处理与输出 |
|---|---|
| kernel 的 Rockchip Makefile | 声明五个 M2 dtbo：i2c3-disable、i2c7-disable、spi1-disable、uart1-disable、can0-enable；由 `buildkernel` 编出 |
| overlay/overlay-debian/ 一级目录的 `*.dts` | 如有自定义源码，`buildall` 流程用 `dtc -@` 编译；仍需配套加载逻辑 |
| build/overlays/ | `buildall` 每次清旧 dtbo，编译自有源码，再复制 Makefile 当前声明的 M2 内建产物；不是收集内核目录中所有历史 dtbo |
| 最终 rootfs 的 `/boot/overlays/` 与 `/usr/share/qpi-config/overlays/` | `buildall` 组装阶段写入并 dump/cmp 校验 dtbo；后一路径供配套 U-Boot 启动时加载；普通应用 overlay 的能力不能据此外推 |

M2-Linux 不自动复用这一套 Debian 自定义 overlay 编译/打包入口；需要单独核对其 rootfs 与启动固件。不要把 Debian dtbo 放置路径等同于两系统统一加载接口。

## 3. 自定义实验仅保证到编译/打包阶段

先读 [硬件与设备树约束](../sdk-devicetree/SKILL.md#L16)。只有确认无冲突后才写 overlay。
已有 disable 源码可作结构参考：`/dts-v1/;`、`/plugin/;`、fragment、真实 target label、`__overlay__` 和 status；不提供随意占脚教程。

在 SDK 根目录，后续操作顺序是：

```bash
source build.sh
buildall          # 编译内核、设备树 overlay，并生成完整固件
```

[编译实现](../../../tools/build-kernel.sh)的 `build_overlays()` 函数直接调用 `dtc -@ -I dts -O dtb`，没有 CPP 预处理；定位时按函数名及调用语句核对，不沿用旧行号。自定义源码若含 `#include` 或宏，不能承诺此入口直接可编；板级 DTS 走 Kbuild，见设备树技能。
构建后在 build/Image/rootfs.img 中分别 stat/dump `/boot/overlays/实际名称.dtbo` 和 `/usr/share/qpi-config/overlays/实际名称.dtbo`，与 build/overlays 中同名文件 cmp；目标名称以实际输出为准。底包自带但未由 SDK 构建的 overlay 应保留，不应清空该目录。
**文件进入镜像不等于被加载**。新名称/新标记协议必须另有配套 U-Boot 支持证据和上板验收；当前不能许诺“自定义编译成功后就能 qpi-config 启用”。

## 4. 板端验证分两步

1. 只读发现：确认 M2 compatible、实际 qpi-config 版本、`/boot/overlays` 与 `/usr/share/qpi-config/overlays` 内容、`/etc/qpi-config` 标记及运行设备树属性。
2. 只有用户明确批准外设切换和重启后，才使用上表已支持的单一开关；记录旧状态和恢复方式，再按安全维护流程重启。

重启后核对运行树 status、对应设备节点和驱动日志；只看到标记或 dtbo 文件不能证明 U-Boot 已应用，也不能证明外设可用。
交付固件按 [安全整包烧录](../sdk-flash/SKILL.md#L1)处理，不推荐单分区或备份命令。

相关：[DTS](../sdk-devicetree/SKILL.md#L1)、[构建](../sdk-build/SKILL.md#L1)、[40Pin](../../50-hardware-facts/40pin/SKILL.md#L1)。
