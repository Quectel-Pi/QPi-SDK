---
name: troubleshoot
description: "Quectel PI M2 故障排查：不开机/黑屏/卡 logo、刷机识别失败、Wi-Fi/蓝牙/音频/摄像头/TF/USB/40Pin 异常、卡顿发热、编译或服务失败；先保存串口/dmesg/配置证据，再分流验证，不清理产物或盲目重刷。WHEN: troubleshoot, not booting, black screen, no sound, wifi not working, camera no image, flash failed, brick, hang, debug, diagnose, 不开机, 黑屏, 没声音, 连不上网, 不出图, 报错, 救砖, 怎么排查. DO NOT USE FOR: 已明确的构建任务（sdk-build/app-build）、烧录流程（sdk-flash）、硬件规格（peripherals-overview）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 排障：保存现场 → 缩小范围 → 最小变更 → 验证/恢复

## 0. 首轮只读证据

记录板型、Debian/M2-Linux、固件/内核、接线/已接设备、最后一次正常状态、复现步骤及最近改动。没有实机日志不能凭经验断言根因；先明确“已证实/待证实”。

```bash
uname -a
cat /etc/os-release
cat /etc/quectel-release 2>/dev/null
tr '\0' '\n' < /proc/device-tree/compatible
cat /proc/cmdline
dmesg
ip -brief link
ip -brief address
lsblk -f
df -hT
free -h
```

在已确认的目标板/远程会话执行；保留完整输出到新日志，再筛选时间段/关键词，不只截最后 100 行。systemd 系统另查 failed units 与相关 journal；M2-Linux 按实际 init/服务日志，不默认 systemctl。

qpi-config 当前提供 dump temperature/systemusage，先看该版本帮助；**不把裸 qpi-config dump 当所有信息都能获取**。qpi-test --help 可查能力，不能默认跑所有测试：背光/播放/采集/停止管线都有副作用，部分才需要 Wayland。

**禁止为“重试”先 make clean、mrproper、删除 build、清空日志、dmesg -c、自动重启/重刷、解绑驱动或切 GPIO 电源。** 本仓库 build 中同时有 Debian/M2-Linux 产物与历史缓存；保留失败现场。也不能为日志缺失默认启动大型构建或硬件压测。

## 1. 按现象分流

