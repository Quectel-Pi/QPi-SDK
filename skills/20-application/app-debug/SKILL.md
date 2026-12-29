---
name: app-debug
description: "Quectel PI M2 用户态应用调试：按 Debian/M2-Linux 检查 strace、交叉 GDB/gdbserver、core dump 与符号；分析崩溃、卡死、资源增长和系统调用，不盲目安装或改系统参数。WHEN: 程序段错误, SIGSEGV, core dump, gdbserver, strace, 程序卡死, 内存泄漏, 进程 CPU 高, 用户态调试. DO NOT USE FOR: 内核驱动 probe/内核崩溃（kernel-driver/troubleshoot）、性能基准优化（performance）、首次交叉编译（app-build）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 用户态程序调试

## 1. 先识别目标与保留符号

确认 Debian 或 M2-Linux、PID 1、架构和内核版本；读 [app-build](../../10-build-deploy/app-build/SKILL.md) 核对工具链。保留与正在运行二进制完全匹配的未剥离 ELF、build-id、源码版本和编译参数；不要用另一构建的 `.debug` 文件或仅凭文件名配符号。生产二进制可 strip，但符号副本需安全保存。

主机先用交叉 `readelf -h -l -n`、`file` 检查 ELF、interpreter、build-id 和动态依赖；异构可执行文件不要用主机 `ldd`。先复现最小输入并保存退出码、stdout/stderr、时间和版本。

## 2. 可用调试器按实际环境发现

在板端逐项检查 `command -v strace gdb gdbserver`、`busybox --list`；在 SDK 环境检查实际交叉工具名及版本。M2-Linux 350V01 基线检查到 `strace`，但不能据此推断每个自定义固件都带它；基线没有保证提供 `gdbserver` 或 core dump 收集服务。缺失时不假设有 apt/opkg，也不从公网临时下载不匹配二进制。

### 有限系统调用跟踪

仅跟踪用户授权且可识别的目标进程；优先一次复现、短时间和输出到新临时文件，检查磁盘空间/敏感参数后再运行。示例形式：

```bash
strace -f -tt -T -s 128 -o /tmp/myapp.strace /path/to/myapp --help
```

对于长期进程，用实际 PID 附加时先明确 `-p` 目标并设定结束条件；跟踪文件可能含路径、令牌、个人数据，分享前脱敏。不要用 `strace` 输出直接推断内存泄漏。

## 3. gdbserver 远程调试（只有两端都存在时）

先确认板端 `gdbserver`、主机匹配的 AArch64 GDB、应用 ELF 与共享库符号版本一致。将程序放在临时目录，用 adb `-s` 指向已确认的唯一板卡；通过 loopback 和 adb forward 建立连接，避免默认监听公网接口。运行/转发命令要按目标 adb 版本、端口占用、进程用户核实后再给出；结束后停止调试进程并移除转发。若 `gdbserver` 不存在，转用 core/日志或在开发镜像中加入匹配工具，不建议把不明二进制推到系统目录。

## 4. Core dump 与崩溃现场

core dump 默认可能被禁用、重定向到收集服务或写入不可用目录。只读检查当前 shell `ulimit -c`、`/proc/sys/kernel/core_pattern`、目标目录挂载和剩余空间。开启 core、修改全局 `core_pattern` 或向持久分区写大文件均需用户明确授权；不要用无限大小 core 填满 rootfs。发生崩溃后保留原始 core、精确 ELF/build-id、映射库和 `gdb bt full` 输出；先脱敏后分享。

## 5. 卡死、内存和 CPU 增长

- 有界观察 `/proc/<pid>/status`、`stat`、`maps`、`fd` 和进程启动时间，先确认 PID 没复用；与应用日志时间线对齐。
- 逐步收窄线程/系统调用；避免在生产板上全量 `strace -f` 长时间跟踪或导出全部环境变量。
- 内存增长要区分 RSS、PSS、映射文件、缓存和进程分配；一次采样不是泄漏证明。
- CPU 定位先用有界 `top`/`ps`；`perf`、gprof、sanitizer 等只有目标内核和工具链实际支持时再用，不承诺基线预装。

## 6. 交付格式

记录系统/内核、板卡 identity、ELF build-id、复现步骤、命令、开始/结束时间、退出码、日志路径和已清理的调试进程。若缺调试符号、权限、工具或 core 空间，明确阻塞点；不通过重启、刷机、sudo 或修改全局内核参数绕过。

相关：[应用构建](../../10-build-deploy/app-build/SKILL.md)、[运行时清单](../app-runtime/SKILL.md)、[性能](../../30-advanced-quality/performance/SKILL.md)、[上板验证](../../10-build-deploy/sdk-board-test/SKILL.md)。
