---
name: app-net
description: "Quectel PI M2 网络与远程开发：Wi-Fi nmcli/qpi-config、蓝牙 bt-tty/bluetoothctl、以太网 DHCP/静态 IP、SSH/SCP/SFTP、隔离 Python/pip 环境、diagnose-wifibt 诊断及 RM520N PCIe MHI 上网。WHEN: WiFi, wlan0, nmcli, bluetooth, ethernet, DHCP, static IP, SSH, scp, sftp, Python, pip, ping, iperf, 5G module, 连 WiFi, 连不上网, 蓝牙, 静态 IP, 远程登录, 传文件, 网速慢. DO NOT USE FOR: 网络硬件 DTS（wireless/ethernet）、TCP 应用编译（app-build）、烧录（sdk-flash）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 网络与远程开发

跨摄像头/音频/屏幕 demo 前可先按[Debian 设备发现参考](../../00-start-here/demo-design/references/debian-device-inventory.md)只读确认 wlan0、NetworkManager、蓝牙控制器和会话状态；发现步骤不扫描、不配对、不连接。

## 1. 先识别系统、接口和管理者

```bash
cat /etc/os-release
ip -brief link
ip -brief address
ip route
cat /etc/resolv.conf
rfkill list
command -v nmcli bluetoothctl bt-tty quectel-CM
```

有 NetworkManager 再查询 nmcli device status、connection show；接口名和连接 profile 名是两回事，不固定 eth0（也可能 enP*），不在 NetworkManager 管理的接口上另起 dhclient。M2-Linux 不默认具备 systemd、NM 或包管理器。

修改网络前保存当前地址/路由/profile；远程连接上修改 IP、重启网络或切 USB 角色可能自断连接，先确认控制台/回退路径，不自动执行。

## 2. Wi-Fi / 蓝牙

- 板级 Wi-Fi 是 AIC8800 SDIO，BT 是 UART4，见 [wireless](../../50-hardware-facts/wireless/SKILL.md)。先用 iw dev、rfkill、日志确认，再选择真实 Wi-Fi 接口。
- 历史 sysroot 的 qpi-config 支持 wifi scan/connect/show/remove，**没有 wifi status**；当前版本须检查 `$SYSROOT/usr/sbin/qpi-config` 或板端实际帮助，不依赖 Git 外的本地副本链接。无密码 connect 是拉起同名已保存 profile，不代表首次连接开放网络。
- 用户要求连接时可使用 nmcli 的交互凭据提示，密码让用户直接在终端输入；不把密码放聊天、日志或命令历史。开放/企业网络需按实际安全类型配置，不能以“扫描显示开放”断言无需认证。
- 扫描/配对会改变无线行为，不在只读诊断时自动发起。监管域必须按实际国家/地区和法规，禁止固定 iw reg set CN；不默认 rfkill unblock all、关省电或重载模块。
- BT 先 bt-tty、bluetoothctl list/show、rfkill，再有界配对/连接；不能占用蓝牙 tty 做串口实验。旧 hciconfig/hcitool 不保证镜像提供。

### 无线诊断脚本真正运行在板端

[diagnose-wifibt.sh](../../../tools/diagnose-wifibt.sh) 读取板端 sysfs、服务和日志，不是 PC 分析器。用户要求采集时：PC 将该脚本推送至板端已确认的临时路径 → 板端用 Bash 运行并把 stdout/stderr 保存为新日志 → PC 拉回同一日志分析。所需命令/服务不存在也应保留输出；分享前脱敏 MAC、SSID、IP。

## 3. 以太网、SSH 与传文件

M2 J0701 为 GMAC0/YT8531，见 [ethernet](../../50-hardware-facts/ethernet/SKILL.md)。先查实际接口 carrier、驱动、ethtool 信息；链路、地址/DHCP、路由、DNS、目标端口依次排查。ICMP 被过滤不能直接判无网络。

静态地址须由用户提供合法网段、地址、网关/DNS，修改实际 profile（优先用 UUID），保存原设置；不编造 192.168.1.100、不把接口名当 profile 名。

SSH 使用镜像实际账号/服务和板子 IP，首次连接核对 host key；不假定默认密码、不关主机密钥检查。用 scp/sftp 或 USB gadget 已确认时的 adb push/pull；文件先放用户目录/临时目录，不覆盖系统库和配置。密钥已有时不重新生成覆盖；私钥/密码不经模型中转。

## 4. Python / pip

- Debian 与 M2-Linux 的 Python 版本和包集分别发现，不能把 trixie 的版本硬套另一系统。
- 系统包由发行版包管理；应用依赖使用项目独立 venv，明确所选解释器后在该环境安装匹配架构/ABI 的包，锁定版本。
- **禁止裸 pip、sudo pip 或使用 break-system-packages 绕过系统保护**。缺 venv 支持先核实系统并请求安装相应包；M2-Linux 无包管理时按其 SDK 交付依赖。
- PC 的 x86 wheel 不可直接复制为 aarch64 C 扩展。优先匹配的官方 wheel；源码原生/交叉构建均可行但需相应工具链和 Python headers，不能一概声称只能板上编译。

## 5. 5G：PCIe MHI 与 USB 串口分开

M2 PCIe0 的 NVMe 和 5G HAT 二选一。只读查看 lspci -nn、dmesg 的 pcie/mhi/wwan 日志、/dev/mhi*、/sys/class/net 及驱动绑定。

- [PCIe 分册](../../50-hardware-facts/pcie/SKILL.md) 的 Quectel MHI 基线有 DUN/QMI 等 mhi 字符通道及 rmnet_mhi* 网络口；**不能套 /dev/ttyUSB2 作为 MHI AT 口**。
- USB 模式的 ttyUSB 需按 VID/PID、interface 和驱动识别真正 AT 口，也不能凭编号猜。第一次经模组 USB 配置 PCIe 模式与板端 MHI 拨号是两条不同通路。
- 确认内核实际配置、设备节点、SIM/APN、模组固件/数据模式及 quectel-CM 版本后，用户授权才拨号；有收费/路由影响应先说明。ModemManager 不一定支持当前厂商 MHI 栈，不能盲套 mmcli。

## 交付

区分已发现、已关联、已取得 IP、DNS/端口可达及应用成功；列证据和下一步。网络压测需要用户指定可信服务器和时长，不默认对公网压测。

相关：[无线](../../50-hardware-facts/wireless/SKILL.md)、[以太网](../../50-hardware-facts/ethernet/SKILL.md)、[PCIe](../../50-hardware-facts/pcie/SKILL.md)、[USB](../../50-hardware-facts/usb/SKILL.md)、[编译](../../10-build-deploy/app-build/SKILL.md)。
