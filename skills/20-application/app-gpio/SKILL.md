---
name: app-gpio
description: "Quectel PI M2 GPIO/PWM/按键/风扇/外接舵机执行器/40Pin 应用：先查 gpiochip/base、占用与复用，区分 sysfs/libgpiod 版本；板载 LED 裸 PWM、风扇 hwmon 与内核温控、gpio-hog 和 qpi-config。WHEN: GPIO, LED blink, PWM, servo, actuator, motor control, fan control, button read, sysfs gpio, libgpiod, gpiodetect, gpiochip, pwmchip, qpi-config, 40pin mux, 舵机, 电机控制, 执行器, 点灯, 闪烁, 风扇调速, 按键, 引脚复用, GPIO 编号. DO NOT USE FOR: I2C/SPI/UART（app-bus）、设备树改法（sdk-devicetree）、显示摄像头（app-media）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# GPIO / PWM：先验证归属，禁止拿电源脚做实验

## 1. 发现与禁用示例脚

先读 [外设矩阵](../../50-hardware-facts/peripherals-overview/SKILL.md) 和 [40Pin](../../50-hardware-facts/40pin/SKILL.md)，结合当前 DTS、pinmux、consumer 与外接电路选脚。**没有通用于所有固件的“空闲 GPIO 编号”**。

禁止将下列脚当点灯、输入或 gpio-hog 教学示例：GPIO0_C7 是 40Pin 3V3 使能；GPIO4_A7 是整板 3V3；GPIO3_D5 是 Camera0 reset；GPIO4_B0 是 PCIe 电源。旧示例的 GPIO 全局编号 508 不适用于当前样板。

**输入测试候选：J1501 第 11 脚 `GPIO2_B6`。** Bank 2、offset `8 + 6 = 14`；Debian 13.7 样板枚举为 `/dev/gpiochip2`，pinmux 查询为 `MUX UNCLAIMED`、`GPIO UNCLAIMED`。该样板旧 sysfs base 为 64，对应全局号 78，但新 [GPIO 模板](../../../docs/templates/gpio/main.c) 使用字符设备 v2：默认输入模式运行 `./gpio_demo /dev/gpiochip2 14`。其他板端先按控制器标签和 pinmux 重新核对。空脚电平不可预期；确认 3.3V 接线、外设和占用前不得运行输出模式。

板端只读发现：

```bash
gpiodetect
gpioinfo --help
cat /sys/kernel/debug/gpio
for c in /sys/class/gpio/gpiochip*; do
    [[ -d "$c" ]] || continue
    printf '\n%s\n' "$c"
    cat "$c/label" "$c/base" "$c/ngpio"
    readlink -f "$c/device"
done
for c in /sys/class/pwm/pwmchip*; do
    [[ -d "$c" ]] || continue
    printf '%s -> %s\n' "$c" "$(readlink -f "$c")"
    cat "$c/npwm"
done
```

debugfs 或工具不可用时记录限制，不为读状态自动挂载/抢占。gpioinfo 未显示 consumer 也不证明电气安全，仍需查 pinctrl/电路。

## 2. 编号与接口

- bank 内 line offset = 组(A/B/C/D 对应 0/1/2/3) × 8 + 引脚号。
- bank×32+offset 是常见 SoC 编号表达，**不是 Linux sysfs 全局号的保证**；sysfs 全局号要用匹配控制器的实际 base+offset。
- gpiochip 的序号不保证等于 bank；通过 label、device/DT 对应，确认 offset < ngpio。
- sysfs GPIO 是旧 ABI，只有运行内核提供时才可用；新应用优先字符设备/libgpiod。libgpiod v1/v2 的 CLI 和 C API 不兼容，先查版本/帮助，不能混用 gpiod_line_* 与 v2 request API。
- 写方向、电平或 gpioset 前逐项确认用户目标、有效电平、初始安全值和释放后的状态。gpioset 退出后不保证保持输出；请求生命周期要覆盖控制期，错误时释放本进程成功请求的资源，不能释放别人的 export。
- EBUSY 时查 owner，不强制解绑；改 direction=out 可能先输出低，关键外设需用对应接口的原子初值语义，避免毛刺。

## 3. 板载 LED：裸 PWM，不是 LED class

依据 [LED 分册](../../50-hardware-facts/led/SKILL.md) 及 common DTS：PWM0_CH0_M0 → Q0402 → D0407；控制器标识为 27330000.pwm。用设备路径定位 pwmchip，不硬编码 pwmchip0；**风扇不是裸 PWM，见下一节**。

用户明确要求点灯后：核实通道未被其他 consumer 使用 → 记录旧状态/是否本进程导出 → 导出对应通道 → disable → 写有效 period → polarity=normal → duty_cycle≤period → enable。若已有有效 period 且原 duty 大于拟设新 period，先在旧 period 下清零 duty 再缩短 period；新导出 period=0 时先设有效 period，不提前写 polarity/enable。每步检查错误，先小占空比验证。收尾恢复原状态，仅 unexport 自己导出的通道。

