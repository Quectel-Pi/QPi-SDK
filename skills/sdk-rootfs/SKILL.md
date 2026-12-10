---
name: sdk-rootfs
description: "Quectel PI M2 根文件系统定制：按真实脚本区分 Debian 普通新增文件与尚不完整的覆盖/删除/软链流水线，说明 debugfs 回读校验、extract/repack 限制；另列 M2-Linux 独立 overlay 与 REMOVE.txt 实现。WHEN: rootfs custom, add file to image, overlay-debian, overlay-linux, REMOVE.txt, buildrootfs, repack rootfs.img, 定制文件系统, 加文件进镜像, 预置配置, 删除系统文件, 开机自启预置. DO NOT USE FOR: 编译内核（sdk-build）、设备树（sdk-devicetree）、临时部署（sdk-board-test）、应用编写（app-build）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 根文件系统定制：先确认系统与能力边界

## 1. 两套实现不能混用

| 系统 | 输入目录 | 入口与产物 | 实际能力 |
|---|---|---|---|
| Debian | overlay/overlay-debian/ | `buildrootfs` → build/rootfs-overlay.img；`buildall` / `buildpack` → build/result/update.img | 普通新增文件，必须回读核验；不是完整的覆盖/删除/软链出厂定制流水线 |
| M2-Linux / Buildroot | overlay/overlay-linux/ | `buildm2linux rootfs` → build/m2-linux/firmware/update.img | 独立脚本有先删后写、软链创建、REMOVE.txt 删除文件或空目录的实现，仍需镜像及实板验收 |

目录层级映射到板端根目录；不要把输入放在 overlay 父目录，不修改 prebuilds 或 sources 输入基线。
M2-Linux 默认 `buildm2linux` 会编内核、配套模块并打包；历史参数 `buildm2linux all` 仅等价 `buildm2linux rootfs`，沿用基线 boot，不能当作内核全编。

## 2. Debian：只承诺可核验的普通新增文件

