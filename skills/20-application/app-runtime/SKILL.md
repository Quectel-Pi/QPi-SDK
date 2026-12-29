---
name: app-runtime
description: "Quectel PI M2 Debian/M2-Linux 运行环境与依赖盘点：区分主机 SDK/sysroot 与板端 rootfs，检查解释器、命令、动态库、ABI、BusyBox applet 和包管理，不根据开发机存在推断目标可运行。WHEN: 板上有没有 Python/curl/gdb, 找不到命令/共享库, Buildroot 运行环境, 依赖盘点, busybox applet, 程序部署前检查. DO NOT USE FOR: 工程交叉编译流程（app-build）、网络连通性（app-net）、服务配置（app-service/m2linux-service）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 板端运行环境与依赖清单

## 1. 先分清三个环境

1. **主机工具链**：CMake、编译器、Meson 等运行在开发机上。
2. **目标 sysroot**：头文件、`.so`/`.a`、pkg-config 元数据供交叉编译链接；sysroot 中存在库不代表目标镜像已安装该库。
3. **板端 rootfs**：实际解释器、命令、动态加载器、共享库和权限；只有板端检查才能证明运行时能力。

Debian 13 和 M2-Linux(Buildroot 350V01)不是同一套 rootfs。每次部署按 [app-build](../../10-build-deploy/app-build/SKILL.md) 的目标系统选择对应依赖，不交叉拷贝另一系统的库。

## 2. 可依赖的已核实事实与边界

- M2-Linux 350V01 基线 rootfs 的 `/etc/inittab` 为 BusyBox init，使用 `/etc/init.d/rcS`；没有 systemd，也没有 apt/opkg。
- 对当前 350V01 基线镜像检查时，未发现独立 `/usr/bin/python3`、`/usr/bin/curl`、`/usr/bin/wget`、`/usr/bin/opkg`、`/usr/bin/systemctl` 常规可执行文件；检查发现 `/usr/bin/strace` 和 `gst-launch-1.0`。这只描述本次核查的基线，不保证定制镜像相同。
- Buildroot SDK 发布版在主机侧验证过 GCC 13.3、glibc 2.41、CMake/Ninja、Meson、Autotools/Libtool，以及常规 C/C++ 动态/静态链接；安装用法见 [M2-Linux 应用 SDK](../../../docs/m2-linux-app-sdk/README.md)。这不表示同名 runtime 安装在板端。
- BusyBox 可能把 applet 编入单个 `busybox` 可执行文件，即使 `/usr/bin/<命令>` 不存在也可能可以 `busybox <applet>`。先用板端 `busybox --list` 和 `busybox <applet> --help` 验证，不能把“无独立二进制”说成“功能绝对不存在”。

## 3. 部署前检查

在板端读取 `/etc/os-release`、`uname -m`、`uname -r`、`/proc/1/comm`；对每个运行时依赖检查 `command -v`、实际文件/软链目标、`--version` 或 `--help`。C/C++ 程序还需在主机检查 ELF 架构、interpreter、NEEDED、RPATH/RUNPATH 和 GLIBC/GLIBCXX 版本；在目标检查动态加载器及每个库是否存在。不要在主机用 `ldd` 解析 AArch64 二进制。

Python、Node、Java、Go runtime、curl、MQTT 客户端等按需核实。目标缺失时：

- 先决定部署到 Debian 还是 M2-Linux；目标包管理器与网络条件必须实测，不能假设 Buildroot 有 apt/opkg 或 curl/wget。
- M2-Linux 使用匹配的 SDK/sysroot 交叉构建，并核对 ABI、目标库与镜像装载路径；解释型语言还需明确解释器、标准库、扩展模块及其 ABI，不能只推送源码。
- 运行库不会自动提供开发头文件/`.pc`/CMake config；反过来 sysroot 有头文件也不会自动把库装入 rootfs。
- 不把宿主 x86 wheel、`.so`、插件或二进制复制给 AArch64 目标；不覆盖系统 glibc、GPU/NPU、媒体库。

## 4. 可维护的应用依赖清单

应用交付时附带依赖表：组件/版本、构建位置、目标 ABI、运行时路径、来源及 hash、许可证、是否需 root、缺失时行为和板端验证证据。优先复用 SDK 已验证的库；第三方依赖须先在 SDK 中确认头文件、链接库和依赖闭包，再决定应用私有部署还是固件集成。

相关：[环境准备](../../00-start-here/sdk-env/SKILL.md)、[C/C++ 构建](../../10-build-deploy/app-build/SKILL.md)、[用户态调试](../app-debug/SKILL.md)、[网络应用](../app-iot/SKILL.md)。
