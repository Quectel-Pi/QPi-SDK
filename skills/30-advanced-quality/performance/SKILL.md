---
name: performance
description: "Quectel PI M2 性能稳定性：CPU policy/频率、温度和风扇 notifier、内存/OOM、启动耗时、NPU/GPU、磁盘 IO、基准测试与 PREEMPT_RT；先有界只读采样再授权调优。WHEN: performance, thermal, throttle, CPU frequency, governor, OOM, benchmark, iperf, rknn_benchmark, glmark2, dd, RT kernel, 性能优化, 跑得慢, 发热, 降频, 风扇不转, 内存不够, 启动慢, 长跑挂了, 实时性. DO NOT USE FOR: 外设功能（troubleshoot）、风扇硬件（fan-thermal）、应用编译（app-build）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
---

# 性能：先定义指标，再定位瓶颈

## 1. 基线与只读采样

本仓库 [rk3576.dtsi](../../../kernel/arch/arm64/boot/dts/rockchip/rk3576.dtsi) 的 CPU compatible 是 **4×Cortex-A53 + 4×Cortex-A72**，不凭其他芯片资料擅改成 A55/A76。GPU compatible 是 arm,mali-bifrost，不仅据此猜具体商业型号或运行用户态栈。

先记录板型/系统、固件、运行内核、模型/媒体/数据集、供电/散热和指标（吞吐、P95 延迟、温度、内存、能耗）。不能写“90% 都是某原因”之类无证据结论。

```bash
uname -a
uptime
free -h
cat /proc/meminfo
df -hT
cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io 2>/dev/null
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    [[ -d "$p" ]] || continue
    printf '\n%s\n' "$p"
    cat "$p/related_cpus" "$p/scaling_governor" "$p/scaling_cur_freq"
    cat "$p/scaling_available_governors" "$p/scaling_min_freq" "$p/scaling_max_freq"
done
for z in /sys/class/thermal/thermal_zone*; do
    [[ -d "$z" ]] || continue
    printf '%s: ' "$z"; cat "$z/type" "$z/temp"
done
```

缺节点/权限时记录限制，不自动挂载 debugfs。温度通常为毫摄氏度、cpufreq 通常 kHz，按接口文档确认；不能按 zone0 或 cpu0 代表全部温区/集群。实际 governor、可用频率及默认值不能写死。

## 2. 风扇和温控：不要切“自动模式”

按 hwmon name=pwmfan 及 device 动态定位，pwm1 是 0–255 控制值，不是 RPM。pwm1_enable 是 **PWM/regulator 停用路径策略**，不是自动/手动开关；0 硬停，1/2/3 分别对应驱动的三种状态策略，不能用 echo 2“恢复自动”。

没有 `pwmfan` hwmon 时先查运行设备树和驱动绑定，不能只看 PWM 控制器是否启用。设备发现与档位含义见 [风扇分册](../../50-hardware-facts/fan-thermal/SKILL.md)。

[pwm-fan.c](../../../kernel/drivers/hwmon/pwm-fan.c) 的 SYSTEM_MONITOR_CHANGE_TEMP notifier 依据 DTS 的 temp-trips/cooling-levels 更新目标 state，可能覆盖人工 pwm1。板级 DTS 当前为 30/40/50/60℃ 档，对应 64/128/192/255，但运行镜像仍需核实。详见 [风扇分册](../../50-hardware-facts/fan-thermal/SKILL.md) 与 [GPIO](../../20-application/app-gpio/SKILL.md)。

先看实际温度/频率、散热结构和日志，再判断是否降频；不硬设 2208000、不关温控/风扇、不解绑保护驱动。调 governor/限制频率需用户请求、保存每个 policy 原值并明确恢复流程，performance 也不保证实时延迟更好。

## 3. 按瓶颈分流

| 证据 | 下一步 |
|---|---|
| CPU/队列压力 | 找热点进程/线程，分段计时，查是否软件编解码/格式转换；不先全开高频 |
| 内存持续增长/OOM | 进程 RSS、缓存、CMA/加速器内存、OOM 原文；free 低不自动等于泄漏，不自动加 swap |
| IO 延迟 | 实际挂载设备、空间、文件系统/错误日志；/tmp 可能是 tmpfs，不能代表磁盘 |
| NPU/GPU | 枚举 /sys/class/devfreq 的 name/device/cur_freq 等实际属性；不固定 fdab0000.npu/fb000000.gpu/load 路径 |
| 启动慢 | systemd 系统用 `systemd-analyze time`、`systemd-analyze critical-chain` 与启动日志；M2-Linux 按实际 init 启动时间线，不套 systemd |

禁用服务、切 Weston、增加缓存/队列可能改变功能或掩盖问题，必须先确定依赖和恢复路径。

## 4. 基准与长跑需要单独计划

- 默认只读采样，**不自动跑 24h stress-ng、全核高负载或 GB 级 dd**。
- 用户要求测试后先确认工具版本/实际 usage、数据目标、时间/负载上限、可用空间、监控和停止条件（温度/错误/响应）。一次只改一个因素，冷/热态和重复次数保持可比。
- 磁盘测试按 [app-storage](../../20-application/app-storage/SKILL.md) 的授权/系统盘防护，只能在确认的非系统介质上用不覆盖现有文件的有界工作负载；/tmp 写入不是稳定存储性能证明。
- 网络 iperf 用用户指定可信端点并限定时长；AI 基准先核实模型、tool/runtime 和帮助，见 [app-ai](../../20-application/app-ai/SKILL.md)。
- GPU 基准需确认正确显示后端及 renderer，不凭 glmark2 命令名认定已硬件加速；视频分段定位见 [app-video](../../20-application/app-video/SKILL.md)。

## 5. PREEMPT_RT

构建脚本包含 rockchip_rt.config，但运行镜像还要核对配置、uname 与 /sys/kernel/realtime（若提供）；不能只看名字含 rt 就证明实时能力。cyclictest 先核实本版本参数、调度权限、隔离/负载条件，限定时长；实时优先级会影响系统响应，用户确认后才测。报告最大值/分位和负载，不承诺硬实时或固定延迟上界。

## 交付

区分已测瓶颈与假设；输出基线、前后可比数据、改动/恢复项、异常时间线和未测范围。偶发重启同时查电源、串口、panic/pstore、过温和看门狗，不凭单次 top 下结论。相关：[排障](../troubleshoot/SKILL.md)、[风扇](../../50-hardware-facts/fan-thermal/SKILL.md)。