| 现象 | 先取证 | 下一步与禁止事项 |
|---|---|---|
| 不开机/卡 logo/反复重启 | 经 [DBG](../../50-hardware-facts/debug-fct/SKILL.md) 确认 J1502、实际主机串口/参数，保存完整开机日志；查电源/线缆及卡在哪一阶段 | 区分 U-Boot、kernel、rootfs、用户态；无串口输出也可能是串口配置/接线，不能直接断言板坏；不自动拉 GPIO4_A7 或重烧 |
| root device 等待/panic | 原始 panic、cmdline、DT/镜像版本、分区 UUID 对应 | 先找 root=、加载器/文件系统/存储驱动原因；不把所有问题都用整包重刷 |
| 烧录失败/识别不到设备 | 主机 USB 枚举、线缆/数据口、工具日志、固件路径与校验 | 转 [sdk-flash](../../10-build-deploy/sdk-flash/SKILL.md)；不复制未知测试点短接、DB/UF 或擦盘速记，不自行执行进入下载/烧录 |
| 黑屏/花屏 | 动态枚举 DRM card*-*/status/modes、背光属性、panel/HDMI 日志、compositor 状态 | 转 [display](../../50-hardware-facts/display/SKILL.md)；J1401 是原生 HDMI，SoC 内有 PHY，载板无独立 PHY IC；不盲改 route/停桌面 |
| 无声/录音异常 | /proc/asound/cards、aplay/arecord -l、真实 card 的 mixer/音频会话路由、codec 日志 | 转 [audio](../../50-hardware-facts/audio/SKILL.md)；不固定 card0/控件名，不直接导出 PA/codec 电源脚，用户要求测试才低音量有界播放/录音 |
| 相机无图/黑图 | V4L2/media graph、capture capabilities、sensor/CSI/ISP 日志、当前格式/占用 | 转 [app-media](../../20-application/app-media/SKILL.md)/[camera](../../50-hardware-facts/camera/SKILL.md)；MIPI/USB/IP 分开，不硬编码 video33/video51，不以候选 DT 节点存在证明 sensor 已接 |
| Wi-Fi/BT 不通 | rfkill、实际接口、SDIO/驱动日志、bt-tty、服务日志 | 转 [app-net](../../20-application/app-net/SKILL.md)/[wireless](../../50-hardware-facts/wireless/SKILL.md)；不改监管域、不自动 unblock/reload；诊断脚本在板端运行 |
| 有线/5G 不通 | carrier、地址、路由/DNS、PCIe/MHI 和网络设备绑定 | 转 [ethernet](../../50-hardware-facts/ethernet/SKILL.md)/[pcie](../../50-hardware-facts/pcie/SKILL.md)；MHI AT 不套 ttyUSB2，profile 不等于接口名 |
| TF/NVMe/U 盘不识别 | lsblk/findmnt/sysfs、存储和 USB/PCIe 日志、运行内核文件系统支持 | 转 [app-storage](../../20-application/app-storage/SKILL.md)；TF 无 CD，不臆造 rescan；不自动分区/格式化/fsck/写盘测速，拒系统盘破坏操作 |
| USB/ADB 异常 | 主机 lsusb -t、板端 UDC state/驱动、连接器/角色 | 转 [usb](../../50-hardware-facts/usb/SKILL.md)；J0501 Type-C 仅供电，USB0 在 J1602 上层；切 host 会断 ADB，不能自动改/重启 |
| 40Pin/GPIO/PWM 无输出 | gpiochip/base/consumer、pinmux、PWM device 归属、实际接线 | 转 [app-gpio](../../20-application/app-gpio/SKILL.md)/[40pin](../../50-hardware-facts/40pin/SKILL.md)；不抢电源/复位脚，LED 裸 PWM、风扇 hwmon 不混用 |
| 卡顿/发热/OOM/偶发重启 | 同时段温度/type、cpufreq policy、进程/内存压力、OOM/panic/pstore（若存在） | 转 [performance](../performance/SKILL.md)；不关温控/停风扇、不默认长跑压测；pwm1_enable 不是自动/手动切换 |

物理排查涉及断电、测量、重插排线时由用户在安全条件下操作，不从主机自动执行硬件状态变更。qpi-test 能过仅缩小到该路径，不能排除格式、负载、并发和间歇故障；多板/单板对比也只是线索，不是硬件/软件的绝对判据。

## 2. 编译失败：保留可复现现场

先保存失败命令、cwd、第一处错误、完整日志、工具链/环境、CMakeCache/.config、目标与 git diff。按 [app-build](../../10-build-deploy/app-build/SKILL.md) 或 [sdk-build](../../10-build-deploy/sdk-build/SKILL.md) 定位路径/ABI/依赖/配置；Debian kernel 树与 M2-Linux 独立构建镜像不得混用。

确需排除旧缓存时，先分析相关缓存，再对单个用户目标选择**新的独立输出目录**重现，不删除旧日志/产物，不将无关源码全加入 target，不覆盖 prebuilds/sources 输入基线。

## 3. 服务失败

先确认实际 init。systemd 可只读查目标 unit 的 status、journal、cat/show，核对 User、WorkingDirectory、ExecStart、依赖、权限及显示/音频会话；不要一失败就 restart、enable 或 chmod 放开权限。unit 校验依据本系统版本，修复后由用户要求再启动并验证，见 [app-service](../../20-application/app-service/SKILL.md)。

## 4. 每轮分析和交付格式

1. **当前定位状态**：现象、已证实事实、待证假设，各附日志/源码依据。
2. **最小下一步**：做哪一项检查，是否改变状态/产生写入、预期如何区分假设；不可逆步骤另行明确授权。
3. **如有修改**：具体文件、原因、电脑端部署路径/方式、板端启动/恢复方式、正常检查提示、结果导出方式与未验证限制，不让用户猜推哪个文件。
4. 结果分享前脱敏密码/token、SSID、IP/MAC；保护日志与历史产物。编译成功、测试路径通过和根因解决分别表述，不伪造上板结论。
