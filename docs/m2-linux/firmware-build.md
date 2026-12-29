# M2-Linux 完整固件构建（厂商最新基线）

唯一的完整固件流程是：优先使用本地完整的 `prebuilds/linux/firmware-base/` 分区基线；该目录或必需文件缺失时才下载厂商分区包。随后编译本仓库 `kernel/` 和配套模块，将 overlay 应用到 rootfs，按 `parameter.txt` 的 rootfs 分区容量扩展 ext4，最后重新打包。它不保留第二套 70 GiB Buildroot 全量源码构建树，也不从零编译用户态。

## 下载输入与输出目录

厂商下载地址默认为 `https://developer.quectel.com/doc/files/m2-linux-base-img.zip`，可用环境变量 `QPI_M2_LINUX_BASE_URL` 覆盖。完整构建先检查 `prebuilds/linux/firmware-base/` 是否包含全部必需分区文件：完整则直接复用本地基线且不访问网络；目录或必需文件缺失时，才下载并准备基线。`buildm2linux fetch` 是显式手动检查/获取命令，`buildm2linux fetch --refresh` 会强制重新下载。原始归档缓存在 `prebuilds/linux/downloads/firmware/`。基线包内需要有 `parameter.txt`、`MiniLoaderAll.bin`、`uboot.img`、`misc.img`、`boot.img`、`recovery.img`、`rootfs.img`、`oem.img` 和 `userdata.img`；**不要求包内有 `update.img`**。脚本根据分区表中的 rootfs 容量扩展临时 rootfs 镜像并校验 ext4；输入基线不会被修改。最后由 `afptool` 与 `rkImageMaker` 生成新的 `update.img`。压缩包支持 ZIP、TAR、TAR.GZ、TAR.XZ、TAR.BZ2 和 7z；可选设置 `QPI_M2_LINUX_BASE_SHA256` 校验归档。

所有 M2-Linux 最终固件产物平铺在 `build/m2-linux/firmware/`，包括分区镜像、`update.img`、`BUILD-INFO.txt` 和 `SHA256SUMS`。基线打包与内核编译后打包共用该目录，一次只保留最近一次构建的产物。下载包和原始基线留在 `prebuilds/`，不会与交付文件混放。

## 快速开始

在 QPi-SDK 根目录运行：

```bash
source build.sh
buildm2linux fetch       # 手动检查/获取厂商分区基线
buildm2linux fetch --refresh # 手动强制重新下载并替换基线
buildm2linux             # 仓库内核增量编译 + rootfs 定制 + 固件打包
```

完整固件平时只需要运行 `buildm2linux`。如果本地分区基线完整，该命令直接复用，不联网；仅当基线目录或必需文件缺失时才下载。内核由 Kbuild 按依赖增量构建；不根据 Git 是否有未提交修改判断。仅修改 rootfs 且明确不需要重编内核时，可使用 `buildm2linux rootfs`，但它不是完整内核构建入口。

快速模式的文件覆盖目录为 `overlay/overlay-linux/`，目录结构对应 rootfs 根目录；删除清单为 `overlay/overlay-linux/REMOVE.txt`。例如新增 `overlay/overlay-linux/etc/example.conf`，运行 `buildm2linux` 会将其放入镜像 `/etc/example.conf`。删除项需在 REMOVE.txt 中填写 rootfs 绝对路径；空行和 `#` 注释忽略，只支持删除文件或空目录，不支持递归删除。

每次构建都从当前厂商分区基线 rootfs 开始，因此移除 overlay 文件或清除删除项后，不会残留上一轮改动。rootfs 容量策略与上游 Buildroot 的固定目标 `BR2_TARGET_ROOTFS_EXT2_SIZE=1536M`、关闭自动缩容保持**结果级一致**：本流程不重新构建 Buildroot，而是在分区包上按 `parameter.txt` 扩展 ext4，并校验分区表必须仍为 1536 MiB；若厂商后续改变 rootfs 分区大小，构建会停止，要求同步审核新的目标值，避免静默偏离。注意：仓库保留的旧 Buildroot 源码快照仍采用自动大小配置，且当前完整固件流程不使用该源码快照；此处同步的是容量约束，不代表已把上游 Buildroot defconfig/post-build 修改合入 `sources/`。打包清单按本地分区表生成；若参数文件重复包含完全相同的 `CMDLINE`，只在临时打包副本去重，多条不同分区表则停止构建。扩容与参数归一化均只作用于临时副本，不修改下载归档或分区基线。

```bash
# 添加文件示例
mkdir -p overlay/overlay-linux/etc
printf 'hello\n' > overlay/overlay-linux/etc/hello.txt
buildm2linux rootfs

# 查看文件是否进入 rootfs 镜像
debugfs -R 'cat /etc/hello.txt' build/m2-linux/firmware/rootfs.img
# 校验全部固件产物
(cd build/m2-linux/firmware && sha256sum -c SHA256SUMS)
```

脚本使用 SDK 随附的兼容版 `e2fsck` / `resize2fs`。下载基线的各个分区及来源信息会复制到最终产物目录；`BUILD-INFO.txt` 记录 rootfs 实际大小、分区容量和块数，方便追溯。

## 内核/设备树增量构建

