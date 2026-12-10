# Quectel M2 SDK

Quectel PI M2 (RK3576) 开发 SDK，支持两个核心功能，**脱离原生 SDK 实现**：

1. **内核编译打包** — 修改内核源码 → 编译 ko 驱动放 overlay → 内核二进制 + 设备树打包到启动镜像
2. **应用层自定义开发** — 开放文件系统镜像，通过 overlay 机制追加客户自定义应用/脚本/服务等文件

此外，仓库提供独立的 **M2-Linux（Buildroot）三类入口**：应用交叉编译、仓库内核/设备树/menuconfig、基线固件 rootfs 定制打包。不提供完整 Buildroot/U-Boot 源码构建。两套系统的工具链、配置、覆盖目录和产物分开，Debian 既有命令不变。详见 [双系统命令及验收说明](docs/m2-linux-app-sdk/commands.md)。

## VS Code 插件开发

SDK 支持 VS Code 插件开发：

- 插件下载地址：https://marketplace.visualstudio.com/items?itemName=Quectel.quectelpi
- 插件使用说明文档：https://github.com/quectel-developer/qpi-vscode-extension-doc

## 目录结构

完整规则见 [目录职责、命名与清理规范](docs/directory-layout.md)，包括每个目录放什么、是否提交 Git、如何生成和哪些内容不能删除。旧目录检查/迁移使用 `bash tools/migrate-sdk-layout.sh --check` / `--apply`，不会联网或覆盖已有资源。

```
QPi-SDK/
├── kernel/               # 内核源码 (6.1.118) + 编译产物
├── overlay/              # 按系统分开的输入覆盖目录
│   ├── overlay-debian/   # M2 Debian/既有流程的应用层文件覆盖 + 设备树 overlays
│   └── overlay-linux/    # M2-Linux 快速固件专用 rootfs overlay（与 Debian 完全分开）
├── prebuilds/            # 下载的固件、应用 SDK 压缩包及解压内容，不放编译产物
│   ├── m2_buildroot_sdk.tar.gz # M2-Linux 应用 SDK 下载缓存
│   ├── m2-linux-sdk/     #   解压并重定位后的 Buildroot 应用工具链
│   ├── base_image/       #   固件底包 (rootfs.img/boot.img/parameter.txt 等)
│   ├── debian-sysroot/   #   Debian 应用开发根文件系统（自动提取，可补齐开发包）
│   ├── downloads/m2-linux-350V01/ # M2-Linux 在线下载的原始固件包
│   ├── m2-linux-350V01-base/ #   解压后的 M2-Linux 分区基线（本地忽略）
│   └── ...               #   其他从网络下载/解出的固件分区基线
├── build/m2-linux/kernel/ # M2-Linux 内核独立编译输出（源码使用本仓库 kernel/）
├── build/m2-linux/app_demo/ # M2-Linux demo 应用最终产物（平铺）
├── build/m2-linux/firmware/ # M2-Linux 最终固件产物（平铺）
├── build/debian/apps/    # Debian CMake 应用独立构建目录（工程名 + 路径摘要）
├── tools/                # ★ 工具与脚本
│   ├── m2-linux-host-tools/ # e2fsck 1.47 及其运行库
│   ├── build-kernel.sh   #   内核编译打包 (kernel/boot/overlays/all/pack/check/clean)
│   ├── build-rootfs.sh   #   应用层 overlay 打包 (apply/remove/extract/repack)
│   ├── gen-package-file.sh   # 按 parameter.txt 生成固件打包清单 package-file
│   ├── sync-upstream.sh  #   同步上游核源码改动 (内核更新)
│   ├── environment-setup.sh  # 交叉编译环境
│   ├── cmake/            #   CMake toolchain
│   ├── boot/ pack_tools/ #   FIT/固件打包工具
│   └── migrate-sdk-layout.sh # 旧 sysroot 目录检查/迁移，不覆盖数据
├── toolchains/           # 工具链: 内核 Linaro 10.3 + M2 Debian rootfs wrapper
├── projects/             # 用户应用源码；newapp 默认在这里创建工程
├── skills/               # AI skills (sdk-build/flash/overlays/board-test)
├── docs/                 # 文档、examples/templates 参考、M2-Linux App SDK 说明
├── build.sh              # source 后注册 build* 命令，并导出交叉编译变量
└── Makefile              # 顶层便捷入口
```

