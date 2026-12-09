---
name: sdk-build
description: "使用 Quectel M2 SDK 编译 app / kernel / 完整固件。覆盖：交叉编译 app（Makefile/CMake 工程）、编译内核（defconfig + fragments → Image → FIT boot.img）、编译设备树 overlays（.dts → .dtbo）、完整打包 update.img。当用户说「编译app」「编译内核」「编译固件」「make firmware」「build.sh」「SDK怎么编译」「交叉编译」「编译设备树overlay」「出update.img」「打固件包」时使用。WHEN: sdk build, cross compile, app build, kernel build, firmware build, update.img, build.sh, overlays, dtbo, 编译, 打包固件, 交叉编译. DO NOT USE FOR: 单个 C 工程编译不涉及本 SDK（用 app-demo-build skill），JIRA 工单修复（用 jira-fix-helper），外设参数问题（用 m2-peripherals-guide）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
---

# Quectel M2 SDK 编译助手

> 用当前一级目录 SDK 脚本完成 M2 的 app / kernel / overlays / 固件构建。

## 先区分系统（禁止混用）

- 下文原 `buildapp/buildkernel/buildall/buildmenuconfig` 和 `tools/build-kernel.sh` 均为 **Debian 既有流程**，不要为增加 Linux 支持改动 Debian 配置/模板/内核产物。
- **M2-Linux / Buildroot** 三类入口：`buildm2linuxapp <目录>`；`buildm2linux menuconfig` / `buildm2linux kernel`；`buildm2linux fetch` / `buildm2linux rootfs`。`buildm2linux` 为内核+配套模块+rootfs组合打包；旧参数 `all` 仅等价 `rootfs`。
- Linux 使用显式安装的二进制应用 SDK，不默认查找个人目录；不提供完整 Buildroot/U-Boot/loader/recovery 源码构建，不恢复已删除的 `source-*` 功能。
- Linux 同步本仓库实时内核源码到 `build/m2-linux/kernel/` 后编译，包含未提交源码修改，排除 Debian 树内产物；不要清理或移动原 kernel 配置，不要在 build 内修改源码。
- Linux 文件覆盖为 `overlay/overlay-linux/`，下载输入为 `prebuilds/m2-linux-350V01-base/`，最终应用为 `build/m2-linux/app_demo/`，固件为 `build/m2-linux/firmware/`，均与 Debian 分开。
- 修改内核后配套模块必须进入 rootfs；仅刷 boot 不能证明 Wi-Fi 等模块兼容。主机编译通过不等于上板验证通过。三类命令与验收详见 `docs/m2-linux-app-sdk/commands.md`；主机回归为 `bash tests/m2-linux-regression.sh`。

## 关键路径

```
ai_sdk/
├── kernel/                  # 内核源码
├── overlay/                 # 按系统分开的输入覆盖目录
│   ├── overlay-debian/      # Debian rootfs 文件覆盖 + 设备树 overlay 源码
│   └── overlay-linux/       # M2-Linux rootfs 文件覆盖
├── prebuilds/               # 底包和 sysroot
├── toolchains/              # aarch64 工具链
└── tools/                   # ★ 构建脚本
```

## 编译方式速查

| 需求 | 命令 |
|------|------|
| 加载 SDK/交叉编译环境 | `source build.sh` |
| 编译内核 + 内建 overlays | `./tools/build-kernel.sh kernel` |
| 生成 FIT boot.img | `./tools/build-kernel.sh boot` |
| 仅编译设备树 overlays | `./tools/build-kernel.sh overlays` |
| **完整固件** (kernel+boot+overlays+update.img) | `./tools/build-kernel.sh all` |
| 应用 rootfs overlay | `./tools/build-rootfs.sh apply` |
| 环境检查 | `make check` 或 `./tools/build-kernel.sh check` |
| 清理 | `make clean` |

## 工作流程

1. **先跑环境检查**：`make check`（确认 SDK/工具链/底包/打包工具就绪）
2. **按用户需求编译**：
   - app：`source build.sh` 后在 app 工程内 `make` 或 `cmake -DCMAKE_TOOLCHAIN_FILE=$CMAKE_TOOLCHAIN_FILE`
   - kernel：`./tools/build-kernel.sh kernel`（保留用户定制 .config；`FORCE_DEFCONFIG=1` 强制重置）
   - overlays：`./tools/build-kernel.sh overlays`（`overlay/overlay-debian/*.dts` → `.dtbo`，打包时写入 rootfs `/boot/overlays/`）
   - rootfs：`./tools/build-rootfs.sh apply`（`overlay/overlay-debian/` 文件覆盖写入工作副本）
   - firmware：`./tools/build-kernel.sh all`（完整流程，产物在 `build/result/`）
3. **产物位置**：
   - app：由 app 工程自身 Makefile/CMake 输出
   - kernel：`kernel/boot.img`
   - overlays：`build/overlays/*.dtbo`
   - rootfs overlay：`build/rootfs-overlay.img`
   - 固件：`build/result/update.img`

## 环境变量

- `JOBS=n` 并行编译数
- `FORCE_DEFCONFIG=1` 强制重新生成内核 .config
- `TOOLCHAIN_DIR=<目录>` 指定工具链目录
- `OVERLAY_DIR=<目录>` 指定 rootfs overlay 目录

## 常见坑

- **交叉编译环境**：app 工程先 `source build.sh`，CMake 工程使用 `$CMAKE_TOOLCHAIN_FILE`
- **rootfs 不污染底包**：写入始终发生在 `build/` 工作副本，`prebuilds/base_image/rootfs.img` 只作为输入
- **overlays**：内建 i2c3/i2c7/spi1/uart1 disable + can0-enable；SDK 的 pwm2-disable 从 `overlay/overlay-debian/*.dts` 编译，共 6 个。
- **模块配套**：AIC8800 唯一驱动源码位于 kernel/drivers/net/wireless/aic8800；kernel/all 及 pack 都从该内核树构建三个 .ko。external/rkwifibt 仅保留配套固件，打包时写入 rootfs 工作副本并回读校验。
- **提交范围**：`prebuilds/` 和 `demo/` 全部忽略，不暂存、不提交；提交必须另行取得确认。
