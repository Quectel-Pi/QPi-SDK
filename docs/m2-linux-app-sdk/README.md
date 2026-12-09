# M2-Linux（Buildroot）应用 SDK

本目录说明如何在当前 QPi-SDK 中为 **M2-Linux / Buildroot** 编译上层 C/C++ 应用。三类入口和验收步骤集中在 [双系统命令说明](commands.md)。
它与现有 **M2-Debian** 工具链并行存在，不切换或替代 Debian 默认流程。

## 获取 Buildroot 应用 SDK

上游 M2 配置是 `device/rockchip/rk3576/quectel_pi_m2_rk3576_v0_defconfig`；应用工具链来自对应的
`buildroot/output/rockchip_rk3576_quectel_pi_m2/host/`。上游可分发包为
`aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz`（GCC 13.3，目标 sysroot 内含 Buildroot 配置的库）。

当前仓库不把约 364 MB 的压缩工具链提交进 Git；先取得匹配的二进制工具链包，再通过初始化脚本解包到本地忽略目录
`tools/m2-linux-sdk/`，脚本会执行 SDK 自带的 `relocate-sdk.sh`。`prebuilds/` 仅保留下载的固件包及解出的固件分区：

```bash
# 先将二进制工具链包放到 tools/ 下；不需要完整 Buildroot 源码
bash tools/setup-m2-linux-sdk.sh
bash tools/setup-m2-linux-sdk.sh /path/to/aarch64-buildroot-linux-gnu_sdk-buildroot.tar.gz
```

在其他机器上，把 SDK 包放在可访问位置并传入其路径，或设置
`QPI_M2_LINUX_SDK_ARCHIVE`。初始化不会修改 Debian 工具链或 Debian 底包。

如果已经单独解压并 relocate 了 Buildroot SDK，可跳过初始化，将 `QPI_M2_LINUX_SDK` 指向其根目录。
未设置该变量时只使用仓库本地 `tools/m2-linux-sdk/`，不会回退到开发者个人目录。仓库没有配置工具链包下载地址，需要团队另行提供该二进制包；这不涉及完整 Buildroot/U-Boot 源码构建。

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

| 操作 | M2-Debian（现有默认） | M2-Linux（新增显式入口） |
|---|---|---|
| 应用构建 | `buildapp <目录>` | `buildm2linuxapp <目录>` |
| 工具链 / sysroot | `tools/sysroot` + Debian GCC 14.2 | 独立 Buildroot SDK + GCC 13.3 |
| 根文件系统 | `prebuilds/base_image/` 的 Debian 镜像 | 上游 Buildroot 镜像；不经过当前 Debian `overlay/overlay-debian/` 打包流程 |
| 应用缓存/产物 | 项目现有输出规则 | 最终产物平铺在 `build/m2-linux/app_demo/` |

两套系统的 ABI、库集合和系统集成方式不同，编译产物不可互换。Buildroot rootfs、分区参数、
内核配置与固件打包由新增的独立 M2-Linux 固件入口管理，不会接入或改变 Debian 的
`buildall/buildpack` 流程。完整构建见 [M2-Linux 固件构建说明](firmware-build.md)。