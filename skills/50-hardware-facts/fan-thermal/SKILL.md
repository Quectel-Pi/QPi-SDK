---
name: fan-thermal
description: "Quectel PI M2 风扇与热管理：PWM1_CH1 → MOS Q0401 → pwm-fan（hwmon6）硬件与 DTS 结构、hwmon 读写转速/占空比、thermal trip 调温策略、风扇不转排查。当用户说「M2 风扇不转」「调风扇转速」「温控策略」「hwmon 在哪」「过温降频」时使用。WHEN: M2 fan, pwm-fan, hwmon, thermal zone, cooling device, trip point, 风扇, 转速, 热管理. DO NOT USE FOR: 板载 LED（用 led，不同 PWM 控制器），40Pin 上的 PWM2（用 40pin）。"
license: MIT
metadata:
  author: Quectel PI M2 外设 SKILL 库
  version: "1.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# M2 风扇 / 热管理 SKILL — PWM 风扇（hwmon）+ thermal 温控

适用：Quectel PI M2（`quectel,pi-m2-rk3576`）。LED 在 `led/SKILL.md`（两者是**不同的 PWM 控制器**，不共用）。

## 1. 硬件事实

| 项 | 值 |
|---|---|
| **风扇** | `PWM1_CH1_M0`（模组 **pin190** = `GPIO0_B5_d` / PWM1）→ MOS **Q0401**（PNM523T201E0，NMOS） |
| 连接器 | **J0401**（4Pin） |
| 控制器 | **`2add1000.pwm`**（npwm=1，样板当前枚举为 `pwmchip1`）；pinmux: pin 13 (gpio0-13) = `pwm1m0-ch1` |
| 驱动 | `pwm-fan`（内核），注册成 **hwmon**，`/sys/kernel/debug/pwm` 里显示 `pwm-0 (pwm-fan)` |
| 逻辑 | 低 = 风扇关；**需要配成 PWM**，联动温度/指令控制。配件参考 radxa X4 散热器 |

DTS（`rk3576-quectel-pi-m2-linux.dtsi`）：

```dts
system_fan: pwm-fan {
    compatible = "pwm-fan";
    #cooling-cells = <2>;
    pwms = <&pwm1_6ch_1 0 200000 0>;        /* period 200us (~5kHz) */
    cooling-levels = <0 64 128 192 255>;
    rockchip,temp-trips = <
        30000 1
        40000 2
        50000 3
        60000 4
    >;
};

/* rk3576-quectel-pi-common.dtsi */
&pwm1_6ch_1 { status = "okay"; pinctrl-0 = <&pwm1m0_ch1>; };   /* FAN */
```

内核片段：[quectel-pwm-fan.config](../../../kernel/arch/arm64/configs/quectel-pwm-fan.config)（`CONFIG_SENSORS_PWM_FAN=y`）。
两系统均以 [rockchip_linux_defconfig](../../../kernel/arch/arm64/configs/rockchip_linux_defconfig) 为基础：Debian 在 [构建脚本](../../../tools/build-kernel.sh) 的 `KERNEL_FRAGMENTS` 中包含该片段，完整合并清单为 `KERNEL_FRAGMENTS_ALL`；M2-Linux 在 [独立构建脚本](../../../tools/build-m2-linux-kernel.sh) 的 `FRAGMENTS` 中包含该片段。实际生效还须核对本次生成的 `.config`，不能只依据片段存在或历史板端结果。

## 2. 使用（hwmon）

```bash
# 只读确认实例；编号会漂，按 name 找，并检查 device 链接。
for h in /sys/class/hwmon/hwmon*; do
    [ "$(cat "$h/name" 2>/dev/null)" = pwmfan ] || continue
    printf '%s -> %s\n' "$h" "$(readlink -f "$h/device")"
    cat "$h/pwm1" "$h/pwm1_enable"
done
```

`pwm1_enable` 取值（驱动 `drivers/hwmon/pwm-fan.c` 的 `enum pwm_fan_enable_mode`）：

| 值 | 枚举名 | 含义 |
|---|---|---|
| 0 | `pwm_off_reg_off` | **停风扇**（关 PWM + 关供电；驱动注释 "Disable pwm-fan unconditionally"） |
| 1 | `pwm_disable_reg_enable` | 默认值；停用路径关闭 PWM、保留供电 |
| 2 | `pwm_enable_reg_enable` | 停用路径保留 PWM 和供电；不是手动模式 |
| 3 | `pwm_disable_reg_disable` | 停用路径关闭 PWM 和供电；不等于禁止再次起转 |

正常演示先只读 `pwm1` 与温度，不更改 `pwm1_enable`。若明确获准手动调速，先确认 `pwmfan` 实例和原值，再写该实例的 `pwm1`；`pwm1_enable=0` 会忽略正值写入，非 0 不必先改成 2。温控换档可能覆盖手动值。

