---
name: sdk-build
description: "Quectel PI M2 内核与固件构建：核实 rockchip_linux_defconfig 加 fragments、Debian menuconfig 持久化边界、FIT、overlays、AIC8800 配套模块和重新组装 rootfs；区分 M2-Linux 默认内核全链与历史 all 仅 rootfs。WHEN: kernel build, firmware build, update.img, buildkernel, buildall, buildpack, menuconfig, FIT, boot.img, fragments, 编译内核, 打包固件, 内核配置. DO NOT USE FOR: 应用编译（app-build）、文件定制（sdk-rootfs）、DTS 改法（sdk-devicetree）、烧录（sdk-flash）、系统选型（sdk-dual-system）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# SDK 构建：区分系统、配置、编译和重新组装

## 1. 系统归属与命令

在 SDK 根目录 `source build.sh` 后，选择一条系统路线。下列是后续操作入口，文档审计不执行构建、安装、烧录或重启。

| Debian 入口 | 真实行为 |
|---|---|
| `buildkernel` | 编内核 Image/DTB/resource、内建 dtbo 及 AIC8800 模块；不等同于 Debian FIT 与完整固件已完成 |
| `buildboot` | 使用当前 Image/DTB/resource 生成 kernel/boot.img（Debian FIT），不重编内核 |
| `buildoverlays` | 自有一级 overlay 源码经 dtc 编译，再复制 Makefile 已声明且已生成的 M2 dtbo 到 build/overlays |
| `buildrootfs` | 普通应用 overlay 写到 build/rootfs-overlay.img，能力受 rootfs 脚本限制 |
| `buildall` | 编内核/配套模块 → FIT → overlays → 重新组装 rootfs 与 Image 目录 → update.img |
| `buildpack` | 不编内核、不编 overlays；若有 kernel/boot.img，重编配套 AIC8800 模块并重新生成 FIT；随后重新组装 rootfs 与整包 |
| `buildmenuconfig` | 编辑并保存 kernel/.config，不自动写回配置片段 |
| `buildcheck` / `make check` | 部分环境前提检查，不是编译/内容/上板验收；有基线 package-file 生成副作用，详见环境技能 |
| `buildclean` | 删除整个 build 等构建产物，须先确认需保留内容；不在审计时运行 |

`buildpack` 若无当前 kernel/boot.img 会沿用底包 boot，不能据此声称已带入新内核；有当前 boot 时依赖匹配的内核配置和 Module.symvers，不能混用旧模块。
修改 overlay 源码后，pack 不会替你重编 dtbo，须先 `buildoverlays` 或用 `buildall`。

## 2. Debian 配置确实有 defconfig

