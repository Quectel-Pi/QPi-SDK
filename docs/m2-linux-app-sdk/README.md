# M2-Linux（Buildroot）应用 SDK

本目录说明如何在当前 QPi-SDK 中为 **M2-Linux / Buildroot** 编译上层 C/C++ 应用。三类入口和验收步骤集中在 [双系统命令说明](commands.md)。
它与现有 **M2-Debian** 工具链并行存在，不切换或替代 Debian 默认流程。

## 获取 Buildroot 应用 SDK

上游 M2 配置是 `device/rockchip/rk3576/quectel_pi_m2_rk3576_v0_defconfig`；应用工具链来自对应的
`buildroot/output/rockchip_rk3576_quectel_pi_m2/host/`。上游可分发包为
`aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz`（GCC 13.3，目标 sysroot 内含 Buildroot 配置的库）。

工具链从 https://developer.quectel.com/doc/files/m2_buildroot_sdk.tar.gz 下载（302,220,566 字节，约 288 MiB）。
**下载地址和固定 SHA256 配置在 [初始化脚本](../../tools/setup-m2-linux-sdk.sh) 顶部的 `DEFAULT_URL` / `DEFAULT_SHA256`。**
无参数运行时自动下载、校验、解压到本地忽略目录 `prebuilds/linux/app-sdk/`，并执行 SDK 自带的 `relocate-sdk.sh`。
下载缓存为 `prebuilds/linux/downloads/m2_buildroot_sdk.tar.gz`；临时解压目录在 `prebuilds/linux/`，不提交 Git：

```bash
# 首次自动下载、校验、解压和重定位；不需要完整 Buildroot 源码
bash tools/setup-m2-linux-sdk.sh
# 离线安装也可显式提供工具链归档
bash tools/setup-m2-linux-sdk.sh /path/to/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz
```

默认发布包 SHA256 为 `adffdddf05d02aa178da37dbf4ff93a82eb266f522a50f5cdf74933340f70d2e`，来自本次 HTTPS 下载实测，不是独立签名。
发布包更新时需要同步核实并更新摘要，不跳过校验。可用 `QPI_M2_LINUX_SDK_URL` 和
`QPI_M2_LINUX_SDK_SHA256` 同时指定镜像地址与摘要。离线包可通过参数或
`QPI_M2_LINUX_SDK_ARCHIVE` 指定，摘要为可选；显式包不存在时直接报错，不偷偷下载替代。
兼容 `prebuilds/linux/downloads/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz` 旧名称本地包；旧顶层目录中的归档需另行迁移或显式传入路径，不自动移动资源。
已有完整安装时不下载，仍执行重定位以支持仓库移动；不完整安装不会被覆盖。
初始化不会修改 Debian 工具链、Debian 底包或其他备份 SDK 目录。

如果已经单独解压并 relocate 了 Buildroot SDK，可跳过初始化，将 `QPI_M2_LINUX_SDK` 指向其根目录。
未设置该变量时只使用仓库本地 `prebuilds/linux/app-sdk/`，不会回退到开发者个人目录；外部 SDK 移动后需自行运行其 relocate 脚本。
这不涉及完整 Buildroot/U-Boot 源码构建。

## 编译应用

### 推荐：SDK 命令

```bash
source build.sh
buildm2linuxapp docs/examples/m2-linux-smoke
```

等价的独立入口：

```bash
bash tools/build-m2-linux-app.sh projects/hello_demo
```

CMake 项目的中间缓存保存在 SDK `build/m2-linux/` 下的隐藏目录；所有 M2-Linux
demo 最终产物统一平铺输出到 `build/m2-linux/app_demo/`。新增示例
`docs/examples/m2-linux-smoke/` 可用于验证 CMake 工具链；本仓库的
`projects/hello_demo/Makefile` 也通过 `buildm2linuxapp` 输出到同一目录，不会覆盖 Debian 产物。

新建的应用可继续复用 `docs/templates/` 中的通用 C/C++ 模板。Makefile 项目需提供
`OUT_DIR` 变量，并将可执行文件输出到 `$(OUT_DIR)`；默认值应保持为 `.`，这样 Debian 既有构建输出行为不变。

### 手动加载 Buildroot 环境

```bash
source tools/m2-linux-environment-setup.sh
echo "$CC"
echo "$SYSROOT"
```

之后可用 `$CC` 编译单文件应用，或用 `$CMAKE_TOOLCHAIN_FILE` 配置 CMake。该方式会在当前 shell 中加载
Buildroot 工具链；若想保留 `source build.sh` 设置的 Debian 环境，直接使用 `buildm2linuxapp`，它在独立子进程中加载 Buildroot 工具链。

## 部署到 M2-Linux 板

```bash
file build/m2-linux/app_demo/m2_linux_smoke
adb push build/m2-linux/app_demo/m2_linux_smoke /tmp/
adb shell chmod +x /tmp/m2_linux_smoke
adb shell /tmp/m2_linux_smoke
```

部署前确认板端运行的是 M2-Linux/Buildroot 镜像。应用依赖的动态库必须由该 Buildroot SDK 的 sysroot 提供，并且目标镜像中也有对应运行库。

## 与 M2-Debian 的兼容边界

| 操作 | M2-Debian（现有默认） | M2-Linux |
|---|---|---|
| 应用构建 | `buildapp <目录>` | `buildm2linuxapp <目录>` |
| 工具链 / sysroot | `prebuilds/debian/sysroot` + Debian GCC 14.2 | `prebuilds/linux/app-sdk` 独立 SDK + GCC 13.3 |
| 根文件系统 | `prebuilds/debian/base_image/` 的 Debian 镜像 | 厂商最新分区固件中的 Buildroot rootfs；由 M2-Linux 独立流程应用 overlay 并按分区表容量扩展 |
| CMake 应用缓存/产物 | `build/debian/apps/<name>-<hash>/`；摘要包含工程路径、sysroot 和显式编译器选择 | 缓存位于 `build/m2-linux/.app-build/`；最终产物平铺在 `build/m2-linux/app_demo/` |
| Makefile 应用产物 | 遵守工程 Makefile 约定，不假定支持 `OUT_DIR` | 工程须支持 `OUT_DIR`，最终产物平铺在 `build/m2-linux/app_demo/` |

两套系统的 ABI、库集合和系统集成方式不同，编译产物不可互换。Buildroot 应用 SDK 用于应用交叉编译；完整固件使用厂商当前分区包、本仓库内核/模块及 M2-Linux overlay，不从源码重建 Buildroot rootfs。固件打包由独立 M2-Linux 流程管理，不会接入或改变 Debian 的
`buildall` 流程。完整构建见 [M2-Linux 固件构建说明](firmware-build.md)。