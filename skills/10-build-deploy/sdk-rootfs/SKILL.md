---
name: sdk-rootfs
description: "Quectel PI M2 根文件系统定制：Debian 和 M2-Linux 均支持 overlay 文件覆盖、软链接和 REMOVE.txt 删除清单，按真实脚本执行并回读验证；区分两套输入/产物与 extract/repack 限制。WHEN: rootfs custom, add file to image, overlay-debian, overlay-linux, REMOVE.txt, symlink, buildall rootfs overlay, repack rootfs.img, 定制文件系统, 加文件进镜像, 预置配置, 删除系统文件, 软链接, 开机自启预置. DO NOT USE FOR: 编译内核（sdk-build）、设备树（sdk-devicetree）、临时部署（sdk-board-test）、应用编写（app-build）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "3.0.0"
---

# 根文件系统定制：按系统隔离，验证最终镜像

## 1. 两套入口不能混用

| 系统 | 持久输入 | 构建入口 | 最终 rootfs / 整包 |
|---|---|---|---|
| Debian | overlay/overlay-debian/ | `buildall` | build/Image/rootfs.img / build/result/update.img |
| M2-Linux / Buildroot | overlay/overlay-linux/ | `buildm2linux` | build/m2-linux/firmware/rootfs.img / update.img |

M2-Linux 仅改 rootfs 可用 `buildm2linux rootfs`，保留基线 boot 和模块；有内核变化用完整构建。
目录层级映射到板端 `/`，不修改 prebuilds、sources 或临时 rootfs。两套构建都先安装配套模块/固件，
再应用用户 overlay，最后删除；用户覆盖和删除不会被后续模块安装恢复。

## 2. 共用 overlay 能力

[共享实现](../../../tools/rootfs-overlay.sh)收集目录、普通文件和软链接：

- 普通文件及软链接新增/覆盖，旧目标先删除；不将非空目录直接替换为文件。
- 普通文件逐字节 dump/cmp，链接回读类型和目标，写入项回读权限；写入项属主为 root。
- 新目录保留源权限；已有目录不改变权限。不承诺完整保留 ACL、xattr 等元数据。
- 相对/绝对/长/悬空软链接均按目标镜像解释，不解引用宿主机目标。
- 镜像内父目录链接如 `/lib -> usr/lib` 在镜像内解析，循环链接会失败。
- 两套跳过根层 README.md、REMOVE.txt；Debian 另跳过 `*.dts` 和 `*.dtbo`，由设备树流程处理。
- 路径拒绝根目录、`..`、双引号、反斜线和换行；链接目标拒绝双引号、反斜线和换行。
- 失败须停止交付，不把 debugfs 退出 0 或 e2fsck 成功当成内容正确。

例如在 SDK 根目录，为 Debian 创建链接（路径应尚不存在）：

```bash
source build.sh
mkdir -p overlay/overlay-debian/opt/myapp
cp myprogram overlay/overlay-debian/opt/myapp/myprogram
chmod +x overlay/overlay-debian/opt/myapp/myprogram
ln -s myprogram overlay/overlay-debian/opt/myapp/current
buildall
```

M2-Linux 将输入改为 overlay/overlay-linux/，构建改用 `buildm2linux rootfs` 或 `buildm2linux`。
目标应用及依赖需随镜像提供；悬空链接可正确打包，但不代表应用可运行。
仅软链接或仅删除清单也会触发 Debian 完整构建的 rootfs 定制。

## 3. REMOVE.txt 持久删除

在所选 overlay 根层创建 REMOVE.txt，每行一个 rootfs 绝对路径：

```text
# 删除旧文件、软链接或空目录
/opt/myapp/old.conf
/opt/myapp/old-link
```

支持空行、`#` 注释及无末尾换行的清单。不存在的路径明确记录并跳过。
仅支持文件、软链接和空目录，不支持通配符或递归删除非空目录；目录按子项先、父目录后列出。
清单本身不能是软链接，不会写入镜像。不要删除启动、供电或系统关键文件。

Debian 独立 `./tools/build-rootfs.sh remove <路径> [输入镜像]` 每次从输入复制到
build/rootfs-overlay.img，不自动累积，也不能输入输出指向同一文件。持久删除统一用 REMOVE.txt。

## 4. 验证最终打包输入

以下以 Debian 为例；M2-Linux 将镜像路径改为 build/m2-linux/firmware/rootfs.img：

```bash
verify_dir=$(mktemp -d)
debugfs -R "dump /opt/myapp/myprogram $verify_dir/myprogram" build/Image/rootfs.img
cmp overlay/overlay-debian/opt/myapp/myprogram "$verify_dir/myprogram"
debugfs -R 'stat /opt/myapp/myprogram' build/Image/rootfs.img
debugfs -R 'stat /opt/myapp/current' build/Image/rootfs.img
debugfs -R 'stat /opt/myapp/old.conf' build/Image/rootfs.img
```

要求 cmp 成功，普通文件类型和权限正确，软链类型/目标正确，删除项不存在。
长链接可用 debugfs `cat` 回读目标；不能以板端 readlink 代替镜像验收。
临时校验目录用完后由操作者清理。镜像成功不等于上板成功。

systemd 的 `WantedBy=` 不会自动启用服务；可预置正确的 `.wants` 软链，
但仍须提供 unit、程序和依赖并检查板端服务状态，见 [服务流程](../../20-application/app-service/SKILL.md)。

## 5. extract/repack 仍是独立工具

[Debian 工具](../../../tools/build-rootfs.sh)的 extract 在 root 身份下可能可写挂载输入镜像，
已有挂载点不核对来源；否则用 debugfs rdump。不要对基线用 root extract。
repack 用目录占用估算容量后 mkfs.ext4 -d，不保持原 UUID、标签、分区容量及所有元数据；
结果没有自动注入整包的接口。不要把手工修改工作镜像或复制到 build/Image 当成持久流程。

相关：[构建](../sdk-build/SKILL.md)、[安全烧录](../sdk-flash/SKILL.md)、[上板验证](../sdk-board-test/SKILL.md)。
