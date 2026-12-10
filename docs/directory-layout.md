# SDK 目录职责、命名与清理规范

## 一、先看这四层

1. **可编辑输入**：kernel、external、projects、overlay。功能改动应回到源码/配置，不改生成副本。
2. **下载与派生开发资源**：prebuilds。底包、SDK 归档、解压 SDK、Debian sysroot 不进 Git。
3. **执行工具**：tools、toolchains。前者是构建/下载/烧录脚本及受控宿主工具；后者是已有内核工具链和 Debian wrapper 入口，不在这里再解压 Buildroot SDK。
4. **生成结果**：build。缓存、日志、验证记录、固件和应用输出与输入分开。内核历史树内构建、第三方 Makefile 是明确的兼容例外，不假装已经全部改成树外构建。

Debian 与 M2-Linux 的 rootfs、sysroot、应用编译器和输出不能混用。Debian sysroot 是从底包提取并可由工具补齐开发包的**工作副本**，不是只读原始镜像。

## 二、顶层放什么

| 目录/入口 | 应放内容 | 不应放内容 | Git 与清理 |
|---|---|---|---|
| [kernel](../kernel) | 共享 Linux 源码、DTS、配置片段 | 手工修改的 build 副本 | 源码提交；Debian 的 .config/Image/模块等树内产物不作为源码提交 |
| [external](../external) | 已交付的外部驱动源码，例如 rkwifibt | SDK 压缩包、生成固件 | 源码提交；注意来源/许可证 |
| [projects](../projects) | 用户应用源码；newapp 默认创建位置 | 下载底包、参考文档缓存 | 源码按需提交，二进制和缓存不提交 |
| [overlay](../overlay/README.md) | 按板端绝对路径组织的预置文件、配置、脚本 | 主机工具链或大容量下载包 | 提交输入，不能删除当成构建清理 |
| [prebuilds](../prebuilds/README.md) | 下载归档、底包、解压 SDK、派生 sysroot | 新编译的 update.img、用户源码修改 | 除目录说明外忽略；删除后需重下/重提取，先核实本地定制 |
| sources（按需初始化，不随 Git 交付） | 工具初始化的上游参考输入/历史缓存 | 作为本仓库内核改动入口 | 本地忽略；当前 M2-Linux 内核使用仓库 kernel，不依赖这里的原厂 SDK |
| [tools](../tools/README.md) | 构建/下载/迁移脚本、CMake 配置、受控宿主二进制及许可证 | Debian sysroot、完整 Buildroot SDK | 交付脚本与必要工具，不随意删除内置工具 |
| [toolchains](../toolchains/README.md) | 内核 Linaro 10.3 和 Debian rootfs wrapper | 新下载的 M2-Linux 应用 SDK 副本 | 交付内容保留；不是 build 缓存 |
| build | 自动构建结果与日志 | 唯一一份手工维护的源码/数据 | 本地忽略；buildclean 删除整个 build 并清理内核配置，不是单项目清理 |
| [docs](README.md) | 使用文档、已整理参考实例、模板 | 临时用户项目和编译缓存 | 提交文档和示例源码，历史报告保留 |
| [skills](../skills/README.md) | AI 工作流与事实索引 | 镜像、工具链、本机生成物链接 | 提交；.agents/skills 与 .github/skills 是发现入口软链，不复制两份 |
| [tests](../tests) | 主机回归测试、隔离夹具逻辑 | 实机测试通过的无依据声明 | 提交测试代码；临时夹具运行后清理 |
| [docker_env](../docker_env) | 宿主构建环境定义和启动脚本 | 板端 rootfs 覆盖文件 | 提交；与板端容器应用不是一回事 |
| .venv / .vscode | 本机 Python 环境 / 编辑器配置 | 固件内容 | .venv 不提交；.vscode 仅共享无凭据设置 |
| [build.sh](../build.sh)、[Makefile](../Makefile) | 面向用户的统一命令入口 | 一次性本机路径 | 提交；不写个人电脑绝对路径 |

## 三、资源位置与两系统命名

以下是**默认相对路径**；不存在通常表示该阶段尚未初始化，不要求远程仓库带上这些大目录。

| 路径 | 系统/用途 | 生成入口 | 是否可手改 |
|---|---|---|---|
| prebuilds/base_image | Debian 原始分区底包；历史名称保留兼容 | fetch-base-image / buildenv | 不手改，避免污染打包输入 |
| prebuilds/debian-sysroot | Debian 应用编译工作根目录，GCC 14/binutils 与库/头文件 | extract-sysroot / buildenv；setup-app-toolchain 补齐 | 只用配套工具管理，开发包补齐不会改底包镜像 |
| prebuilds/下载名.zip | Debian 下载缓存，默认解压后删除 | fetch-base-image --keep-zip 可保留 | 不改归档内容，不改上游文件名冒充新版本 |
| prebuilds/downloads/m2-linux-350V01 | M2-Linux 原始下载归档 | buildm2linux fetch | 不手改 |
| prebuilds/m2-linux-350V01-base | M2-Linux 分区基线 | buildm2linux fetch / prepare | 不手改 |
| prebuilds/m2_buildroot_sdk.tar.gz | M2-Linux 应用 SDK 官方归档（保留上游文件名） | setup-m2-linux-sdk | 不手改；默认 SHA256 校验 |
| prebuilds/m2-linux-sdk | M2-Linux 应用 SDK 安装目录（GCC 13.3） | setup-m2-linux-sdk 解压并 relocate | 使用安装器，不手工改绝对路径 |
| toolchains/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu | 两系统内核用 Linaro 工具链；保留发行名 | 仓库交付 | 不是 Debian 应用默认编译器 |
| toolchains/m2-debian-rootfs-toolchain | Debian 编译器 wrapper，实际编译器位于 Debian sysroot | 仓库交付 | 修改 wrapper 源码要回归测试 |

