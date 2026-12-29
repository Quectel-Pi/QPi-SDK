---
name: firmware-recovery
description: "Quectel PI M2 固件更新前风险评估与故障恢复：核对整包、数据覆盖、可恢复条件和厂商流程；明确当前 SDK 不提供可靠分区备份/还原，禁止猜偏移或把 update_bak/recovery 当可用备份。WHEN: 刷机前备份, 固件回滚, update.img 刷坏, recovery 救援, M2-Linux 恢复, 保留 userdata, 固件 OTA. DO NOT USE FOR: 正常整包烧录流程（sdk-flash）、eMMC/TF/NVMe 文件数据操作（app-storage）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 固件更新前检查与恢复边界

## 1. 先判断是否允许继续

本技能用于防止把“能生成 update.img”误当成“有备份、可回滚”。目前仓库的安全烧录入口只支持 Rockchip 整包 UF，明确拒绝分区写和备份；**SDK 没有经过验证的 eMMC 分区备份/回滚工具链**。如果用户要求保留板上独有数据、要求无损升级或要求先做可恢复备份，应停止烧录，先制定经验证的数据导出/厂商恢复方案。

仓库 M2-Linux 打包使用的分区文件来自 350V01 基线；每次重建会生成固件包，并不从当前板卡读取或保存现场版本。`recovery.img` 是基线包中的一个镜像，不代表 SDK 已验证其启动方式、恢复菜单或分区级回滚能力。

Debian 打包脚本在自动补齐 package-file 时将缺少的 `backup` / `ota_bak` 标记为 `RESERVED`；不要称它们为“黄金包”。具体镜像包以当前实际 package-file 与 `BUILD-INFO.txt` 为准。

## 2. 烧录前核对清单

1. 明确目标系统、板型、整包路径和来源；检查 SHA256SUMS。SFI 只解析包信息，不证明签名真实性、系统与板型匹配。
2. 记录板上当前系统/内核及设备身份；ADB 设备须按 [sdk-flash](../sdk-flash/SKILL.md) 精确核实。Loader/Maskrom 不能自动读出板型，操作者需物理确认只连接目标 M2。
3. 列出整包写入范围，明确 userdata 等板上数据会被覆盖；不要仅凭文件名推断分区内容。
4. 若数据不可丢且没有独立、已验证的副本，停止。先用系统支持的应用层方式导出用户文件并校验；这不等于固件/分区备份，也不能保障系统可恢复。
5. 只有用户明确授权目标、镜像和覆盖范围后，走安全烧录流程；不得为“备份”而先调用不受支持的 RL/WL、`--part` 或自行读取/猜测 LBA。

## 3. 当前支持的恢复路线

若板卡仍能进入 ADB 或 Loader，且目标、固件来源和数据丢失风险都已核实，可使用 [安全整包烧录](../sdk-flash/SKILL.md) 提供的 `upgrade_tool UF` 流程恢复已知匹配的完整 update.img。它会覆盖整包分区，失败可能留下部分写入状态；不得自动重试。Maskrom 必须由操作者提供并核对匹配的 Loader。

若无法识别设备、无法确认板型/分区布局、UF 失败或用户要求保留原数据：停止自动写入，保存工具输出和串口日志，按 Quectel/Rockchip 对应硬件版本的正式售后/恢复指引处理。不得编造按键组合、recovery 操作或“救砖成功”结论。

## 4. 验收和交付边界

- 烧录工具返回成功，只能报告 UF 成功；还需重新枚举、核实 compatible、系统、内核和所需功能，才能报告启动/功能验收。
- 不把主机镜像校验称为板上数据备份；不把 recovery.img、RESERVED 分区或旧 update.img 当作设备现状的副本。
- 用户需要长期可回滚产品方案时，应先做并验证独立备份存储、镜像签名/来源、分区布局绑定、恢复介质与现场恢复演练，再考虑自动化。

相关：[sdk-flash](../sdk-flash/SKILL.md)、[sdk-build](../sdk-build/SKILL.md)、[存储](../../50-hardware-facts/storage/SKILL.md)、[板端存储应用](../../20-application/app-storage/SKILL.md)。
