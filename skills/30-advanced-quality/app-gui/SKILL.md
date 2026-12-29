---
name: app-gui
description: "Quectel PI M2 图形界面：GNOME/Weston、qpi-config switch、Wayland 会话权限、Qt 交叉编译、GPU/Panfrost、EGL/OpenGL ES、framebuffer、离屏渲染和 kiosk。WHEN: GUI, GNOME, Weston, Wayland, Qt, qmake, EGL, OpenGL ES, panfrost, GPU, framebuffer, kiosk, 桌面环境, 图形界面, 切换桌面, GPU 加速, 没有桌面. DO NOT USE FOR: 视频管线（app-video）、屏硬件适配（display）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
---

# GUI：会话、构建工具和显示后端分别确认

屏幕/媒体 demo 的 Debian connector 与当前登录会话可先按[只读设备发现](../../00-start-here/demo-design/references/debian-device-inventory.md)查询；connector 存在不等于面板已连接或 compositor 可用。

## 1. 先发现，不先切桌面

确认 Debian/M2-Linux 及实际安装的 compositor、Qt、Mesa/厂商 GPU 用户态栈；Debian 的 GNOME/systemd/包管理流程不能直接套 M2-Linux。

```bash
printf 'uid=%s runtime=%s display=%s\n' "$(id -u)" "$XDG_RUNTIME_DIR" "$WAYLAND_DISPLAY"
ls /dev/dri /sys/class/drm /sys/class/graphics 2>/dev/null
find /run/user -maxdepth 2 -type s -name 'wayland-*' 2>/dev/null
dmesg | grep -iE 'panfrost|mali|drm|gpu'
```

Wayland 应用需要可访问的 compositor socket、正确 UID/权限及 XDG_RUNTIME_DIR/WAYLAND_DISPLAY；不能固定 /run/user/1000，也不能仅导出两个变量就保证成功。SSH **可以**启动板端现有会话里的应用，只要身份/环境/权限正确；不是“必须本地终端”。不要 chmod 777 或冒用别人的 socket 绕权限。

Debian 上可用 `loginctl list-sessions` 和 `loginctl show-session <ID> -p Type -p Class -p State -p User` 区分桌面用户与登录/初始化界面。2026-12-29 的 Debian 13.7 样板实测只有活动的 GNOME Wayland greeter；存在 Wayland socket 不代表已有可供应用使用的普通用户会话。

## 2. GNOME / Weston 与 kiosk

2026-12-29 的 Debian 13.7 样板上，`qpi-config --help` 列出 `qpi-config switch <gnome|weston>`，用于选择下次启动的桌面，**需重启**；本次未执行切换。其他镜像先检查实际帮助，并确认已安装相应组件和服务。仅在用户要求后切换，先保存会话和恢复方案；不自动重启/停止桌面。

kiosk 是工程集成工作：确认显示/输入后端 → 最小全屏应用 → compositor 启动及权限 → 用户会话或系统服务 → 异常恢复。具体服务按 [app-service](../../20-application/app-service/SKILL.md)，预置按 [sdk-rootfs](../../10-build-deploy/sdk-rootfs/SKILL.md)。不承诺改一个 weston.ini 就适配所有版本。

## 3. Qt 构建：host qmake 不会自动变 cross

1. 按 [app-build](../../10-build-deploy/app-build/SKILL.md) 锁定用户工程和目标系统。
2. 核对 Qt 主版本、目标开发库/头文件、Wayland/EGL 等插件、主机 moc/uic/rcc 与目标工具链配套关系；sysroot 有运行库不代表有 Qt 开发 SDK。
3. qmake 项目先查 qmake 的位置、-query 及 mkspec/设备配置，证实输出调用的是目标编译器并使用目标 sysroot；**source build.sh 后直接运行宿主 qmake 仍可能编成 x86**。
4. CMake 项目同时核实交叉 toolchain、目标 Qt package 路径及所需的主机工具路径（Qt6 的 host tools 配置等）；不能把宿主 Qt package 当目标依赖。
5. 编译后检查 ELF 架构/加载器/库，部署到应用私有目录；确认目标实际装有所选 QPA plugin。QT_QPA_PLATFORM=wayland 只是选择已安装插件，不会安装它或启动 compositor。

板端原生编译是另一条路线：仅 Debian 可在用户同意后安装对应开发包；不把 host apt 包等同于 aarch64 开发环境。

## 4. GPU、EGL/OpenGL ES 与无桌面显示

- 源码基线 [rk3576.dtsi](../../../kernel/arch/arm64/boot/dts/rockchip/rk3576.dtsi) 的 GPU compatible 是 arm,mali-bifrost；实际加速还取决于运行内核、Mesa/厂商库及 compositor。按驱动绑定、eglinfo 的 renderer 与日志确认，不能仅凭存在 /dev/dri 就断定硬件加速。
- 同一 Debian 样板上，`eglinfo -B` 的 GBM 和 Surfaceless 后端返回 `Mali-G52 r1 MC3 (Panfrost)`；从 ADB 环境初始化 Wayland 失败。离屏 GPU 可用不等于已验证当前桌面会话或屏上渲染。
- DRM card/renderD 编号动态发现，不假设 card0，也不假设存在 gpu_busy_percent。glxinfo 是 GLX/X11 诊断，不是 Wayland/EGL 成功的充分证据。
- EGL 程序需完整实现 native display/surface、config/context、错误与销毁路径；eglGetDisplay+eglInitialize 两行不是可运行 GUI。使用所选环境的 CC/构建配置，不硬编码内核编译器。
- 无桌面可选经验证的 DRM/KMS/GBM、Qt eglfs 或离屏后端；先确认资源独占/DRM master 和驱动支持，不能与运行中的 compositor 抢卡。
- framebuffer 并非保证存在。必须查询 FBIOGET_FSCREENINFO/FBIOGET_VSCREENINFO，按 line_length、smem_len、bpp、颜色布局和偏移处理映射，检查 ioctl/mmap 并 munmap/close；不固定 xres*yres*4。显示 RAW 数据可能破坏当前画面，先获用户同意。

## 依据与结果

显示硬件链路见 [display](../../50-hardware-facts/display/SKILL.md)；视频显示见 [app-video](../../20-application/app-video/SKILL.md)。报告会话 UID/socket、Qt/工具链与 GPU renderer 的实际证据，区分“编译完成”“后端初始化完成”“屏上显示通过”；无实板不替代验收。
