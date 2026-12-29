---
name: sdk-board-test
description: "Quectel PI M2 上板验证与冒烟测试：确认唯一设备与系统，部署编译产物、运行有界测试、查询 qpi-test/qpi-config 实际帮助、检查镜像文件/服务/运行时设备树并记录证据。WHEN: 上板验证, 冒烟测试, adb部署, 运行demo, 验机, qpi-test, 固件验证, 测试报告, board test, smoke test, adb deploy. DO NOT USE FOR: 烧录（sdk-flash）、编译（sdk-build/app-build）、故障根因分析（troubleshoot）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
---

# 上板验证：识别目标 → 部署 → 有界测试 → 留证

## 1. 主机只读确认

```bash
adb devices -l
```

存在多个设备、offline/unauthorized 或无法确定目标时停止；不要把默认 adb 目标当 M2。
选定实际序列号并核实身份（以下变量需由实际枚举结果赋值）：

```bash
: "${SERIAL:?请设置已确认的ADB序列号}"
adb -s "$SERIAL" shell cat /proc/device-tree/compatible
adb -s "$SERIAL" shell uname -a
adb -s "$SERIAL" shell cat /etc/os-release
adb -s "$SERIAL" shell cat /proc/1/comm
```

compatible 应含 quectel,pi-m2-rk3576；系统版本、内核和 PID1 与目标匹配。
固件 release 文件是否存在先查再读，不把某个私有文件当所有镜像必备。
USB0 数据线接法、供电和串口参数见 [debug-fct](../../50-hardware-facts/debug-fct/SKILL.md) 与 [usb](../../50-hardware-facts/usb/SKILL.md)；
不猜宿主串口名和波特率，不因 ADB 不通就自动切模式或重启。

## 2. 系统基线

```bash
adb -s "$SERIAL" shell df -h
adb -s "$SERIAL" shell free -h
adb -s "$SERIAL" shell dmesg > board-dmesg.txt
adb -s "$SERIAL" shell qpi-config --help
adb -s "$SERIAL" shell qpi-test --help
```

工具不存在/帮助选项不同，则先检查文件、该版本用法，不编造子命令。
仅 PID1 为 systemd 时查询 systemctl --failed；M2-Linux 不套用 systemd 验收。
qpi-config dump 的子参数以实际帮助为准；频率、温度和状态按需查，不盲跑全部测试。

## 3. 外设测试按需求选择，不默认全量启动

| 对象 | 事实与执行要求 |
|---|---|
| 摄像头 | [camera](../../50-hardware-facts/camera/SKILL.md) / [usb](../../50-hardware-facts/usb/SKILL.md) → [app-media](../../20-application/app-media/SKILL.md)；先枚举，不硬编码 video 节点；拍摄和预览均有副作用 |
| 音频 | PI M2 Debian 板载 MIC/扬声器先读 [audio](../../50-hardware-facts/audio/SKILL.md) + [app-audio](../../20-application/app-audio/SKILL.md)，按实际会话属主和 source/sink 验证；枚举补 app-media。其他 profile 按实际系统/设备选择；只读发现不改 mixer，获准测试低音量、有界并恢复 |
| 显示 | [display](../../50-hardware-facts/display/SKILL.md) / [app-gui](../../30-advanced-quality/app-gui/SKILL.md)；背光测试不是单纯开关，mode 信息不是自动切模式 |
| 存储 | [storage](../../50-hardware-facts/storage/SKILL.md) / [app-storage](../../20-application/app-storage/SKILL.md)；只读确认系统盘与挂载，用户授权后仅在明确测试目录写新文件 |
| 总线 | [40pin](../../50-hardware-facts/40pin/SKILL.md) / [app-bus](../../20-application/app-bus/SKILL.md)；可列总线，不默认扫描内置 I2C 或切换占用引脚 |

qpi-test 子命令必须与目标板帮助匹配，不能凭记忆写 audio test speaker 等层级。
不是所有测试都需要 Wayland；纯状态查询、纯 ALSA 到文件与纯 V4L2 到文件不要求显示服务，
但具体工具若同时预览可能需要。不能用“qpi-test 失败”直接证明外设损坏。

## 4. 主机部署和板端运行

按 [组合 Demo 验收门槛](../../00-start-here/demo-design/SKILL.md#硬性验收完整编译--探测设备--部署自测--修复复测)，完成目标构建且有已核验、获准测试的设备时，由助手实际部署并运行自测，不只交付命令。部署前列出源文件和板端相对路径，覆盖本次产物及应用所需资源，先核实板端依赖或可随应用分发的配套库；密钥由用户通过安全配置提供。每次部署使用新的应用专属测试目录，记录测试命令与预期结果，失败时保留日志并用修正后的产物复测。

先核实架构、目标动态库、产物真实位置；不假定所有构建系统的输出目录相同。
以下示例假定产物是当前主机目录下 myapp，且目标 /tmp/myapp 尚不存在且不是链接：

```bash
adb -s "$SERIAL" shell ls -ld /tmp/myapp
# 确认不存在；存在则选另一个新路径，不覆盖不明文件。
adb -s "$SERIAL" push myapp /tmp/myapp
adb -s "$SERIAL" shell chmod 755 /tmp/myapp
```

运行会驱动硬件或写数据，先明确参数、输入输出、有限时长和停止方式；按已实现的程序帮助启动，
不能假设程序支持 --duration 或直接无限运行。目标有 timeout 时可作为第二层退出保护。
普通用户权限不足要查目录、组和设备访问，不默认 adb root 或以 root 运行全部程序。

典型正常提示应由实际程序定义和输出证明：设备打开、协商参数、数据计数、输出路径、正常退出。
对图片/视频/音频还要检查内容，不只看进程退出 0。结果用 adb -s "$SERIAL" pull 实际输出路径导出，
主机保存日志、返回码和文件清单；不得直接把账号、令牌、个人图像/录音全量打包分享。

## 5. 固件定制的验收

- 预置文件：比对路径、类型、权限、内容，与最终打包输入一致，见 [sdk-rootfs](../sdk-rootfs/SKILL.md)。
- 服务：Debian/systemd 上检查 is-enabled、status 和日志；普通 unit 文件存在不证明自启。
- DTS：核对运行时 model/compatible、实际节点属性及 probe 日志；先枚举路径，不使用占位节点当命令。
- overlay：dtbo 文件存在不代表启动时已应用，见 [sdk-overlays](../sdk-overlays/SKILL.md)。
- 内核模块：内核 release、配套模块与固件同时匹配；不能只验 boot 忽略 rootfs 模块。

仓库不随 SDK 交付 `tests/` 自动化测试资产；不要引用或运行已删除的旧回归脚本。板端验证按本技能逐项执行并留存实际证据；SDK 工具链自检仅证明其记录中列出的主机编译能力，不代表实板功能。

## 6. 报告与下一步

每项记录：固件/系统/内核/设备身份、操作命令、预期、实测日志/文件、通过/失败/未测、
可复现步骤及恢复状态。不预填整张全绿表，不承诺固定三分钟。

交付修改后的具体文件、电脑推送方法、板端启动方法、正常提示、结果导出及下一步。
主机脚本无需 adb push；板端脚本则明确推送哪个文件。未连接板卡时明确“未上板”，
后续按失败证据进入 [troubleshoot](../../30-advanced-quality/troubleshoot/SKILL.md)，不自动重刷。