## 推荐入口：source build.sh

```bash
cd /path/to/QPi-SDK
source build.sh

newapp myapp           # 从模板创建应用
buildapp projects/myapp   # 编译应用
buildm2linuxapp docs/examples/m2-linux-smoke  # 使用 M2-Linux/Buildroot 工具链编译
buildm2linux prepare      # 检查 350V01 基线，准备增删文件目录
buildm2linux              # 本仓库内核/配套模块 + rootfs 定制打包
buildm2linux rootfs       # 仅定制 rootfs，保留下载基线 boot/模块
buildm2linux --explain    # 只查看流程，不开始编译
buildcheck              # 环境检查
buildkernel             # 编译内核
buildboot               # 生成 FIT boot.img
buildoverlays           # 编译 overlay/overlay-debian/*.dts
buildrootfs             # 应用 overlay/overlay-debian/ 到 rootfs 工作副本
buildall                # 完整生成 update.img (含内核编译)
buildpack               # 重编内核树中的 AIC8800 模块并打包 update.img (不编内核)
buildmenuconfig         # 内核 menuconfig
buildclean              # 清理构建产物
```

`source build.sh` 会导出 `SYSROOT`、`TOOLCHAIN`、`CMAKE_TOOLCHAIN_FILE`、`CROSS_COMPILE`、`CC/CXX` 等变量，后续进入 app 工程可直接 `make` 或运行 CMake。

M2 Debian 应用开发默认使用 `toolchains/m2-debian-rootfs-toolchain/`：它通过 qemu/binfmt 运行 `prebuilds/debian-sysroot` 内的 Debian GCC 14.2 + binutils 2.44，和 `RK_DEBIAN_TRIXIE=y` 的 rootfs.img/glibc 2.41 匹配。内核编译仍使用官方源码树同款 Linaro `aarch64-none-linux-gnu` 10.3 工具链。`QPI_SYSROOT` 可覆盖 Debian sysroot；buildenv、提取器、工具链补齐、wrapper、环境脚本及 CMake 使用同一选择。它不是 M2-Linux SDK 的覆盖变量。

### M2-Linux（Buildroot）基线增量固件

M2-Linux 固件原始下载包与解压基线放在本地忽略的 `prebuilds/` 下；新生成的固件统一平铺在 `build/m2-linux/firmware/`。平时运行 `buildm2linux`：使用仓库自带 `kernel/` 增量编译后基于 350V01 打包，不依赖作者电脑上的原厂 SDK 或 worktree。下载包不需要有 `update.img`。不要用 Debian 的 `buildall/buildpack` 构建 M2-Linux。简要用法：

```bash
source build.sh
buildm2linux fetch        # 首次准备：下载固件包并提取分区文件
buildm2linux prepare      # 可选检查：确认基线和 overlay/overlay-linux/ 已就绪
buildm2linux menuconfig   # 可选：改内核配置，变化保存到仓库的 M2-Linux 专用片段
buildm2linux              # 日常构建：本仓库内核增量编译 + 基线定制打包
```

基线打包和内核编译后打包最终都输出到 `build/m2-linux/firmware/update.img`，并平铺放置分区镜像、`BUILD-INFO.txt` 和 `SHA256SUMS`。构建成功后会替换该目录中的上一套固件产物；下载归档与输入分区保留在 `prebuilds/`。M2-Linux demo 的最终可执行文件统一输出到 `build/m2-linux/app_demo/`，CMake 中间文件保存在 build 下的隐藏缓存目录。

