# 按系统隔离的本地资源

本目录按系统分为 **debian/** 和 **linux/**。镜像、工具链、缓存和备份均为本机资源，不提交 Git；目录说明随 SDK 交付。新编译产物放在 build/，不放这里。

## 当前资源分类

| 路径 | 专属用途 | 构建时是否需要 | 可否清理 |
|---|---|---|---|
| debian/base_image/ | Debian 固件分区基线，含 parameter、package-file、U-Boot、rootfs 等 | Debian 固件构建需要 | 不手改 |
| linux/firmware-base/ | M2-Linux 350V01 分区基线 | M2-Linux 固件构建需要 | 完整时直接复用，缺失才下载 |
| debian/sysroot/ | 从 Debian rootfs 提取的应用编译工作环境 | Debian 应用构建需要 | 重提取会丢失补装开发包 |
| linux/app-sdk/ | 已解压、重定位的 M2-Linux 应用 SDK | M2-Linux 应用构建需要 | 移动后必须 relocate |
| linux/downloads/m2_buildroot_sdk.tar.gz | 应用 SDK 下载缓存，不是固件 | 首次安装或重装需要 | SDK 已可用时可按需清理 |
| linux/downloads/firmware/ | M2-Linux 固件归档缓存 | 完整基线存在时不需要 | 可重新下载 |
| debian/downloads/base_image.zip | 本机旧 Debian 固件归档 | 当前基线完整时不需要 | 与当前基线版本不同，确认后清理 |
| debian/backups/ | 历史 sysroot 副本，不参与构建 | 不需要 | 确认不需回退后清理 |
| `.gitkeep` | Git 占位文件，确保空目录可保留 | 不参与构建 | 保留 |

debian/base_image/package-file 是 Debian 打包实际使用的清单。旧根目录重复清单已清理。详见 [Debian 资源](debian/README.md)、[Linux 资源](linux/README.md)。

## 为什么资源不止两个固件包

- 两套固件包包含多份分区镜像；debian/base_image/ 和 linux/firmware-base/ 是可复用的构建输入。
- debian/sysroot/ 包含目标头文件、库和编译器运行环境，不是单独的 GCC 压缩包。
- linux/app-sdk/ 是应用开发工具链，与固件分区包不同；只构建固件通常不需要它。
- 内核 Linaro 工具链和 Debian wrapper 已单独放在仓库 `toolchains/`；不会再向 `prebuilds/` 解压一份相同工具链。

## 清理原则

确认没有初始化/构建任务运行后，再按单项清理。优先清理可重下的归档缓存；删除解压基线或 sysroot 会导致对应系统离线构建/应用编译无法继续，直到重新获取或提取。时间戳备份和历史 ZIP 可能用于回退，未确认前保留。不要对整个目录执行 `rm -rf`。

工具可能临时创建下载锁、`.part` 文件和隐藏解压目录；仅在确认相关任务结束并核实文件不再使用后清理。旧 `tools/sysroot`、`prebuilds/sysroot` 的迁移见[统一目录规范](../docs/directory-layout.md)。

迁移后请重新加载 source build.sh；手工设置过 QPI_SYSROOT、QPI_M2_LINUX_SDK 或基线变量时须取消旧值或改为新绝对路径。外部工程的旧 CMake 缓存需重新配置。整包输出和烧录指令未变：Debian 为 build/result/update.img，M2-Linux 为 build/m2-linux/firmware/update.img。