- 运行设备树的 `/pwm-fan` 未设 `status` 时默认为可用，但应同时确认驱动已绑定且出现 `name=pwmfan` 的 hwmon。不要只根据内核版本、历史 hwmon 编号或控制器可见性判断。
- **2026-10-10 上板实测**（仅适用于当时的固件）：
  - 板上风扇 = **`hwmon6`（`name=pwmfan`）**，`pwm1_enable=1`；FCT 里硬编码的 hwmon6 与板上一致。
  - **档位 → 占空比**（`period = 200000ns`）：`duty = 档位/255 × 200000ns`
    `0→0ns(停)`｜`64→50196(25%)`｜`128→100392(50%)`｜`192→150588(75%)`｜`255→199999(100%)`
  - **写 `pwm1` 立即生效，但会被温控 notifier 按 `temp-trips` 覆盖**：写 255 → duty 199999ns，
    几秒后回到 192 / 150588ns（当时 soc 51℃ 落在 50℃ 档）。**手动调速只在温度不跨档时稳得住。**
  - **要满速不必手动**：跑热即得。8 核满载 5 秒 soc 63.7℃ / bigcore 70.2℃ → 自动 **`pwm1=255`（100%）**；
    停负载后 15 秒内回落 192。这也是验证温控档位的办法。
  - `hwmon6` 下**只有 `pwm1` / `pwm1_enable` 两个属性** —— **没有 `fan1_input`（本风扇无 TACH 线，读不到转速）、没有温度属性**。
  - **本板没有 `fan_ctrl.service`**；M2 风扇温控完全由内核 notifier 驱动。
- **温控是内核驱动 + Rockchip 私有 notifier**（不是标准 thermal cooling device ——
  `/sys/class/thermal/cooling_device*` 里只有 gpu/npu 的 devfreq，**没有 pwm-fan，故无法从 thermal 侧禁用**）：
  `pwm_fan_register_thermal_notifier` 订阅 `SYSTEM_MONITOR_CHANGE_TEMP`，目标档位发生变化时更新 `pwm1`。
  `cooling-levels` 0/64/128/192/255 对应 `rockchip,temp-trips` 的 30/40/50/60°C 四档。
  **改温度点改 DTS 里这两处，不要在应用里写死。**
- 温度查看：`qpi-config dump temperature`，或直接读 6 个 zone：
  `soc / bigcore / little-core / ddr / npu / gpu`（对应 `hwmon0..5`）。

### 产测 AT

```bash
AT+FAN          # 风扇起转（FAN:START / FAN:FAIL）
AT+FAN=1|0      # 人工判定结果（1=PASS 0=FAIL）→ 持久化
AT+FANON / AT+FANOFF   # 风扇开关
AT+FAN=?        # +FAN: (0,1)
```

## 3. 扩展场景

- **散热策略联动**：`pwm-fan` 作为 cooling device 注册 `#cooling-cells = <2>`，
  可以挂到 CPU/GPU/DMC 的 thermal zone 上（改 thermal zone 的 `cooling-maps`）。
  M2 当前只用了 `rockchip,temp-trips` 这套简易温控。
- **换风扇**：注意 **Vth 与 MOS 驱动能力**（Q0401 = PNM523T201E0，VDS=20V/1A）；
  变频会让 MOS 驱动风扇出现噪音，非必要别动 `period`。
- **40Pin 上另有 PWM**：`PWM2_CH3`（pin33，`2ade3000.pwm`；chip 号随启动变，本板实测 `pwmchip3`），
  没有开关、直接走 `/sys/class/pwm`（见 `40pin/SKILL.md`），与板载风扇无关。

## 4. 已知坑

1. **`pwm1`(风扇) 的 period 是 200000ns (5kHz)**；改频率会让 MOS 驱动风扇出现噪音，非必要别改。
2. **`temp-trips` 是毫摄氏度**（`30000` = 30°C），别写成 30。
3. **hwmon 编号会变**：按 §2 的 `name=pwmfan` 和 `device` 动态定位，不写死 `hwmon6`。没找到时检查运行设备树和绑定。
4. **风扇输出 `2add1000.pwm` 不用于普通 PWM 示例**：正常由 `pwm-fan` 占用；即使未绑定，也不要用 sysfs `export` 接管。
5. **`pwm1_enable=0` 是"停风扇"，不是"切手动"**（见 §2 表）；写 `pwm1` 后仍可能被温控档位变化覆盖。
6. **本风扇无转速反馈**（hwmon 下没有 `fan1_input`），只能靠听声音/看温度判断；
   想看 RPM 得换带 TACH 的 4 线风扇（J0401 是 4Pin，但当前配件未接 TACH）。
7. **风扇接在 J0401**（4Pin）；换风扇注意 Vth 与 MOS 驱动能力。
8. 不要用 `sed` 改 DTS。
