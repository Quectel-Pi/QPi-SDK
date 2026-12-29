---
name: app-storage
description: "Quectel PI M2 TF/microSD、eMMC/UFS、NVMe 和 U 盘存储：只读发现设备/系统盘、文件系统及空间，审核挂载与 fstab，exFAT 支持和故障定位；格式化/分区须单独明确授权且拒绝系统盘。WHEN: TF card, microSD, eMMC, NVMe, mount, exFAT, fstab, USB storage, disk full, format, TF 卡不识别, SD 卡挂载, 挂载硬盘, U 盘, 存储空间, 格式化, 自动挂载, 分区. DO NOT USE FOR: 硬件 DTS（storage）、PCIe 链路（pcie）、rootfs 定制（sdk-rootfs）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 存储：默认仅只读发现

## 0. 操作边界

“卡不识别/挂载不了/磁盘满”**不授权**格式化、分区、修复或测速。不得自动运行 mkfs、交互 fdisk/parted 写分区、dd、wipefs、写模式 badblocks、fsck 修复或重新挂载为可写；不得默认删除文件腾空间。

任何不可逆操作必须另行展示并获得**单独明确授权**：设备的稳定标识与容量、操作精确范围、数据丢失风险、备份状态和预期结果。**拒绝对系统盘及其分区执行破坏操作**（包括承载 /、/boot、/usr、/var、swap、系统 RAID/LVM/加密映射底层的整条设备链）；不能只检查目标分区是否挂载。识别不清就停止。

## 1. 只读发现（先做）

```bash
findmnt -rn -o SOURCE,TARGET,FSTYPE,OPTIONS
findmnt -no SOURCE /
lsblk -o NAME,PATH,PKNAME,TYPE,SIZE,RO,FSTYPE,UUID,MOUNTPOINTS,MODEL,SERIAL
cat /proc/swaps
cat /proc/cmdline
cat /proc/filesystems
df -hT
dmesg | grep -iE 'mmc|sdhci|nvme|usb-storage|uas|exfat|I/O error'
```

BusyBox/旧版工具可能不支持某些字段，先看帮助再用支持的等价只读选项；命令失败不能忽略后继续写盘。按需用 blkid 的只读探测模式确认签名，避免把 root=UUID、device-mapper 或 overlay 根误判为没有系统盘。

将 mount source、父子盘、holders/slaves、swap 与 UUID/型号/序列号对应；RM=1 或名字为 nvme/mmc/sda **都不是“安全空盘”的证据**。无序列号时结合 sysfs 物理路径、容量和用户实物确认。

## 2. M2 的硬件事实

- [storage 分册](../../50-hardware-facts/storage/SKILL.md) 的历史实测是 mmc0=eMMC、mmc1=TF、mmc2=SDIO Wi-Fi；实际仍需按控制器/DT 和本次枚举核实，不能写死根分区为 mmcblk0p9，也不能把任意 sda 当 U 盘。
- J0801 TF 卡座无 CD 热插拔检测（broken-cd）。先保存日志，确认是否在上电前插好；建议用户按安全关机断电流程插卡。**不臆造 /sys/class/mmc_host/mmc1/device/rescan 路径，也不自动写 rescan/unbind**。
- NVMe 走 PCIe0/J1101，与 5G HAT 二选一；不识别先转 [pcie](../../50-hardware-facts/pcie/SKILL.md) 查 link/驱动，不以格式化“修复枚举”。
- U 盘经 USB host 枚举，先看 [USB 拓扑](../../50-hardware-facts/usb/SKILL.md)；Type-C J0501 仅供电，非数据口。
- exFAT 由当前运行内核/模块决定；源码片段启用不等于已刷入板端。结合 /proc/filesystems、驱动/挂载错误核实，不断言一切失败都因缺片段。

## 3. 用户要求挂载时

1. 先完成发现，确认目标文件系统类型、健康状态、是否已由桌面自动挂载及挂载点有无重要内容。
2. 选独立空挂载点，优先使用已确认 UUID/稳定标识。需要数据取证时，普通 ro 挂载某些日志文件系统仍可能回放日志，应选该文件系统支持的禁止回放选项或转专门镜像取证，**不承诺 mount -o ro 绝对无写入**。
3. 不支持/损坏时保留完整错误，停止写入；不要自动 fsck、重新格式化或尝试任意类型。
4. 用户另行要求读写验证后，限定新建测试文件名、容量和位置，确认空间余量；不覆盖既有文件、不默认进行 GB 级测速。
5. 卸载先确认挂载点、使用进程与数据同步；不自动强制/lazy 卸载。物理移除按卡座/设备要求安全断电。

## 4. fstab、空间与健康

- 永久挂载是独立配置任务，备份原文件、按 UUID 指定正确类型和最小权限/超时策略，保留回滚。可移动介质可考虑 nofail，但它不是“不可能拖延开机”的保证。
- 先做配置语法和单个目标验证，不默认 mount -a 触发所有历史条目，也不覆盖已有厂商挂载/自愈机制。
- 空间排查先 df，再在用户指定目录有界 du；只读扫描也有 IO 成本。不删除未知缓存、日志或历史产物；发现文件系统只读先查错误，不强行 remount,rw。
- 寿命/SMART 信息通过实际设备支持的只读接口查询；不默认长时间坏块扫描或对系统盘测速。

## 交付

列设备身份、系统盘判定、已挂载状态、错误原文、已执行的只读检查与下一步授权需求。若没有硬件访问，仅给待执行流程，不声称卡已恢复。

相关：[storage](../../50-hardware-facts/storage/SKILL.md)、[pcie](../../50-hardware-facts/pcie/SKILL.md)、[rootfs](../../10-build-deploy/sdk-rootfs/SKILL.md)。引用分册里的旧分区/格式化教程时仍必须遵守本技能的授权与系统盘拒绝规则。
