---
name: sdk-env
description: "Quectel PI M2 SDK 环境准备：按 buildenv 源码解释依赖、底包、sysroot、Debian 应用工具链与各级 check 的边界；区分 M2-Linux 固件基线和应用 SDK 初始化。敏感凭据只在终端直接输入，不保证耗时或未验证的宿主版本。WHEN: setup environment, buildenv, dependencies, sysroot, toolchain, qemu binfmt, first time setup, 环境搭建, 下底包, 工具链初始化, 环境检查. DO NOT USE FOR: 固件编译（sdk-build）、烧录（sdk-flash）、系统选型（sdk-dual-system）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# SDK 环境准备：按阶段检查，不作兼容性与耗时保证

## 1. 前提与安全边界

- 依赖脚本使用 apt-get，面向 Debian/Ubuntu 类宿主；没有源码证据可保证所有 Ubuntu 版本均可用。宿主架构、glibc 与随附工具链/打包工具也须实际验证。
- 建议预留至少 60GB 空闲磁盘、8GB 内存（16GB 更宽裕），**只是规划建议，不是脚本硬阈值或成功保证**；多系统、底包备份及并行构建可能需要更多。
- 首次底包约 5GB，耗时依网络、解压和宿主性能而变，不承诺“30 分钟完成”。
- 安装、下载、提取和初始化都会改变环境。先告知影响并取得所需授权；纯文档审计不执行这些动作。
- sudo 密码、token 等只让用户在终端提示中直接输入；不要经 AI 对话、命令参数、echo 管道、历史记录或密码文件中转。
- prebuilds 与 sources 是输入基线，不能手工修改。官方 fetch 初始化工具会写入对应下载目录，这与手改基线不同；不得为排错改基线内容。

## 2. Debian 初始化入口

获准初始化后，在 SDK 根目录的交互 Bash 中：

```bash
source build.sh
buildenv
```