rootfs 文件改动位于 `overlay/overlay-linux/`，目录结构对应 rootfs 根目录；删除项写入 `overlay/overlay-linux/REMOVE.txt`。内核/DTS 直接修改仓库 `kernel/`；M2-Linux 配置保存到 `kernel/arch/arm64/configs/qpi_m2_linux.config` 并随代码提交。内核流程同时编译配套模块，包括基线平铺加载的 AIC8800 模块；更新内核应同时更新配套 rootfs，不要只替换 boot。Buildroot 用户态软件包/ABI 变化仍需另行提供依赖；具体边界见 [M2-Linux 固件构建说明](docs/m2-linux-app-sdk/firmware-build.md)。构建只生成固件，不刷写设备。

**功能范围：**内核和构建脚本随仓库交付。Linux 将本仓库实时源码同步到 `build/m2-linux/kernel/` 并在其中增量编译，包含未提交源码修改，排除 Debian 树内产物；不清理、不移动原 `kernel/` 的 Debian 配置。本仓库不提供完整 Buildroot rootfs、U-Boot、loader 或 recovery 的源码构建，不获取原厂 SDK，也不创建其 worktree；相应分区复用下载的固件基线。

### 应用工具链初始化与修复

M2-Linux / Buildroot 应用工具链首次使用运行 `bash tools/setup-m2-linux-sdk.sh`，自动从
https://developer.quectel.com/doc/files/m2_buildroot_sdk.tar.gz 下载、校验，压缩包及解压后的工具链统一放在 prebuilds 下。
下载地址及 SHA256 在 [初始化脚本](tools/setup-m2-linux-sdk.sh) 顶部配置；离线包及镜像设置见
[M2-Linux 应用 SDK](docs/m2-linux-app-sdk/README.md)。此入口不修改 Debian 工具链。

官方 rootfs 是运行时底包，不保证包含 GCC/G++。`buildenv` 和 sysroot 提取流程会调用
`tools/setup-app-toolchain.sh`，按底包 cpp-14 版本下载配套 Debian arm64 GCC/G++、
Binutils 2.44 及缺失依赖，解包到 sysroot，补齐入口链接并验证 C/C++ 编译链接。
下载通过 Debian archive keyring 校验，不在宿主安装 arm64 包、不修改底包镜像；
若依赖要求升级底包已有运行库则停止，不自动改变目标 ABI。首次需要联网、宿主 APT/dpkg
以及已启用的 qemu-aarch64 binfmt；当前支持 Debian trixie GCC 14 底包。

已有 sysroot 但出现 `tool not found in sysroot` 时，无需重新下载底包：

```bash
source build.sh
bash tools/setup-app-toolchain.sh          # 补齐工具链；已有且验证通过则跳过
bash tools/setup-app-toolchain.sh --check  # 只检查，并编译链接 C/C++ 测试程序
buildapp projects/myapp                   # 换成实际应用目录
```

若缺少宿主依赖或 QEMU，请先运行 `buildenv`，或安装依赖并启用 qemu-aarch64 binfmt。
`--plan` 会下载并检查依赖但不修改 sysroot；自定义目录用 `QPI_SYSROOT=/绝对路径` 指定。
默认下载源为 `https://deb.debian.org/debian`；网络受限时可用 `QPI_DEBIAN_MIRROR` 指定
提供 trixie 的 HTTPS Debian 镜像，签名校验仍保留。
重新提取 sysroot 会移除本地补装，提取流程会重新初始化工具链；不要手工拷贝单个 GCC 文件。

## 功能 1：内核编译打包