不要把 LED 当 GPIO，也不凭 gpio-leds 的 EBUSY 断定与 LED PWM 是同一脚；分册已记录两者不是同一个 pin。改变 period 时遵守驱动限制，不复制错误的秒/纳秒换算。

## 4. 风扇：hwmon + 内核温控 notifier

按 hwmon*/name=pwmfan 并结合 device 链接定位，不能写死 hwmon6。pwm1 是 0–255 的控制值，**不是实测 RPM**；没有 fan1_input 时不能报告转速。

若没有 `pwmfan`，先查运行设备树的风扇节点及驱动绑定并报告缺失，不继续读写猜测的 hwmon/PWM 路径。PWM 控制器可见不等于 `pwm-fan` 已绑定。

源码 [pwm-fan.c](../../../kernel/drivers/hwmon/pwm-fan.c) 的 pwm1_enable：

| 值 | 源码语义 |
|---|---|
| 0 | 无条件停用 PWM/供电；正值 pwm1 请求被忽略 |
| 1 | pwm_disable_reg_enable：停用状态下 PWM 关、regulator 保持开 |
| 2 | pwm_enable_reg_enable：停用状态下 PWM 与 regulator 保持开 |
| 3 | pwm_disable_reg_disable：停用状态下 PWM/供电均关 |

1/2/3 控制 PWM/供电在停用等路径的行为；**不是手动/自动/保护模式开关**，已启用时切换不一定马上改变输出。不能说 3 永久禁止再次起转。正常演示按 [风扇分册](../../50-hardware-facts/fan-thermal/SKILL.md) 只读温度和档位；获准手动写 `pwm1` 时，`pwm1_enable` 为非 0 不必先改成 2，写入**不会关闭温控**。

Rockchip SYSTEM_MONITOR_CHANGE_TEMP notifier 根据 DTS temp-trips 与 cooling-levels 更新目标 state，可能覆盖人工 pwm1；不能用 enable=2“恢复自动”。本次只读查看，不为排障停风扇/解绑驱动/启动压测。风扇 PWM 已被内核申请，禁止再 sysfs export。

## 5. 按键、复用和固定输出

- 板载按键先读 /proc/bus/input/devices 与 event*/device/name，再选正确事件节点；VOL_UP/BOARD_ID 是 ADC 语义，不能改电源 GPIO 为输入轮询。详见 [RTC/按键](../../50-hardware-facts/rtc-keys/SKILL.md)。
- qpi-config 只支持 i2c3/i2c7/spi1/uart1 的 40Pin enable/disable，需重启；PWM2 不走该命令。冲突是按具体引脚与 RGMII/SAI/HAT 判断，不是所有接口彼此一律互斥。
- gpio-hog 属于 [DTS 工作流](../../10-build-deploy/sdk-devicetree/SKILL.md)，必须先确认本脚确为目标电路且无既有 regulator/consumer；不提供占用电源脚的通用复制模板。

## 6. 外接 PWM 执行器（例如舵机）

用户需求中的“检测后转动舵机”“根据云端命令控制电机”等，应将感知/决策和执行器视为不同节点：本技能负责板端 GPIO/PWM 输出；相机、音频、云端等输入/处理节点由 `demo-design` 另行组合。此处不是 M2 已验证舵机成品驱动，也不意味着任意舵机可直接接板。

接入前必须核对执行器规格（控制脉宽/周期、信号电平、运动范围/限位、堵转电流）、独立电源能力、共地、电平兼容、断电/失联时的安全状态，以及选定 PWM controller/channel/pin 的实际 pinmux 与 consumer。**GPIO/PWM 信号脚不能给舵机/电机供电**；不要仅凭“PWM”关键词把负载直接接 40Pin。

PI M2 的 40Pin pin33 提供 `PWM2_CH3_M2_3V3`，可作为候选控制信号；仍须按 [40pin](../../50-hardware-facts/40pin/SKILL.md) 和当前系统发现结果确认节点、复用和占用。脉冲周期/脉宽按实际舵机数据手册协商，不把常见的 50 Hz 或某个角度脉宽写成所有产品保证。首次动作应低速/小范围、有机械限位、可快速断电/停止，并有最小和最大安全边界；板端实际移动舵机属于有副作用操作，须有用户授权。

若 PWM 节点需 DTS 或 overlay 才能使用，转 [sdk-devicetree](../../10-build-deploy/sdk-devicetree/SKILL.md) / [sdk-overlays](../../10-build-deploy/sdk-overlays/SKILL.md)；不要从 GPIO 技能直接改固件或重启。

交付需写明实际 bank/chip/base/offset、consumer、变更前后状态和恢复方式；未连接板卡时只给待验证步骤，不宣称电平已改变。
