---
name: app-service
description: "Quectel PI M2 Debian 服务管理：先确认系统和 PID 1 为 systemd，再部署 unit、显式 enable、检查日志；timer 必须有对应 service。说明出厂软链预置及容器/看门狗的验证边界。WHEN: systemd, service unit, autostart, journalctl, daemon, cron, systemd timer, docker, podman, watchdog, 开机自启, 后台运行, 日志, 定时任务, 容器. DO NOT USE FOR: 固件预置（sdk-rootfs）、应用实现（app-build）、未经核实的 M2-Linux init 配置。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# Debian 服务与开机自启

## 1. 必须先识别目标系统和 PID 1

以下部署说明仅适用于 **Debian 且 PID 1 确实为 systemd** 的目标板，不是宿主机命令，也不直接适用于 M2-Linux/Buildroot。
先在板端只读检查：

```bash
cat /etc/os-release
cat /proc/1/comm
readlink /proc/1/exe
test -d /run/systemd/system && echo 'systemd runtime present'
command -v systemctl
```

同时确认 Debian、PID 1 和 systemd 运行目录；仅安装了 systemctl 不足以判断。
若不符合就停止，核对目标 init 与现有启动脚本，不套用 systemd/apt，也不猜 rc.local。服务启停、enable、安装、重启均是单独操作；本次文档审计不执行。

## 2. 最小服务与运行时部署

假设目标应用已部署到 /opt/myapp/myapp，能前台运行且所需权限已确认。unit 内容示例：

```ini
[Unit]
Description=My Application

[Service]
Type=simple
ExecStart=/opt/myapp/myapp
WorkingDirectory=/opt/myapp
Restart=on-failure
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
```

未写 User 时系统级 service 默认 root；实际应用应评估最小权限并创建合适账号，不把 root 当统一要求。
应用要持续前台运行，不要在 ExecStart 后加 `&`。只有确实需要网络才同时添加 `Wants=network-online.target` 和 `After=network-online.target`，且相应 wait-online 要有效；网络 target 不保证公网或远端服务可达，应用仍需重试。

获得板端部署授权后，将 unit 保存为本地 myapp.service，再执行：

```bash
test -x /opt/myapp/myapp
sudo cp myapp.service /etc/systemd/system/myapp.service
sudo systemd-analyze verify /etc/systemd/system/myapp.service
sudo systemctl daemon-reload
sudo systemctl enable --now myapp.service
systemctl is-enabled myapp.service
systemctl is-active myapp.service
systemctl status myapp.service --no-pager
journalctl -u myapp.service -n 100 --no-pager
```

每一步失败先停止处理，不能忽略校验错误继续 enable。示例二进制和 unit 路径是操作者要准备的输入，不是仓库自带的可运行项目。
`WantedBy=` 只是 enable 时使用的安装信息，**写了它不等于已启用**。
需要撤回运行时部署时，明确获准后用 `sudo systemctl disable --now myapp.service`；不要让应用在自身启动时 enable 自己。

## 3. 出厂预置的边界

Debian overlay 支持普通文件和软链接新增/覆盖，按 [rootfs 验证流程](../../10-build-deploy/sdk-rootfs/SKILL.md)预置 unit、应用及正确的 `.wants` 软链；镜像内须回读类型和链接目标。
`WantedBy=` 不会自动生成软链。需要提供完整应用和依赖、正确的 target 入口，并在确认 Debian/systemd 的板上检查 `is-enabled`、`is-active` 和日志；镜像已含软链不等于服务运行通过。
不要制造 firstboot 死循环：一个尚未获得启动入口的 firstboot.service 不能靠自己启动再启用自身，删除自身也不能解决入口问题。
M2-Linux 即使有独立软链打包能力，也不能据此假定其 PID 1 是 systemd。

## 4. 定时任务必须包含被触发的 service

示例使用 systemd timer，不依赖额外 cron 守护进程。先准备可执行的 /opt/myapp/task.sh，并验证手动运行结果。
myapp-task.service：

```ini
[Unit]
Description=My Application Periodic Task

[Service]
Type=oneshot
ExecStart=/opt/myapp/task.sh
```

myapp-task.timer：

```ini
[Unit]
Description=Run My Application Task Periodically

[Timer]
OnBootSec=1min
OnUnitActiveSec=5min
Unit=myapp-task.service

[Install]
WantedBy=timers.target
```

将两者部署到 /etc/systemd/system 后，在获准的板上验证和启用：

```bash
sudo systemd-analyze verify /etc/systemd/system/myapp-task.service /etc/systemd/system/myapp-task.timer
sudo systemctl daemon-reload
sudo systemctl enable --now myapp-task.timer
systemctl list-timers --all --no-pager
journalctl -u myapp-task.service -n 100 --no-pager
```

检查 timer 的下一次触发、service 的退出状态与业务结果。oneshot 正常执行后通常是 inactive，不要求一直 active (running)。
如果用户明确需要 cron，先核实板端 cron 实现、守护进程和运行环境，再写任务；不要假设装了 Debian 就有运行中的 cron。

## 5. 日志、容器和看门狗

- 服务故障先看 `systemctl status` 和有界 journal，检查路径、执行权限、账号、依赖与退出码；“systemctl 卡住”不能统一靠 TimeoutStopSec 修复。
- journal 日志是否跨重启保留取决于存储配置；清理日志是破坏性动作，不能未经批准 vacuum。
- Debian 默认构建片段包含 quectel-container，但已有 .config 可能未合并；查看实际内核、cgroup、overlayfs、权限及用户命名空间支持。片段存在不等于 docker/podman 已安装或能运行。
- 容器安装和镜像拉取需单独授权，默认不运行 apt/install/pull；不把 M2-Linux 套成有 apt 的系统。
- `Restart=on-failure` 是进程退出后的重启策略，不是硬件看门狗，也不会自动发现进程卡死。WatchdogSec 需要应用配合 sd_notify；仅看到 /dev/watchdog 不可直接打开/喂狗，存在复位风险。

## 6. 验收

- [ ] 已确认 Debian 与实际 systemd PID 1，命令运行在目标板而非开发机。
- [ ] unit 校验无误，显式 enable；长期运行服务 active、oneshot 退出成功，业务结果可见。
- [ ] timer 与对应 service 均存在，已观察触发和执行结果。
- [ ] 自启验证如需重启，另取授权后执行；未重启则只报告“已启用/当前运行”，不声称跨重启验证通过。

相关：[固件定制](../../10-build-deploy/sdk-rootfs/SKILL.md#L1)、[应用构建](../../10-build-deploy/app-build/SKILL.md#L1)、[上板验证](../../10-build-deploy/sdk-board-test/SKILL.md#L1)。