```bash
# 修改内核源码后编译
./tools/build-kernel.sh kernel      # 编译内核 + 内建 overlays
./tools/build-kernel.sh boot        # 生成 FIT boot.img
./tools/build-kernel.sh all         # 完整: 内核 + boot.img + overlays + update.img
./tools/build-kernel.sh pack        # 不编内核/overlays，重编内核树中的 AIC8800 模块并打包
./tools/build-kernel.sh check       # 环境检查
./tools/build-kernel.sh clean       # 清理

# 或使用顶层 Makefile（内部同样 source build.sh）
make check
make kernel
make all
make clean

# 产物
build/result/update.img             # 完整固件
kernel/boot.img                     # 启动镜像 (内核二进制 + 设备树)
build/overlays/*.dtbo               # 设备树 overlays (进 rootfs /boot/overlays/)
```

**ko 驱动**：编译的内核模块（`.ko`）放到 `overlay/overlay-debian/` 对应路径（如 `overlay/overlay-debian/lib/modules/...`），打包时随 rootfs 安装。

**`all` 与 `pack` 的区别**（首次编译内核很慢，之后是增量）：

| 命令 | 做的事 | 耗时 |
| --- | --- | --- |
| `all` / `buildall` | 编译内核 → FIT boot.img → overlays → 组装 → 打包 | 首次全量约 25+ 分钟，之后增量几分钟 |
| `pack` / `buildpack` | 组装 + 打包，**不编译内核/overlays** | 约 1 分钟（受 5.5GB 镜像读写限制） |

只想把现有 `boot.img` + 底包重新打成固件时用 `pack`。它会优先用 `kernel/boot.img`，
没有则沿用底包的 `boot.img`。

## 功能 2：应用层自定义开发

```bash
# 把客户自定义文件放进 overlay/overlay-debian/ (目录结构 == rootfs 路径)
# 例: overlay/overlay-debian/etc/xxx.conf → /etc/xxx.conf; overlay/overlay-debian/opt/app → /opt/app

# 应用 overlay 到文件系统镜像
./tools/build-rootfs.sh apply               # → build/rootfs-overlay.img
./tools/build-rootfs.sh remove /opt/xxx     # 删除镜像中文件
./tools/build-rootfs.sh extract <img> <dir> # 解压镜像
./tools/build-rootfs.sh repack <dir> <img>  # 重新打包
```

## 环境

```bash
# 交叉编译环境，推荐 source 顶层 build.sh
source build.sh
# 或 CMake 工程: -DCMAKE_TOOLCHAIN_FILE=tools/cmake/aarch64-m2-debian-toolchain.cmake
```

Makefile 示例默认按当前目录结构查找 `prebuilds/debian-sysroot` 和 `toolchains/`。

应用工具链选择顺序：`QPI_CROSS_COMPILE` 显式指定 > SDK 内置 M2 Debian rootfs wrapper > 宿主 `aarch64-linux-gnu-` > SDK 自带 Linaro 10.3。普通应用建议保持默认；只有调试旧 sysroot 或特殊工具链时再设置 `QPI_CROSS_COMPILE`。

## AI Skills

`skills/` 提供 SKILL.md 技能包（AI 助手按关键词自动加载）：
- `sdk-build`：编译 app/kernel/overlays/固件
- `sdk-flash`：rkdeveloptool 烧录
- `sdk-overlays`：设备树 overlay 管理
- `sdk-board-test`：上板验证/冒烟测试

## 应用开发（创建 + 编译）

### 方式 A：用 SDK 命令（推荐）

```bash
cd /path/to/QPi-SDK
source build.sh

# 1. 创建应用（从 hello 模板复制，已替换项目名/打印内容）
newapp myapp

# 2. 编译应用（自动识别 Makefile/CMake）
buildapp projects/myapp

# 3. 产物
#    CMake: build/debian/apps/myapp-<路径摘要>/myapp
#    Makefile: 由工程规则决定，通常是 projects/myapp/myapp
```

指定模板：`newapp myapp gpio`，可用模板：hello / gpio / serial / pwm / i2c / camera / network / thread / sysinfo / rtc / nvme / pcie。

