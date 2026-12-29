---
name: app-bus
description: "Quectel PI M2 总线应用：I2C i2cdetect/i2cget/i2cset/i2ctransfer、SPI spidev、UART termios、CAN socketCAN、RTC hwclock；先核实总线编号、40Pin 复用、设备协议和占用再读写。WHEN: I2C, i2cdetect, i2cget, i2cset, i2ctransfer, SPI, spidev, spidev_test, UART, serial, termios, baud rate, CAN, can-utils, socketcan, RTC, hwclock, 读传感器, 串口通信, 波特率, 总线编号. DO NOT USE FOR: GPIO/PWM（app-gpio）、USB 接口问题（usb）、相机适配（camera）、总线 DTS（sdk-devicetree）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 总线应用：发现 → 查协议 → 有界验证 → 编程

## 1. 安全边界与发现

先查 [40Pin](../../50-hardware-facts/40pin/SKILL.md)、[外设矩阵](../../50-hardware-facts/peripherals-overview/SKILL.md) 及当前设备树/占用。确认电压、共地、上拉、复用和已接设备；**读操作也可能有副作用**，I2C 扫描会发起总线事务，不是纯只读发现，不默认扫内部电源/音频/相机总线。不用 -f 强抢驱动。

```bash
i2cdetect -l
ls /dev/i2c-* /dev/spidev* /dev/ttyS* /dev/rtc* 2>/dev/null
cat /proc/tty/driver/serial
cat /proc/bus/input/devices
ip -details link show
```

板级总线归属需再与 aliases 和实际枚举对应：

| 控制器 | 板级用途 |
|---|---|
| I2C0 | J1201 触摸/背光 |
| I2C2 | ES8389 0x10、PCF8563 兼容 RTC 0x51 等共享设备 |
| I2C3 / I2C7 | J1501 扩展 |
| I2C4 / I2C5 | J1002 Camera1 / J1001 Camera2 |

M2 `qpi-config` 的 40Pin 开关依板端版本而异。i2c3/i2c7/spi1/uart1 写标记后由配套 U-Boot 在重启时应用；只有 `qpi-config`、U-Boot 和 DTBO 配套的固件才提供 CAN0 开关。2026-12-29 的 Debian 13.7 样板虽有 CAN0 DTBO，`qpi-config --help` 却未列出 CAN0。实际命令以板端版本为准；没有 PWM2 子命令。

## 2. I2C 协议与代码

- 只在确认外接总线、地址范围及器件允许的探测方式后扫描。UU 表示地址被驱动占用，**不证明器件在线或功能正常**；先查 sysfs driver 与 probe 日志。
- i2cget/i2cset 是 SMBus 风格事务，不能套所有 I2C 器件。寄存器宽度、字节序、是否需要 repeated START、转换延迟、CRC、读清除位都按数据手册。
- **SHT30 不是“寄存器 0x00 读 word”器件**：需发测量命令、等待转换、读温湿度数据和 CRC。未取得协议与依赖时只列实现步骤，不给 i2cget 伪读数。
- C 程序检查 open、ioctl、read/write 的返回值；短传输、EINTR、超时分别处理。需要组合传输用 I2C_RDWR + i2c_msg，不能把分离 write/read 宣称等价于 repeated START。全部失败分支 close。
- [I2C 模板](../../../docs/templates/i2c/main.c) 默认不发起事务；显式提供总线、7 位地址和 8 位寄存器后，仅执行一次写寄存器地址再读一字节的组合事务。只用于已核对协议的外接 I2C 设备，不扫总线、不强制访问已绑定设备；不适用于 GT911 这类使用不同寄存器地址宽度的设备。

## 3. SPI

枚举 /sys/bus/spi/devices 和真实 spidev 节点；先核对 mode、bits_per_word、最大频率、片选编号和外设协议。[40Pin](../../50-hardware-facts/40pin/SKILL.md) 中 SPI1 与 RGMII1 存在复用冲突。

spidev_test 会真实发送数据，回环测试必须明确 MOSI/MISO 接法、片选下没有被误驱动的器件后才运行。C 程序检查每个 SPI_IOC_* 返回值；spi_ioc_transfer 的 tx_buf/rx_buf 使用与 UAPI 匹配的整数类型转换，缓冲区生命周期覆盖同步 ioctl。

## 4. UART

- J1502 是 DBG console（ttyFIQ0），不当普通 UART 测试口；BT 用 bt-tty 解析（当前 UART4），不能抢 BT 串口。
- 40Pin UART1 先确认开关、实际 tty 节点、无 getty/其他进程占用。USB 串口、PCIe MHI 通道与 SoC ttyS 分开识别。
- termios 流程：open(O_NOCTTY) → tcgetattr → cfmakeraw → 波特率/8N1/软硬流控 → VMIN/VTIME → tcsetattr；每一步检查错误并在退出时恢复/关闭。
- write 不保证一次发完；read 根据协议组帧，处理短读、EINTR、超时和断开。TX/RX 交叉，共地，不能把 RS232 电平直接接 TTL。

## 5. CAN

基础 M2 DTS 的 CAN0 disabled；按 [40Pin 的 CAN 标记与重启工作流](../../50-hardware-facts/40pin/SKILL.md) 核对 qpi-config、U-Boot、DTBO 与内核驱动是否配套。启用/停用会改写标记并需重启，是硬件状态变更，必须先确认。

外部 CAN 必须有电平匹配的收发器、共地与正确终端电阻。先确认经典 CAN 或 CAN FD，再设置双方 nominal/data bitrate；只向 can-utils 传该板实际支持的选项。内部 loopback 不验证外部引脚；启动接收端后再有界发送，不能凭 TX 计数判定物理总线通过。

## 6. RTC

先枚举 /sys/class/rtc/rtc*/name，确认 PCF8563 兼容 RTC 对应节点；读 name/date/time/since_epoch，或使用已核实的 hwclock 只读参数。板级事实与 BusyBox 包装差异见 [RTC 与按键](../../50-hardware-facts/rtc-keys/SKILL.md)。

设置系统时间、写 RTC、设置 alarm 分别需要用户明确需求；核对 UTC 与 NTP，不能顺带 date -s 或 hwclock -s/-w。能设置 alarm **不等于**深睡唤醒链路已验证，后者转 power-pm。

## 交付检查

列出板型/系统、节点发现证据、外设协议与接线、复用/占用、执行过的操作、返回值和未验证事项。编译按 [app-build](../../10-build-deploy/app-build/SKILL.md)，改节点按 [sdk-devicetree](../../10-build-deploy/sdk-devicetree/SKILL.md)。