[apply 实现](../../tools/build-rootfs.sh#L81)只遍历 `find ... -type f`：

- 软链接不会被收集；跳过根层 README.md 及匹配 `*.dts`、`*.dtbo` 的文件。
- `debugfs write` 前没有删除旧目标。目标已存在时可能不覆盖，且 debugfs 仍退出 0；日志“写入成功”计数及 e2fsck 成功都不能证明内容一致。
- 可执行源文件会尝试把目标 mode 设为 `0100755`，不是完整保留权限、属主、ACL、xattr 等元数据。必须另外 `stat` 验证。
- 先检查目标不存在，优先使用新建的应用专属目录；不要依赖路径经过镜像中的软链接，也避免空格、换行和引号等未经脚本可靠处理的路径。

以下是**操作说明，不是本次审计要执行的构建**。在 SDK 根目录，假定当前目录已准备好 myprogram：

```bash
source build.sh
mkdir -p overlay/overlay-debian/opt/myapp
cp myprogram overlay/overlay-debian/opt/myapp/myprogram
chmod +x overlay/overlay-debian/opt/myapp/myprogram
debugfs -R 'stat /opt/myapp/myprogram' prebuilds/base_image/rootfs.img
# 仅在确认目标不存在后继续；已存在则停止，不把 apply 当覆盖工具。
buildrootfs
```

对新增文件做独立导出与逐字节比对，不能只看 `ls` 或退出码：

```bash
verify_dir=$(mktemp -d)
debugfs -R "dump /opt/myapp/myprogram $verify_dir/myprogram" build/rootfs-overlay.img
cmp overlay/overlay-debian/opt/myapp/myprogram "$verify_dir/myprogram"
debugfs -R 'stat /opt/myapp/myprogram' build/rootfs-overlay.img
```

`cmp` 必须成功，`stat` 的类型和可执行权限必须符合预期；失败就停止交付。临时校验目录用完后由操作者清理。
出整包可用 `buildall`；已有匹配内核产物时可用 `buildpack`。**打包后还要对 build/Image/rootfs.img 重做 dump/cmp/stat**，不能用前一次 buildrootfs 的验证代替最终打包输入验证。

## 3. Debian：覆盖、删除、软链和出厂自启的限制

- 普通应用 overlay 的覆盖不可靠；不能据此承诺替换已有配置或程序。
- `remove <路径> [输入镜像]` 每次都从指定输入（默认基线）复制到同一个 build/rootfs-overlay.img，再执行删除；多次默认调用**不累积**，不要输入输出指向同一文件。删除也需要回读确认，不信退出 0。
- Debian 没有接入 REMOVE.txt 删除清单；不要把 M2-Linux 的机制照搬过来。
- `buildall` / `buildpack` 的 [组装阶段](../../tools/build-kernel.sh#L331)会清理 build/Image 与 build/result，从基线重新应用 overlay，再写入 dtbo、模块及固件。手工修改的工作镜像、remove/repack 产物或手工复制到组装目录的 rootfs **不会自动保留**。
- dtbo/配套模块使用构建脚本内部“先删后写并回读”的专用函数，不代表普通应用 overlay 也支持覆盖。
- service 普通文件可按新增流程预置，但 `WantedBy=` 不会自动 enable；`.wants` 软链不会被 apply 收集。因此当前 Debian 出厂覆盖/持久删除/软链及服务自动启用，**缺少完整流水线支持**。需要时单独设计并验证构建能力，本技能不伪造完成方案。
- 可在已确认是 Debian 且 PID 1 为 systemd 的板上单独启用服务，见 [运行时服务流程](../app-service/SKILL.md#L16)。这属于部署后操作，不等于出厂镜像已启用。不要用“让服务启用自身”或未获启动入口的 firstboot 服务循环论证。

## 4. extract / repack 是独立工具，不是交付捷径

以 [extract/repack 实现](../../tools/build-rootfs.sh#L170)为准：

| 命令 | 真实行为及限制 |
|---|---|
| `extract <镜像> <目录>` | 先创建目录；若已是挂载点直接成功，不核对挂载来源；root 身份会尝试可写 loop 挂载，成功即返回，并非复制出一棵独立目录树；否则用 debugfs rdump。目标应为空且未挂载 |
| `repack <目录> <镜像>` | 按目录占用 + 10% + 64MiB 估算，truncate 输出后用 mkfs.ext4 -d 创建新 ext4，再 e2fsck；不是保持原镜像 UUID、标签、分区容量及所有元数据的克隆 |
| `clean` | 删除整个 build 工作目录，不只是 rootfs 产物；须先确认保留内容，不能当作无害的临时清理 |

不要对输入基线用 root extract：挂载后改目录会直接改动源镜像。不要覆盖原镜像，也不要把已挂载目录当作普通解包副本。
rdump 和 mkfs.ext4 -d 的权限/属主/软链/xattr 等需要逐项验证，不能笼统承诺“整镜像模式完整保留软链和全部元数据”。
repack 结果没有自动注入 Debian 整包的接口；不得给出“复制到 build/Image 再 buildpack”这种会被重建覆盖的步骤。

## 5. M2-Linux：独立脚本已实现，但不外推到 Debian

[M2-Linux 实现](../../tools/build-m2-linux-from-base.sh#L150)收集普通文件和软链，已有文件目标先 rm；普通文件写入后设置权限与 root 属主，软链另建；应用覆盖后处理 REMOVE.txt。
删除清单使用绝对路径，支持文件及空目录，不支持任意递归删目录；不要删启动、供电或系统关键文件。路径语法、目录软链解析等受脚本检查约束。

按确认过的目标系统准备输入后用 `buildm2linux rootfs`，核对最终 firmware 目录下 rootfs 的普通文件 dump/cmp、软链 stat/readlink 目标及删除项确实不存在。
有内核/模块变化则改用默认 `buildm2linux`，确保 boot 与配套 rootfs 一同交付。构建信息及 SHA256SUMS 只证明产物记录/完整性，不代替内容和实板验证。

## 6. 交付检查

- [ ] 系统、输入目录、最终 rootfs 路径和整包来源一致。
- [ ] 新增文件在最终打包输入镜像中 dump/cmp 一致，类型/权限另行核验。
- [ ] 不把 Debian 覆盖、remove、repack、软链或 WantedBy 当成已支持的持久出厂流水线。
- [ ] 构建成功不等于上板成功；当前安全烧录入口只支持经确认的整包，不支持单分区与备份。见 [安全烧录技能](../sdk-flash/SKILL.md#L1)。

相关：[构建](../sdk-build/SKILL.md#L1)、[服务](../app-service/SKILL.md#L1)、[上板验证](../sdk-board-test/SKILL.md#L1)。