### 方式 B：Makefile

```bash
make newapp NAME=myapp          # 创建
make app DIR=projects/myapp # 编译
```

### 方式 C：手动创建

在任意目录建 `main.c` + `Makefile`（参考 `docs/templates/hello/`），然后：

```bash
cd /path/to/QPi-SDK
source build.sh
buildapp <你的工程目录>
```

```c
// main.c 示例
#include <stdio.h>
int main(void) {
    printf("Hello from my app!\n");
    return 0;
}
```

```makefile
# Makefile 示例
CC      := $(if $(filter default,$(origin CC)),aarch64-linux-gnu-gcc,$(CC))
SYSROOT ?= $(QPI_SDK_TOPDIR)/prebuilds/debian-sysroot
CFLAGS  ?= --sysroot=$(SYSROOT) -I$(SYSROOT)/usr/include
LDFLAGS ?= --sysroot=$(SYSROOT) -L$(SYSROOT)/usr/lib/aarch64-linux-gnu
TARGET = myapp
all: $(TARGET)
$(TARGET): main.c
	$(CC) $(CFLAGS) $< -o $@ $(LDFLAGS)
clean:
	rm -f $(TARGET)
```



## 上游源码同步

`kernel/` 提取自完整源码仓库的 `kernel-6.1/`，当前同步点记录在 `tools/upstream/base.txt`。
上游有新提交时**不要直接 rsync 覆盖**，用同步脚本（只同步上游跟踪的源文件，本地定制做三方合并）：

```bash
./tools/sync-upstream.sh report          # 只读预检: 待同步提交/冲突风险/新配置片段
./tools/sync-upstream.sh apply --dry-run # 只读预演: 预检 + 变更清单, 不写盘
./tools/sync-upstream.sh apply           # 执行同步(冲突/未备案改动会在写盘前中止)
./tools/sync-upstream.sh snapshot        # 改过 kernel/ 后重新采集本地定制
```

同步成功后旧 `.config` 自动备份，下次构建重新生成配置；必需片段缺失时停止，
不静默丢掉新特性。配置入口已按上游统一，不使用 `rockchip-debug.config`。
完整固件从 kernel/drivers/net/wireless/aic8800 的唯一源码构建 AIC8800 SDIO 模块；
external/rkwifibt 仅保留配套固件。模块和固件均回读校验，不能仅凭 vermagic 判断兼容。
自动识屏设备树必须搭配支持它的 U-Boot：打包优先使用 SDK 自带的
[配套启动固件及说明](tools/boot/README.md)，不修改底包；旧 U-Boot 会被检查拒绝。
升级必须同时更新 U-Boot 和 boot，不能仅烧录 boot 分区。
详见 [同步记录与发布回归要求](docs/upstream-sync.md)。

**本地资源不提交**：`prebuilds/`、`sources/` 和 `demo/` 整目录被忽略。`prebuilds/` 放下载的固件、应用 SDK 归档及解压内容，`build/` 只放编译产物。内核改动必须提交到本仓库 `kernel/`，不能仅留在忽略的 `sources/` 中；第三方源码分发需按各自许可证和团队授权审查。

## 打包清单 package-file

`afptool` 打包固件时用 `prebuilds/base_image/package-file` 决定“哪个文件落到哪个分区”。
若该文件缺失，`build-kernel.sh` 会自动按 `parameter.txt` 补齐；也可手动执行：

```bash
./tools/gen-package-file.sh           # 生成
./tools/gen-package-file.sh --print   # 只看内容
./tools/gen-package-file.sh --force   # 强制重写
```

## 详细文档

- `overlay/README.md` — overlay 机制说明
- `tools/build-kernel.sh` — 内核打包脚本 (查看头部注释)
- `tools/build-rootfs.sh` — 应用层打包脚本 (查看头部注释)
- `skills/README.md` — AI 技能包说明
