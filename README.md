# Quectel PI M2 SDK

面向 Quectel PI M2 / RK3576 的内核、应用与固件开发 SDK。支持 **Debian** 和 **M2-Linux（Buildroot）** 两套系统；源码、工具链、rootfs 输入与产物严格分开。

## 命令入口

在仓库根目录加载命令：

```bash
source build.sh
```

以下仅保留正式命令名；也可通过 `bash build.sh <命令> ...` 调用。`source build.sh` 会直接显示帮助；已加载后运行 `buildhelp` 可再次显示，直接执行则用 `bash build.sh help`。不要混用 Debian 与 M2-Linux 的固件流程。

### 通用与应用

| 命令 | 说明 |
|---|---|
| `newapp <名称> [模板]` | 从 `docs/templates/` 创建应用到 `projects/`；默认模板为 `hello` |
| `buildapp <工程目录>` | 用 Debian 应用工具链构建 CMake 或 Makefile 工程 |
| `buildm2linuxapp <工程目录>` | 用独立 M2-Linux/Buildroot 应用 SDK 构建 |

### 固件构建与内核修改（常用）

日常固件操作按系统只需记住“内核配置、只编内核、全量编译”三类：

| 目的 | Debian | M2-Linux |
|---|---|---|
| 修改内核配置 | `buildmenuconfig` | `buildm2linux menuconfig` |
| 只编译内核并生成 `boot.img` | `buildkernel` | `buildm2linux kernel` |
| 全量编译并打包固件 | `buildall` | `buildm2linux` |

Debian 的 `buildkernel` 会连续完成内核/DTB与 FIT `boot.img` 生成；M2-Linux 的 `buildm2linux kernel` 也会生成内核、DTB、配套模块和 boot 镜像，但不生成完整固件包。

环境初始化和应用开发使用 `buildenv`、`newapp`、`buildapp`、`buildm2linuxapp`。M2-Linux 另保留少量专用的 rootfs 定制和基线刷新入口，见[双系统命令及验收说明](docs/m2-linux-app-sdk/commands.md)。

M2-Linux 完整构建的基线选择是自动的：

若 `prebuilds/linux/firmware-base/` 已包含所需的完整分区文件，`buildm2linux` 直接使用本地基线，不联网下载；若目录或必需文件缺失，才从厂商地址下载并准备基线。`buildm2linux fetch` 是显式手动管理基线的命令，`--refresh` 会强制下载。

完整固件输出到 `build/m2-linux/firmware/update.img`。此流程复用基线的 Buildroot 用户态、U-Boot、loader 和 recovery，不从源码全量重建 Buildroot。

## 目录速览

| 位置 | 用途 |
|---|---|
| `kernel/` | 可维护的 Linux 内核、设备树与配置源码 |
| `overlay/overlay-debian/` | Debian rootfs 文件和 Debian 专用设备树 overlay 输入 |
| `overlay/overlay-linux/` | M2-Linux rootfs 覆盖与删除清单 |
| `tools/` | 构建、下载、打包、烧录和 SDK 初始化脚本 |
| `toolchains/` | 内核工具链与 Debian 应用编译器 wrapper |
| `prebuilds/` | 本地固件基线、SDK 归档及 sysroot；不提交 Git |
| `build/` | 编译产物、日志与缓存；可按需清理，不是源码入口 |
| `projects/` | 用户应用工程 |
| `docs/` | 用户指南、命令说明、模板和参考示例 |
| `skills/` | 分类维护的 AI 工作流与硬件事实 |
| `.agents/skills/`、`.github/skills/` | 指向 `skills/` 的发现软链接，不是重复文档 |

## 按需阅读

- [双系统命令及验收说明](docs/m2-linux-app-sdk/commands.md)
- [M2-Linux 固件构建说明](docs/m2-linux-app-sdk/firmware-build.md)
- [应用 SDK 初始化说明](docs/m2-linux-app-sdk/README.md)
- [目录职责与清理边界](docs/directory-layout.md)
- [文档和示例索引](docs/README.md)
- [技能库索引](skills/README.md)
- [AI 助手仓库约定](AGENTS.md)

## 重要边界

- 不要修改 `prebuilds/`、`sources/` 中的输入基线；功能代码改在 `kernel/`、`overlay/` 或 `projects/`。
- `build/` 是生成目录。只清理确认不再需要的单个产物；不要用全量清理替代问题排查。
- `source build.sh` 是 SDK 的统一命令入口；应用工程内部的 `make` / CMake 仍由该工程自己的构建文件负责。
- 构建成功不等于已烧录或实机验证。烧录须单独按安全流程操作。
