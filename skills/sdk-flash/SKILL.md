---
name: sdk-flash
description: "Quectel PI M2 Rockchip 安全整包烧录：显式系统和镜像、只读状态、唯一设备、ADB M2 核实、确认后进入 Loader、Maskrom 显式 Loader、SFI 失败禁止写入。分区及备份暂不支持。WHEN: flash, update.img, upgrade_tool, rkdeveloptool, Loader, Maskrom, 烧录, 刷机, 救砖, 备份分区, 烧 boot, 烧 rootfs. DO NOT USE FOR: 编译固件（sdk-build），功能验证（sdk-board-test），rootfs 定制（sdk-rootfs）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "3.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# M2 安全烧录（fail-closed）

## 0. 授权边界

- **审计、修复和 mock 测试不等于授权真实设备操作。** 未取得明确硬件授权，不运行 LD、ADB 查询、DB、UF 或复位。
- 只有授权设备查询后才执行 `--status`。此模式只调用 LD 和 adb devices，不写设备、不 chmod、不隐式 sudo；adb devices 可能启动主机 ADB server。
- 危险操作前必须确认目标板卡、系统、镜像和数据覆盖范围。默认输入 FLASH 确认（60 秒超时）；`--yes` 是显式授权跳过提示，**不是干跑**。
- 不自行提权、修改 USB 权限、安装 udev 规则或自动重试失败烧录，不按其它文档旧命令绕过本规范。

## 1. 已核对的工具语义

依据随 SDK 的 tools/flash/linux/upgrade_tool -h、本地《命令行开发工具使用文档.pdf》及二进制枚举格式字符串：

| 命令 | 含义与边界 |
|---|---|
| LD | 标准输出包含 List of rockusb connected(N) 与 DevNo=... Mode=Loader/Maskrom；退出码成功不代表有设备 |
| SFI Firmware [entryNo] | ShowFirmwareInfo，解析整包信息；不是设备干跑、签名/真实性验证，也不证明 M2 板型或 Debian/M2-Linux 匹配 |
| DB Loader | 下载 Loader 到 RAM；成功后仍须重新枚举确认唯一 Loader |
| UF Firmware [-noreset] | 升级 Rockchip 固件包；默认结束复位，脚本不额外 RD |
| WL BeginSec [SizeSec] File | 裸 LBA 写入，不是解析 update 容器的整包升级 |
| RL BeginSec SectorLen [File] | 裸 LBA 读回，需要可信且与设备一致的分区布局 |

本地 PDF 为 2021 年通用手册，其旧芯片列表不能作为 RK3576 实板兼容性证明。命令形式以随 SDK 的真实 help 为准，硬件功能仍需授权后验证。

## 2. 支持范围

入口：tools/flash/qpi-flash.sh，用 bash 执行，无需修改执行权限。

| 项目 | 策略 |
|---|---|
| 整包 | 仅 upgrade_tool UF；必须显式 --system debian 或 --system m2-linux 及 --image FILE |
| 自动文件选择 | 禁止默认镜像、默认 parameter、默认 MiniLoaderAll.bin |
| 系统隔离 | 镜像和 Loader 均解析真实路径，拒绝已知 Debian/M2-Linux 输出目录交叉使用；外部未知路径需人工核实来源 |
| 多设备 | 多 rockusb、多 ADB（含 offline/unauthorized）、rockusb 与 ADB 并存均拒绝，serial 不绕过多设备拒绝 |
| ADB | 唯一可用设备，所有命令带 -s；compatible 必须精确包含 quectel,pi-m2-rk3576 才允许 reboot loader |
| --serial | 必须对应当前唯一 ADB 且仍核实板型；不是 rockusb 选择器 |
| Loader | 主流程真正调用 enter_loader；确认后才重启/下载/升级，等待和工具执行均有超时 |
| Maskrom | 必须显式 --loader FILE；DB 后复查唯一 Loader，失败不 UF |
| 校验 | 进入 Loader 前及写入前分别运行 SFI，失败立即停止 |
| 分区/备份 | 不支持 -p/--part、--parameter、--backup；访问设备前拒绝 |

