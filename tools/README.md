# 工具与脚本

| 类别 | 入口/目录 | 职责 |
|---|---|---|
| Debian 初始化 | setup-deps、fetch-base-image、extract-sysroot、setup-app-toolchain | 主机依赖、底包、sysroot、开发工具补齐 |
| Debian 构建 | build-kernel、build-rootfs、environment-setup、cmake | 内核/FIT/固件、rootfs 工作镜像、应用环境 |
| M2-Linux 初始化 | fetch-m2-linux-firmware-base、setup-m2-linux-sdk、m2-linux-environment-setup | 固件基线与应用 SDK 各自独立初始化 |
| M2-Linux 构建 | build-m2-linux-app、build-m2-linux-kernel、build-m2-linux-from-base | 应用、内核、最新厂商分区基线检查、rootfs 扩容和统一固件打包 |

| 宿主二进制 | pack_tools、m2-linux-host-tools、flash | 打包、兼容 e2fsprogs、受控烧录入口及跨平台厂商工具 |
| 配套启动文件 | boot | 配套 U-Boot/FIT 资源，来源见其中说明 |
| 维护 | sync-upstream、upstream、migrate-sdk-layout、diagnose-wifibt | 上游同步、规则、显式旧目录迁移、板端诊断 |

`rootfs-overlay.sh` 是两套系统共用的 ext4 overlay 实现，不直接执行。它支持文件覆盖、软链接及 `REMOVE.txt`（文件/软链接/空目录），回读核验内容、链接目标、权限和删除结果。Debian 完整固件使用 `buildall`，M2-Linux 使用 `buildm2linux` 或 `buildm2linux rootfs`；均在配套模块安装后应用用户定制，且不修改输入基线。操作示例见 [overlay 说明](../overlay/README.md)。

本目录保留工具代码和必要宿主工具，不再放完整应用 SDK 或 Debian sysroot。
生成资源放 prebuilds，输出放 build；命令由 SDK 根目录的 build.sh 统一封装。
完整路径、系统归属、Git 和清理规则见 [目录规范](../docs/directory-layout.md)。