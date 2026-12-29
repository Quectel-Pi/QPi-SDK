---
name: sdk-dual-system
description: "Quectel PI M2 双系统（Debian vs M2-Linux/Buildroot）选型与差异对照：两套系统适用场景、目录/工具链/overlay/产物/命令差异、什么情况下该选哪个、两套能否共存、M2-Linux 固件基线 350V01、以及误用另一套命令的后果。当用户说「Debian 还是 Buildroot」「两套系统区别」「M2-Linux 是什么」「buildm2linux」「该选哪个系统」「系统切换」「Buildroot 和 Debian」时使用。WHEN: Debian vs Buildroot, dual system, M2-Linux, buildm2linux, which system, system choose, 双系统, 系统选型, 两套系统区别. DO NOT USE FOR: 单纯编译 Debian（用 sdk-build），单纯 M2-Linux 编译（用 sdk-build），环境准备（用 sdk-env）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.0.0"
---

# 双系统选型（Debian vs M2-Linux）

> 一个 SDK 两个系统。**先选对系统，再谈编译**，否则命令、目录、产物全错。

## 1. 一张表看懂区别

| 维度 | Debian 13 (trixie) | M2-Linux (Buildroot 350V01) |
|---|---|---|
| 定位 | 完整桌面 + 包管理 | 精简嵌入式固件 |
| 包管理 | `apt` | 无（出厂即定） |
| 体积 | 大（GB 级） | 小（百 MB） |
| 桌面 | GNOME / Weston | 通常无/极简 |
| 工具链（应用） | Debian GCC 14.2 + qemu | Buildroot aarch64 工具链 |
| 工具链（内核） | Linaro GCC 10.3 | 同 |
| rootfs 覆盖目录 | `overlay/overlay-debian/` | `overlay/overlay-linux/` |
| 删除文件 | remove 仅工作副本，不是持久流水线，见 sdk-rootfs | `REMOVE.txt` |
| 底包 | `prebuilds/debian/base_image/` | `prebuilds/linux/firmware-base/` |
| 应用构建 | `buildapp <dir>` | `buildm2linuxapp <dir>` |
| 内核/固件 | `buildkernel`（内核 + FIT）/`buildall`（整包） | `buildm2linux kernel`（内核 + FIT）/`buildm2linux`（整包） |
| 产物 | `build/result/update.img` | `build/m2-linux/firmware/update.img` |
| 自定义 overlay | `overlay/overlay-debian/` | `overlay/overlay-linux/` |
| 内核源码 | 仓库 `kernel/` | **同一份** `kernel/`（同步到 `build/m2-linux/kernel/`） |

## 2. 该选哪个

| 你的场景 | 推荐 |
|---|---|
| 学习 Linux / 跑桌面 / 装各种工具 | **Debian** |
| 竞赛 / 毕设需要快速装库（Python、OpenCV） | **Debian** |
| 产品化、要求体积小、启动快 | **M2-Linux** |
| 只需固定功能、无需 apt | **M2-Linux** |
| 需要 Qt/Python/GUI 开发 | **Debian** 更快上手 |
| 需要定制极简 rootfs | **M2-Linux** |

## 3. 两套不能混用（常见事故）

| 误操作 | 后果 |
|---|---|
| 在 Debian 用 `buildm2linux` | 产物去 `build/m2-linux/`，不是你要的 |
| 在 M2-Linux 用 `buildapp` | 工具链不符（Debian GCC vs Buildroot GCC） |
| 把文件放 `overlay/overlay-debian/` 却烧 M2-Linux | 不生效 |
| 改了 `overlay/overlay-linux/` 却打 Debian 包 | 不生效 |
| 用 Debian 的 `buildall` 打 M2-Linux | 产物错 |

## 4. 命令对照

### Debian

```bash
source build.sh
: "${PROJECT_DIR:?请设置实际工程目录}"
buildapp "$PROJECT_DIR"  # 应用
buildmenuconfig          # 修改内核配置
buildkernel              # 编内核并生成 FIT boot.img
buildall                 # 完整编译并打包 update.img
```

### M2-Linux

```bash
source build.sh
: "${PROJECT_DIR:?请设置实际工程目录}"
buildm2linuxapp "$PROJECT_DIR" # 应用（Buildroot 工具链）
buildm2linux menuconfig        # 修改内核配置
buildm2linux kernel            # 只编内核并生成 boot.img
buildm2linux                   # 完整编译并打包 update.img
buildm2linux rootfs            # 只定制 rootfs（保留基线 boot）
buildm2linux fetch [--refresh] # 手动获取/刷新厂商基线
```

## 5. 共同的 kernel/ 源码

两套系统都用仓库根 `kernel/`（Linux 6.1.118）：
- Debian 直接编译 `kernel/`
- M2-Linux 把 `kernel/` **同步**到 `build/m2-linux/kernel/` 再编译（不污染 Debian 树）

⚠️ 改内核源码改 `kernel/`，两套都会用；但**设备树 / 配置**可能各自有片段。

## 6. 相关文档

- [双系统命令及验收](../../../docs/m2-linux/commands.md)
- [M2-Linux 固件构建](../../../docs/m2-linux/firmware-build.md)
- [M2-Linux 开发指南](../../../docs/m2-linux/README.md)
- `tools/VERSION.txt`

## 相关 skill

- 编译：`sdk-build/SKILL.md`
- 环境：`sdk-env/SKILL.md`
- rootfs：`sdk-rootfs/SKILL.md`