内核代码直接修改并提交本仓库 `kernel/`，无需额外源码工作树。M2-Linux 使用独立输出 `build/m2-linux/kernel/`，配置按基础 defconfig、M2 外设片段、RT、最后 M2-Linux 专用片段的顺序合并；不使用 Debian Panfrost 片段。

```bash
source build.sh
buildm2linux menuconfig
# 在图形菜单中修改，Save 后退出
buildm2linux
```

`menuconfig` 的变化会自动合并保存到本仓库 `kernel/arch/arm64/configs/qpi_m2_linux.config`，同一配置项替换旧值，不重复堆叠，应审查并随代码提交。它不会覆盖 Debian 的基础 defconfig。临时完整 `.config` 在 `build/m2-linux/kernel/`。配置片段按内容摘要检测变化，不依赖文件时间戳；反复打开菜单不会无条件重置配置。

例如：在 `General setup → CPU/Task time and stats accounting` 中开启 `Pressure stall information tracking`（`CONFIG_PSI=y`），保持 `CONFIG_PSI_DEFAULT_DISABLED` 关闭。构建后检查：

```bash
grep '^CONFIG_PSI=y' build/m2-linux/kernel/.config
bash kernel/scripts/extract-ikconfig build/m2-linux/firmware/boot.img | grep '^CONFIG_PSI=y'
```

更新内核时应使用配套固件同时更新 boot 和 rootfs 中的模块；仅更新 boot 无法保证旧模块 ABI 兼容。正常重启后在板端执行 `zcat /proc/config.gz | grep '^CONFIG_PSI=y'`，再执行 `ls /proc/pressure` 和 `cat /proc/pressure/memory`。应出现 cpu、io、memory 和统计行。空闲时统计全零也正常，不能据此判定功能失效。若启用默认关闭或启动参数含 `psi=0`，需先修正运行条件。

**双系统隔离：** Linux 将仓库 `kernel/` 的受版本管理源码及新增未忽略源码同步到 `build/m2-linux/kernel/`，包括未提交修改，并在副本内编译。按内容校验增量同步，并同步源码删除/重命名；排除 Debian 树内配置/对象文件，不使用硬链接，也不运行原目录的 `mrproper`。厂商无线驱动依赖树内相对路径，因此不再对 Debian 源码使用 `O=`。请只编辑原 `kernel/`，不要编辑 build 内的副本；需要 `git`、`rsync`、`flock` 和通常的内核编译依赖。

内核流程同时构建选中的可加载模块，安装到生成的 `build/m2-linux/kernel/rootfs-overlay/`。组合打包先加入配套模块，再应用用户 overlay 和删除清单；基线平铺加载的三个 AIC8800 模块也会替换。`buildm2linux rootfs` 则保留基线 boot 和模块。新增用户态库/驱动固件仍需提供配套文件。编译通过不等于实机验证通过。

## 功能范围

本仓库提供应用交叉编译、仓库内核/设备树编译、内核配置修改，以及基于厂商最新分区固件的文件覆盖、rootfs 扩容和重新打包。

**不从源码重建 Buildroot rootfs、U-Boot、loader 或 recovery。** 这些内容取自每次核验的厂商分区固件；当前内核和配套模块由仓库源码构建。工具链所需的 Buildroot 应用 SDK 仍由独立安装器提供，不等于保留整套系统源码。

| 操作 | 命令 |
|---|---|
| 内核增量编译并定制打包固件 | `buildm2linux` |
| 修改内核配置并保存专用片段 | `buildm2linux menuconfig` |
| 仅编译内核与 boot 镜像 | `buildm2linux kernel` |
| 仅定制 rootfs 并复用基线 boot/模块（非完整内核构建） | `buildm2linux rootfs` |
完整固件平时只需要运行 `buildm2linux`。若本地 `prebuilds/linux/firmware-base/` 已包含必需分区文件，命令会直接使用本地基线；本地基线缺失或不完整时才下载。随后按正常流程编内核、模块、boot、rootfs 并生成完整 `update.img`。

## 与 M2-Debian 的边界

M2-Linux/Buildroot 与 M2-Debian 的 sysroot、ABI、内核配置和固件布局不同。Debian 使用 `overlay/overlay-debian/`；M2-Linux 使用独立的 `overlay/overlay-linux/`、M2-Linux 配置片段和编译输出。不要用 Debian 的 `buildall` 构建 M2-Linux，也不要把两个系统的 overlay 或应用二进制混用。

## 主要环境变量

| 变量 | 默认值/用途 |
|---|---|
| `QPI_M2_LINUX_ARTIFACT_DIR` | 基线打包输出目录；固定要求为 SDK 内 `build/m2-linux/firmware/` |
| `QPI_M2_LINUX_BASE_FIRMWARE` | 下载包解压后的分区输入目录；默认 `prebuilds/linux/firmware-base/` |
| `QPI_M2_LINUX_BASE_URL` | 固件压缩包 URL；默认 Quectel M2-Linux 下载地址 |
| `QPI_M2_LINUX_BASE_SHA256` | 可选的固件压缩包 SHA256；默认不校验 |
| `QPI_M2_LINUX_OVERLAY_DIR` | 快速模式文件覆盖目录；默认 `overlay/overlay-linux/` |
| `QPI_M2_LINUX_REMOVE_LIST` | 快速模式删除清单；默认 `overlay/overlay-linux/REMOVE.txt` |
