---
name: sdk-devicetree
description: "Quectel PI M2 设备树修改：核对真实 DTS include 链与硬件占用，在 kernel 源码中修改节点，通过内核构建完成 CPP 与 DTB 编译，再生成匹配 boot/整包并核验。WHEN: device tree, DTS, DTSI, DTB, pinctrl, regulator-fixed, gpio-hog, 改设备树, 加节点, 改引脚, 设备树不生效, fdtget. DO NOT USE FOR: 已支持外设的 qpi-config 开关（sdk-overlays）、整体内核配置（sdk-build）、驱动实现（kernel-driver）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 设备树修改：真实 include 链与安全构建

## 1. 先确认改动落点

[顶层入口](../../kernel/arch/arm64/boot/dts/rockchip/rk3576-quectel-pi-m2-linux.dts#L11)同时包含三个文件，不是 dtsi 反过来包含顶层 dts：

```text
kernel/arch/arm64/boot/dts/rockchip/rk3576-quectel-pi-m2-linux.dts
├── rk3576.dtsi
├── rk3576-linux.dtsi
└── rk3576-quectel-pi-m2-linux.dtsi
    ├── rk3576-quectel-pi-common.dtsi
    ├── rk3576-quectel-pi-m2-audio.dtsi
    ├── display/dsi-panel-waveshare-auto-m2.dtsi
    └── display/rk3576-hdmi-m2.dtsi
```

[板级 include](../../kernel/arch/arm64/boot/dts/rockchip/rk3576-quectel-pi-m2-linux.dtsi#L8)后还有节点覆盖；修改前要读完整相关节点及后续覆盖。
M2 专属变更优先放在板级 dtsi 或对应音频/显示分册文件；common 和 SoC 文件影响面更广，不能当实验草稿。
两套系统都使用仓库 kernel 源码，先判断是否允许同时影响 Debian 和 M2-Linux。不要改 build 中的镜像源码副本。

## 2. 不提供随意占脚的通用教程

新器件必须先核实原理图、连接器、供电、电平、地址、已有驱动 binding 和引脚占用，再决定 compatible、reg、pinctrl、interrupt、regulator 或 gpio-hog。
禁止把下列在用引脚当“任意示例”：

| 引脚 | 已有用途 | 风险 |
|---|---|---|
| GPIO3_D5 | 摄像头 reset | 占作中断或 hog 会影响摄像头 |
| GPIO4_B0 | PCIe 电源使能 | 占作自定义 regulator 会冲突 |
| GPIO0_C7 | 40Pin 电源使能 | 不可套用为普通 gpio-hog |
| GPIO4_A7 | 板级 3V3 使能 | 不可删除、改极性或照搬为 PCIe 电源 |

硬件依据先读 [外设总览](../peripherals-overview/SKILL.md#L1)及对应分册。信息不足时只定位节点并列出待确认项，不写可直接执行的危险 DTS。
仅切换已支持的 40Pin 外设，优先参考 [标记文件开关机制](../sdk-overlays/SKILL.md#L1)，不要误称运行时 configfs 加载。

## 3. 编译必须经过内核构建

板级源码有 `#include` 和绑定宏，不能直接 `dtc -I dts` 当语法检查。让 Kbuild 完成 CPP、include 和 DTB 编译。
以下是后续构建说明，不是审计时要执行的命令：

```bash
source build.sh
# Debian：编内核/DTB/配套模块，再生成 Debian FIT。
buildkernel
buildboot
# 需要完整固件时可直接 buildall；不要只编完 DTB 就声称 boot 已更新。
```

Debian DTB 位于 kernel/arch/arm64/boot/dts/rockchip/rk3576-quectel-pi-m2-linux.dtb，FIT 位于 kernel/boot.img；`buildkernel` 可能产生传统格式 boot，仍需 `buildboot` 或完整打包中的 FIT 步骤。

M2-Linux 使用 `buildm2linux kernel`，独立输出到 build/m2-linux/kernel，包含 DTB、FIT boot 和配套模块覆盖目录；默认 `buildm2linux` 再将它们一起打包。
不要用 Debian 的 `buildboot` 处理 M2-Linux 产物；历史参数 `buildm2linux all` 仅走基线 rootfs 流程，不编新内核。

## 4. 核验编译产物与运行时

先列出实际节点名，再读属性，不使用 `/i2c@xxxx` 之类假地址。以下只读例子针对 Debian 编出的 DTB：

```bash
dtb=kernel/arch/arm64/boot/dts/rockchip/rk3576-quectel-pi-m2-linux.dtb
fdtget -l "$dtb" /
fdtget -t s "$dtb" / model
fdtget -t s "$dtb" / compatible
```

按输出逐级 `fdtget -l` 找到目标节点，再核对本次修改的属性、值和状态。M2-Linux 改用独立输出中的 DTB。
节点没有 status 属性不等于 disabled；节点启用也不证明驱动已 probe。

交付链逐层确认：源码 include/覆盖 → 实际 DTB 内容 → 对应 FIT → 最终整包的 boot 与配套 rootfs → 板端运行树和驱动日志。
板端只读核对可用：

```bash
adb shell 'tr "\000" "\n" < /proc/device-tree/compatible'
adb shell 'tr -d "\000" < /proc/device-tree/model; echo'
adb shell 'find /proc/device-tree/ -name status | head -40'
adb shell dmesg
```

运行树可能还受到 U-Boot overlay 和旧标记文件影响；检查真实加载路径，不能仅凭 model 判断使用了哪一版 DTB。
当前 [安全烧录入口](../../tools/flash/qpi-flash.sh#L30)拒绝单分区与备份；不要建议默认烧 boot/rootfs 单分区。实际整包烧录、重启及硬件验收必须另行获得明确授权，遵循 [烧录技能](../sdk-flash/SKILL.md#L1)。

## 5. Overlay 与验收边界

内核 Makefile 当前声明 i2c3-disable、i2c7-disable、spi1-disable、uart1-disable、can0-enable 五个 M2 dtbo；Debian 自有目录另有 pwm2-disable 源码。
自定义 overlay 的编译、放入 rootfs 和 bootloader 选择加载是三件事；编译成功不保证已获得启用入口，详见 [overlay 技能](../sdk-overlays/SKILL.md#L1)。

- [ ] 确认硬件占用和系统影响，不使用虚构 compatible/供电/引脚示例。
- [ ] Kbuild 编译通过，实际 DTB 属性正确，配套 FIT 与整包已更新。
- [ ] 板端运行树、probe 日志和外设功能分别验证；未上板就明确写“仅主机验证”。

相关：[构建](../sdk-build/SKILL.md#L1)、[驱动](../kernel-driver/SKILL.md#L1)。
