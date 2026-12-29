---
name: m2linux-service
description: "Quectel PI M2 M2-Linux/Buildroot 服务与开机自启：按 BusyBox init、/etc/inittab、/etc/init.d/rcS 与 S?? 脚本顺序集成服务，配合 overlay-linux 打包；区别 Debian systemd，不猜 rc.local。WHEN: M2-Linux 开机自启, Buildroot 服务, BusyBox init, rcS, inittab, S50 脚本, M2-Linux 后台进程, 服务日志. DO NOT USE FOR: Debian/systemd（app-service）、rootfs 通用文件预置（sdk-rootfs）、固件烧录（sdk-flash）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# M2-Linux（Buildroot）服务与开机启动

## 1. 事实基线与范围

适用于仓库的 M2-Linux 350V01 基线，不套用 Debian 的 systemd。已检查基线 rootfs：PID 1 配置为 BusyBox init；`/etc/inittab` 的 sysinit 项调用 `/etc/init.d/rcS`，关机项调用 `rcK`。`rcS` 按名称顺序遍历 `/etc/init.d/S??*`：可执行的普通脚本收到 `start` 参数；`.sh` 脚本在子 shell 中 source，且先执行 `set start`。

因此，新增脚本必须匹配该执行契约；存在文件不代表启动脚本可执行，更不代表服务健康。若目标镜像不是此基线，先读取板端 `/etc/os-release`、`/proc/1/comm`、`/etc/inittab` 和实际 `rcS`，不匹配就停止套用。

## 2. 从应用到服务的流程

1. 先用 [app-build](../../10-build-deploy/app-build/SKILL.md) 构建和有限运行应用；服务启动命令必须能以前台方式持续运行，失败时返回非零。确认运行账号、工作目录、配置与依赖均存在。
2. 新增服务脚本放在 `overlay/overlay-linux/etc/init.d/SNN-name`，`NN` 依赖项顺序须由实际服务关系决定；常驻守护通常使用较后的编号。设置源文件执行位，并确认 overlay 打包会保留该权限，见 [sdk-rootfs](../../10-build-deploy/sdk-rootfs/SKILL.md)。不要直接改 `prebuilds/`。
3. 普通 `SNN-name` 会以 `start` 调用。若要支持停止/重启，必须实现并验证相应参数、PID 管理、重复启动和失效 PID 行为；不要使用 `killall` 或模糊进程名。先检查目标上是否有 `start-stop-daemon`，不能假定 BusyBox 编译进了该 applet。
4. `.sh` 脚本由 `rcS` source 到隔离子 shell；不适合依赖修改父 shell 环境变量，也不要把一份仅有函数定义的 `.sh` 当服务入口。
5. 修改后先打包，再从最终 rootfs 回读脚本内容、类型和权限；烧录另走 [sdk-flash](../../10-build-deploy/sdk-flash/SKILL.md)，需要重启验证须单独取得授权。

## 3. 进程、日志和安全

- 不要在启动脚本中用 `&` 后立即退出而不管理 PID、停止路径和日志；否则可能产生无法管理的孤儿进程。优先让 init 脚本调用已验证的守护管理工具，或由应用自身以前台模式管理。
- 不假定 Buildroot 有 systemctl、journalctl、cron、包管理器或 `/var/log` 持久存储。检查 syslog/klog 配置、目标文件系统挂载和日志轮转；将持续日志写入临时目录可能占满 RAM。
- 服务默认由 BusyBox init 启动，通常拥有 root 权限。若需降权，先核实镜像有专用账号以及 `su`/`start-stop-daemon` 的确切实现；不能只在脚本里设置一个 `USER` 变量。
- 网络启动顺序不等于公网已就绪。应用应有有界指数退避和退出策略，不能让开机脚本无限等待网络。
- 脚本应幂等、可重复执行、清楚区分 start/stop/status；不要更改 `inittab`、`rcS` 或已有序号脚本，除非需求确实需要且先做源码/依赖审查。

## 4. 验收

- 主机：检查 `sh -n`、执行位、overlay 路径和脚本依赖；确认最终镜像中路径/权限/内容正确。
- 板端：先核实唯一 M2 和 PID 1，观察启动日志/进程与应用自身健康信号；停止功能必须实际验证。跨重启测试会改变板端运行状态，需用户授权。
- 报告：区分“文件已打包”“init 已调用”“应用正常运行”“重启后仍可用”，没有日志证据不合并为一个“自启通过”。

相关：[应用服务总路由](../../00-start-here/qpi-sdk-index/SKILL.md)、[Debian 服务](../app-service/SKILL.md)、[rootfs](../../10-build-deploy/sdk-rootfs/SKILL.md)、[上板验证](../../10-build-deploy/sdk-board-test/SKILL.md)。
