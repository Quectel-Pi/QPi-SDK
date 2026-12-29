# Debian 与 M2-Linux：命令及验收

## 命令边界

在仓库根目录执行 `source build.sh`。现有 Debian 命令、工具链和内核配置保持不变；Linux 命令在子进程中使用自己的环境，不切换父 shell。

| 功能 | Debian（原命令） | Linux（新增命令） |
|---|---|---|
| 应用编译 | `buildapp <工程目录>` | `buildm2linuxapp <工程目录>` |
| 内核配置菜单 | `buildmenuconfig` | `buildm2linux menuconfig` |
| 内核/设备树/配套模块 | `buildkernel` | `buildm2linux kernel` |
| 内核及固件打包 | `buildall` | `buildm2linux` |
| 仅文件定制并打包基线 | 原 `buildrootfs`、`buildpack` 流程 | `buildm2linux rootfs` |

Linux 旧参数 `all` 等价于 `rootfs`，**不是重新编译内核**。Linux 不构建完整 Buildroot、U-Boot、loader 或 recovery。

## 第一类：Linux 应用

首次向团队取得匹配的二进制应用 SDK 包，然后显式安装（不是完整系统源码）：

```bash
bash tools/setup-m2-linux-sdk.sh /实际位置/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz
source build.sh
newapp m2_linux_smoke hello
buildm2linuxapp projects/m2_linux_smoke
file build/m2-linux/app_demo/m2_linux_smoke
```

包也可放到 tools 目录使用默认文件名后无参数初始化。默认不会查找作者个人目录。

预期可执行文件为 AArch64。连接运行 Linux/Buildroot 的板子：

```bash
adb push build/m2-linux/app_demo/m2_linux_smoke /tmp/
adb shell chmod +x /tmp/m2_linux_smoke
adb shell /tmp/m2_linux_smoke
```

预期打印生成工程时设置的问候语、`Machine : aarch64`、`Project : m2_linux_smoke` 和 `Done!`。

## 第二类：Linux 内核、设备树、menuconfig

```bash
source build.sh
buildm2linux menuconfig
# 修改后保存退出，变化写入仓库 M2-Linux 专用配置片段。
buildm2linux kernel
```

源码只编辑原 kernel 目录；配置片段是 [qpi_m2_linux.config](../../kernel/arch/arm64/configs/qpi_m2_linux.config)，主设备树是 [rk3576-quectel-pi-m2-linux.dts](../../kernel/arch/arm64/boot/dts/rockchip/rk3576-quectel-pi-m2-linux.dts)。Linux 在 build/m2-linux/kernel 生成独立副本并增量编译，不需要清理、移动 Debian 配置。

产物为该目录下的 boot.img、arch/arm64/boot/Image、DTB 和 rootfs-overlay 配套模块。要生成可交付整包：

```bash
buildm2linux
```

内核改变后请同时更新配套 rootfs，不能只刷 boot 就认定 Wi-Fi 等模块兼容。

## 第三类：基线下载、rootfs 文件定制与重新打包

```bash
source build.sh
buildm2linux fetch
buildm2linux prepare
mkdir -p overlay/overlay-linux/etc
printf 'QPi Linux test\n' > overlay/overlay-linux/etc/qpi-linux-test.txt
buildm2linux rootfs
debugfs -R 'cat /etc/qpi-linux-test.txt' build/m2-linux/firmware/rootfs.img
(cd build/m2-linux/firmware && sha256sum -c SHA256SUMS)
```

预期读出 `QPi Linux test`，校验全部通过。此命令保留基线 boot 和模块；若还要包含当前仓库内核，最后改用 `buildm2linux`。

最终交付镜像平铺在 build/m2-linux/firmware，输入保留在 prebuilds。仅在 Loader 模式并备份数据后升级整包（可能覆盖用户数据）：

```bash
tools/flash/linux/upgrade_tool LD
tools/flash/linux/upgrade_tool UF build/m2-linux/firmware/update.img
```

正常重启后用 `adb shell cat /etc/qpi-linux-test.txt` 检查落地。若用 menuconfig 开启 PSI，可用 `adb shell 'zcat /proc/config.gz | grep "^CONFIG_PSI=y"; cat /proc/pressure/memory'` 检查运行内核；空闲统计为零也正常。

## 回归及限制

```bash
bash tests/m2-linux-regression.sh
```

主机回归覆盖环境隔离、真实 ext4 覆盖/符号链接/权限/删除、merged-/usr、增量源码同步与删除，不下载固件、不刷机。输出全部 `PASS` 表示这些主机检查通过，**不等同于板端验收**。

Debian sysroot 统一为 prebuilds/debian-sysroot；tools/sysroot 与 prebuilds/sysroot 是旧路径，使用 `bash tools/migrate-sdk-layout.sh --check` 检查、`--apply` 显式迁移，冲突时停止。`buildapp` 的 CMake 缓存改放 build/debian/apps，不复用旧工程 build 缓存；Makefile 输出仍由工程决定。不要删除 Debian 的 kernel 配置，不混用两系统应用。完整目录规则见 [目录规范](../directory-layout.md)，更多边界见 [固件说明](firmware-build.md)。