规则：新建共享目录使用小写 kebab-case；系统隔离目录用 debian 或 m2-linux；版本相关基线保留发布号。官方归档名、编译器发行名和板端程序名保留上游约定，**不为表面整齐随意改名**。历史 base_image 的含义在此固定为 Debian，未来新目录不要再用无系统前缀的 base/sysroot/sdk。

`QPI_SYSROOT` 仅选择 Debian sysroot：在 source build.sh 前设置；随后初始化、环境、CMake、wrapper 使用同一路径。提取器的第二个位置参数优先，仅覆盖本次输出。M2-Linux 使用独立 `QPI_M2_LINUX_SDK`、`QPI_M2_LINUX_BASE_FIRMWARE` 等变量，不共用 Debian sysroot。

常用覆盖变量按职责区分，路径型变量建议使用绝对路径；不要在两系统间复用变量值：

| 变量 | 职责 |
|---|---|
| QPI_SYSROOT / QPI_CROSS_COMPILE | Debian 应用 sysroot / 显式应用编译器前缀 |
| QPI_DEBIAN_MIRROR | Debian 开发工具补齐的 HTTPS 软件源，不改变输出目录 |
| TOOLCHAIN_DIR / JOBS | 内核工具链目录 / 内核并行度；不是应用 TOOLCHAIN 的同义词 |
| QPI_UBOOT_IMAGE | Debian 配套 U-Boot 输入，不是新固件输出路径 |
| QPI_M2_LINUX_BASE_FIRMWARE | M2-Linux 分区基线输入，打包器要求在本仓库 prebuilds 内 |
| QPI_M2_LINUX_SDK | 已安装的 M2-Linux 应用 SDK 根目录 |
| QPI_M2_LINUX_SDK_ARCHIVE / QPI_M2_LINUX_SDK_URL / QPI_M2_LINUX_SDK_SHA256 | 安装器的离线归档 / 下载源 / 校验摘要；不改变默认安装位置 |
| QPI_M2_LINUX_APP_OUTPUT_DIR / QPI_M2_LINUX_ARTIFACT_DIR | M2-Linux 应用输出 / 最终固件输出；不指向基线输入目录 |

更多开关以各入口源码/帮助为准；这里不是所有构建参数的穷举表。

## 四、输出与输入必须分开

| 默认输出位置 | 内容/限制 |
|---|---|
| build/debian/apps/工程名-路径摘要 | buildapp 的 Debian CMake 构建树及应用产物；摘要包含工程路径、sysroot、显式编译器选择，同名工程或不同环境不混缓存 |
| 工程 Makefile 决定 | buildapp 的 Makefile 分支仍遵守用户工程约定；不能假定任意 Makefile 支持 OUT_DIR |
| build/Image、build/result | Debian 打包输入暂存、最终 update.img；历史稳定路径保留兼容 |
| build/rootfs-overlay.img、build/overlays | Debian rootfs 工作镜像与 dtbo |
| kernel/.config、kernel/defconfig、kernel/arch/... | Debian 内核历史树内配置/构建输出；savedefconfig 只导出，不自动修改板级配置片段 |
| build/m2-linux/kernel | M2-Linux 内核同步构建树，不在这里维护源码 |
| build/m2-linux/.app-build、build/m2-linux/app_demo | M2-Linux CMake 缓存、应用交付输出 |
| build/m2-linux/firmware | M2-Linux 最终固件、分区、BUILD-INFO、SHA256SUMS；成功构建会替换上一套产物 |
| build/m2-linux/logs、build/m2-linux/validation | M2-Linux 日志与主机验证记录，不等于实板通过 |
| build/debian-cache-backups、build/legacy-cache-backups | 历史本地缓存备份；保留溯源，不复用旧绝对路径 |

用户新项目放 projects；docs/examples 只放已整理的参考实例，docs/templates 是带占位符的模板输入。旧示例源码继续留原位置以保留文档链接；旧缓存可移入 build 的备份区，不删除有价值历史资料。

## 五、迁移和清理

- `bash tools/migrate-sdk-layout.sh --check` 默认只检查；`--apply` 才把唯一旧 tools/sysroot 或 prebuilds/sysroot **移动**到 prebuilds/debian-sysroot。
- 多个副本并存、目标已存在、旧路径是软链时停止，不覆盖、不合并、不创建容易掩盖问题的兼容软链。不下载也不重新解压。
- 当前没有旧 sysroot 时不创建空目录；后续 buildenv 提取。已存在但不完整的 sysroot 会停止，避免把失败解压当成成功。
- 老 CMake 缓存不做字符串替换。buildapp 使用新构建目录；外部 IDE/脚本显式保存的绝对路径需要重新配置。旧 Bash 会话请重新打开并加载环境。
- 旧 tools 下的 SDK 或个人改名备份先确认来源、比较内容；不要根据目录名猜测后删除。Buildroot SDK 移动后必须重新 relocate。
- 不自动执行 buildclean：它会删整棵 build，连测试记录/备份和另一系统产物也会受影响；内核 .config 也被清理。只需释放单个应用空间时，先确认并仅清理该工程输出。
- 镜像/SDK 不是 Git 提交内容。提交前检查差异；共享脚本、目录规则和测试应提交，大文件资源用初始化入口获得。本文不包含任何提交授权。