[配置来源](../../tools/build-kernel.sh#L39)为 kernel/arch/arm64/configs/rockchip_linux_defconfig，按脚本顺序叠加：

```text
rk3576.config
cma.config
quectel-pwm-fan.config
quectel-container.config
quectel-exfat.config
quectel-joystick.config
quectel-m2-overlay.config
rockchip_rt.config
rockchip_panfrost.config
quectel-overlays.config
```

缺少必需片段会中止；不是“仓库没有 defconfig”。实际配置还受 Kconfig 依赖约束，要读最终 .config 核实。

- 已有 kernel/.config 且 `FORCE_DEFCONFIG` 为空时保留配置；仅修改片段后增量编译，不能保证新片段自动重合并。
- `buildmenuconfig` 只保存到 kernel/.config。要可复现交付，需人工审阅差异，将必要配置写回正确片段，不能说菜单自动固化。
- `buildsavedefconfig` 生成精简 defconfig，不会自动替换脚本使用的 defconfig/片段。
- **设置非空 `FORCE_DEFCONFIG`（包括字符串 0）也会触发重建**。重建会覆盖未固化的菜单定制，先备份并审阅，确认后才用 `FORCE_DEFCONFIG=1 buildkernel`。
- 不要随意追加调试片段；模块结构/符号兼容性变化需要内核与模块配套重编及上板验证。

## 3. 打包不是保留工作镜像的“最后一步”

[组装实现](../../tools/build-kernel.sh#L331)先校验所选 U-Boot 的必要兼容性，再删除 build/Image 与 build/result，从基线重新组装：

1. 选择匹配 U-Boot，使用现有 FIT（缺失才沿用基线 boot）。
2. 扫描 Debian 普通应用文件，调用 build-rootfs apply 从默认基线重新生成 rootfs 工作副本。
3. 把已生成的 dtbo、配套模块及 SDIO 固件写到 rootfs；这些专用写入先 rm 再 write 并 dump/cmp，不等同于普通应用覆盖能力。
4. afptool 加 rkImageMaker 生成 build/result/update.img。

因此 `buildpack` **不是“仅打包”**：它可能重编模块/生成 FIT，并重新组装 rootfs。
手工 `remove` / `repack`、修改 build/rootfs-overlay.img 或把自制 rootfs 复制到 build/Image 后再 pack，均没有可靠持久接入；重建会丢失这些手工修改。不要修改 prebuilds 来绕过。
普通应用 apply 只收集普通文件、未先删旧目标，覆盖可能失败且返回成功，软链被跳过；Debian 尚无完整覆盖/持久删除/软链出厂定制流水线。见 [rootfs 限制与校验](../sdk-rootfs/SKILL.md#L16)。

## 4. M2-Linux 保持独立

| 入口 | 行为 |
|---|---|
| `buildm2linux` / `buildm2linux build` / `buildm2linux kernel-all` | 调内核脚本的 all：同步本仓库源码到独立 build 镜像，编 Image/DTB/modules/FIT，并将 boot 与配套模块 overlay 送入固件打包 |
| `buildm2linux kernel` | 只走独立内核、模块和 FIT 流程，不生成新整包 |
| `buildm2linux rootfs` | 基线 boot + overlay/overlay-linux 定制 rootfs + 整包，不编内核 |
| `buildm2linux all` | **历史兼容参数，仅等价 rootfs**；与无参数默认全链不同 |
| `buildm2linux menuconfig` | 独立配置；该实现会把变更固化到 qpi_m2_linux.config，与 Debian 菜单行为不同 |
| `buildm2linux fetch / prepare / status` | 基线下载/准备/状态，不是应用 SDK 初始化；prepare 可能下载或写准备文件 |

M2-Linux 使用 rockchip_linux_defconfig 加 rk3576、cma、quectel-pwm-fan、quectel-exfat、rockchip_rt、qpi_m2_linux 片段，不混用 Debian 的 Panfrost/容器片段集合。
源码只改仓库 kernel；build/m2-linux/kernel 是同步镜像和输出，不在其中修源码。M2-Linux overlay 有独立先删后写、软链与 REMOVE.txt 实现，不能外推到 Debian。
此路线复用基线用户态软件包/U-Boot/loader/recovery，不提供完整 Buildroot 系统源码重建。应用另用 `buildm2linuxapp`，见 [应用构建](../app-build/SKILL.md#L1)。

## 5. 产物与验收

| 系统 | 核验位置 |
|---|---|
| Debian | kernel/arch/arm64/boot/Image、对应 rockchip DTB、kernel/boot.img、build/overlays、最终组装 build/Image/rootfs.img、build/result/update.img |
| M2-Linux | build/m2-linux/kernel 下 Image/DTB/boot/rootfs-overlay；build/m2-linux/firmware 下 boot/rootfs/update.img、BUILD-INFO.txt 与 SHA256SUMS |

先查配置、DTB 属性和 FIT 输入；再对最终打包输入 rootfs 的新增文件、dtbo 和模块做 dump/cmp/权限核验，不只看返回码或时间戳。
记录基线/配置/源码/产物来源，内核变动必须同时验证模块兼容性，主机通过不能写成实板通过。
安全烧录入口当前只接受整包，不支持分区和备份；不要建议默认单烧 boot，后续须按 [安全烧录](../sdk-flash/SKILL.md#L1)另行确认。

可调入口：`JOBS` 为并行数；`TOOLCHAIN_DIR` 指定内核工具链；`OVERLAY_DIR` 控制 Debian 普通应用 overlay（不改变自有 dtbo 源目录）；M2-Linux 用独立 `QPI_M2_LINUX_OVERLAY_DIR`。

相关：[环境](../sdk-env/SKILL.md#L1)、[DTS](../sdk-devicetree/SKILL.md#L1)、[overlay](../sdk-overlays/SKILL.md#L1)、[上板验证](../sdk-board-test/SKILL.md#L1)。