**禁止以硬编码 boot/rootfs 偏移或直接 WL 绕过分区功能拒绝。** 当前没有可靠实现去核对实际设备布局、镜像系统、扇区范围与镜像长度。本地 parameter 偏移不能防错系统或越界。恢复此功能前必须补齐可信设备分区表比对、重复/未知/扩展分区处理及边界测试。

## 3. 用法（仅在取得对应授权后）

```bash
# 设备查询授权后，只读状态
bash tools/flash/qpi-flash.sh --status

# Debian 整包，交互确认
bash tools/flash/qpi-flash.sh --system debian --image build/result/update.img

# M2-Linux 整包，交互确认
bash tools/flash/qpi-flash.sh --system m2-linux --image build/m2-linux/firmware/update.img

# 唯一运行中 M2，指定 ADB serial，仍核实板型
bash tools/flash/qpi-flash.sh --system debian --image /verified/update.img --serial M2_SERIAL

# Maskrom：操作者必须确认 Loader 与本次 M2 固件配套
bash tools/flash/qpi-flash.sh --system m2-linux --image /verified/update.img --loader /verified/MiniLoaderAll.bin
```

--wait-seconds 1..120 控制转换轮询时限（默认 30 秒）；单次 LD/SFI/DB 30 秒，ADB 10 秒，UF 1800 秒，之后有强制结束宽限（ADB 2 秒，其它 5 秒）。转换总耗时可超过轮询时限一个命令时长。UF 超时/失败可能已经部分改写存储，绝不自动再次写入。

流程：CLI/文件检查 → SFI → 严格枚举 → ADB 板型核实 → 危险操作确认 → 目标复查 → enter_loader → 必要的 DB 及重枚举 → 唯一 Loader 复查 → SFI → 目标复查 → UF。

Loader/Maskrom 没有 ADB compatible 可读，不宣称自动识别其为 M2；操作者必须物理确认只连接目标 M2。检查与写入之间仍有 USB 热插拔竞态，升级期间禁止更换设备。外部文件不能靠文件名/SFI 认证系统；--system 是操作者声明，不是固件内容认证。

## 4. 禁止 rkdeveloptool 裸写 update 包

**禁止将 Rockchip update.img 用 rkdeveloptool 从 LBA 0 裸写。** update 固件包是容器，不是原始磁盘镜像。当前入口不提供 rkdeveloptool 替代链路；vendor 工具失败不能改成裸写或自行猜测分区偏移。

救砖也需确认数据线、供电、USB 数据口和板型；进入 Maskrom、下载 Loader、覆盖固件均需授权。RESET、RECOVERY、MASKROM 不可视为等价按键，具体硬件进入方法需核对板卡资料；本次审计未验证任何按键进模式流程。

## 5. 无硬件回归

```bash
bash -n tools/flash/qpi-flash.sh tests/qpi-flash-mock.sh
bash tests/qpi-flash-mock.sh
```

测试在临时 SDK 中复制待测脚本，替换固定路径 vendor 工具和 PATH 中的 ADB。只操作临时文件，不使用仓库真实 vendor 工具、不触碰设备、不 sudo、不真实重启或烧录。覆盖非法/缺值 CLI、无设备、多设备、ADB 板型/serial、ADB→Loader、SFI 失败不写入、确认取消、Maskrom DB/转换失败、有界等待、UF 错误。

仅证明模拟分支行为，不能替代硬件验证。UF 返回成功仅表示工具报告成功，**不代表板端启动、分区数据或外设已验证**。

## 6. 剩余限制

- 状态解析依赖随 SDK 的格式，未知输出、非零枚举退出码、权限错误一律停止。
- 不隐式 sudo/chmod；权限修复另行审核。macOS 需可用 GNU timeout 和 realpath，缺少则拒绝；未验证该平台。
- 不提供可靠分区备份，有保留数据需求时不要先执行整包覆盖。
- 不自动等待烧录后的 ADB、不自动运行 uname、不额外 RD，避免误连其它设备和无限等待。
- 镜像/Loader 无不可变快照保护，检查至烧录期间禁止修改或替换文件；SFI 信息不是密码学信任。
- 真实 RK3576 枚举返回值、固件 SFI 行为、DB 转换和 UF 升级仍需明确授权后实机验证。

## 相关 skill

- 编译打包：sdk-build
- 系统归属：sdk-dual-system
- 上板验证：sdk-board-test
- rootfs 定制：sdk-rootfs