[buildenv 实现](../../../build.sh#L255)按四阶段执行，失败即返回，不代表此前改动会回滚：

| 阶段 | 真实行为 |
|---|---|
| 1 | 调用 setup-deps 的 install：缺依赖才 apt-get update/install；需要时在终端静默询问 sudo 密码 |
| 2 | 检查默认 base_image 的 package-file 与 rootfs.img，缺失则调用 fetch-base-image --no-sysroot，避免重复解包 |
| 3 | 选定 sysroot 内存在 dpkg/status 与 stdio.h 才跳过；缺目录时从默认 rootfs 提取；不完整目录或旧路径并存时停止，不覆盖 |
| 4 | 调用 setup-app-toolchain，再分别调用 build-kernel check、build-rootfs check；最后输出“构建环境配置完成” |

Debian sysroot 默认 prebuilds/debian/sysroot。`QPI_SYSROOT` 在 source build.sh 前设置；初始化、环境、wrapper 与 CMake 使用同一选择。旧 tools/sysroot、prebuilds/sysroot、prebuilds/debian-sysroot 使用 `bash tools/migrate-sdk-layout.sh --check` 检查，再经授权 `--apply` 移动；多副本冲突时停止，不自动合并。详见 [目录规范](../../../docs/directory-layout.md)。
工具链补齐依据 sysroot 的 dpkg 元数据解析匹配 GCC 14 和 binutils 包，校验 Debian 软件源签名/哈希，只解包进 sysroot，不在宿主安装 arm64 包、不运行目标维护脚本、不修改底包运行库 ABI。
重新提取 sysroot 后若本地补齐内容丢失，需要重新检查/补齐，不能手工拼凑 GCC 文件。

## 3. 分清各种 check

| 入口 | 检查范围 | 不证明什么 / 副作用 |
|---|---|---|
| `./tools/setup-deps.sh check` | apt-get、REQUIRED_TOOLS 中命令、OpenSSL 头文件；缺包列到 stdout 并退出 1 | 不检查包完整性或全部版本兼容性；不安装 |
| `buildenv` | 初始化流程最后调用内核与 rootfs 检查，见下两行 | 不是编译或上板验收 |
| `./tools/build-kernel.sh check` | 源码/底包目录、package-file、打包工具、FIT 工具、AIC8800 源码和固件目录、内核工具链入口、配套 U-Boot 必要标识/特定哈希及 DTB 绑定兼容性 | 不全面检查每个分区及 dtc/qemu；**package-file 缺失时会生成到基线目录，不是严格只读** |
| `./tools/build-rootfs.sh check` | overlay 目录必须存在；默认镜像/debugfs/sudo 缺失只警告 | “通过”不证明 ext4、文件能写入或运行依赖齐全；apply 仍必需 debugfs |
| `bash tools/setup-app-toolchain.sh --check` | 工具入口、通过 wrapper 编译链接 C/C++、产物 AArch64 架构 | 会创建临时文件；不执行目标测试程序，不证明所有库与板端兼容 |
| `bash tools/setup-app-toolchain.sh --plan` | 解析版本与依赖，下载并检查包，但不解包修改 sysroot | **会联网并下载到临时目录**，不是纯离线预览；需要 QEMU/binfmt 和 keyring 等前提 |

QEMU 包的命令存在不等于 binfmt 已注册启用。补齐脚本在需要下载的路径会检查 `/proc/sys/fs/binfmt_misc/qemu-aarch64`；`--check` 则通过实际 compiler wrapper 验证可用性。
不要保证重跑 buildenv 就能自动修复 binfmt；失败时先看实际注册状态和错误，配置动作须单独授权。

## 4. 按需操作，不盲目重置

以下只作入口说明，先确认网络/写入授权：

| 需求 | 真实入口 |
|---|---|
| 只下载并解压 Debian 底包，不提 sysroot | `./tools/fetch-base-image.sh --no-sysroot` |
| 更换底包下载地址 / 保留归档 | fetch 支持 `-u URL` / `--keep-zip`；URL 以实际可信来源为准 |
| 补齐已有 sysroot 的 Debian 应用工具链 | `bash tools/setup-app-toolchain.sh` |
| 更换 Debian HTTPS 镜像 | `QPI_DEBIAN_MIRROR`，仍须提供与 sysroot 已装包匹配的版本 |
| Debian 流程选择其他 sysroot | `QPI_SYSROOT`；显式提取器第二参数优先，仅作用于本次提取 |

fetch 支持续传；强制操作 `FORCE=1` 涉及已有目录备份/重新提取，不能当无损重试。先确认空间与本地定制内容。
应用环境中的 `TOOLCHAIN` 是所选应用编译器目录；**内核脚本的覆盖变量是 `TOOLCHAIN_DIR`**，二者不可混淆。
`JOBS` 控制并行；`FORCE_DEFCONFIG` 会重建 Debian 内核配置、丢弃未固化菜单改动，详见 [构建技能](../../10-build-deploy/sdk-build/SKILL.md#L1)。

## 5. M2-Linux：基线与应用 SDK 是两件事

- `buildm2linux fetch [--refresh]` 手动获取或强制刷新 350V01 基线；完整构建在本地必需输入缺失时会自动下载。
- 应用 SDK 用 `bash tools/setup-m2-linux-sdk.sh` 自动下载、SHA256 校验、解压到 prebuilds/linux/app-sdk 并 relocate；压缩包放 prebuilds/linux/downloads/，临时解压目录放 prebuilds/linux/，也可传本地归档路径。地址/摘要在初始化脚本顶部，镜像覆盖用 QPI_M2_LINUX_SDK_URL 和 QPI_M2_LINUX_SDK_SHA256。不是 fetch 固件就自动得到应用 SDK。
- 已有 SDK 可用 `QPI_M2_LINUX_SDK` 显式指定；加载入口为 `source tools/m2-linux-environment-setup.sh`。建议与 Debian 用不同 Bash 会话，避免混用工具链、sysroot 和 pkg-config。
- M2-Linux 内核仍使用独立内核工具链和自己的 fragments，不使用 Debian 应用 GCC；不提供完整 Buildroot/U-Boot 源码重建能力。

## 6. 完成判定

记录宿主系统/架构、输入基线来源、各 check 的真实输出和边界；缺什么就定位哪个阶段，不把某个“通过”扩展成全 SDK 验证。
首次正式构建后另验产物内容，实板另验功能；本技能不承诺安装成功即兼容所有宿主与板端。

相关：[环境源码](../../../tools/setup-deps.sh#L25)、[工具链源码](../../../tools/setup-app-toolchain.sh#L15)、[构建](../../10-build-deploy/sdk-build/SKILL.md#L1)、[系统选型](../sdk-dual-system/SKILL.md#L1)。
