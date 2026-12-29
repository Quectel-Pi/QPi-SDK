# M2 Debian 增量预置目录

本目录由 Debian 的 `build-rootfs.sh` 和 `build-kernel.sh` 使用，不读取同级 `overlay-linux/`。

## 应用层文件

目录结构对应 rootfs 根路径，例如 `etc/test-overlay.conf` → `/etc/test-overlay.conf`、`opt/test-app.sh` → `/opt/test-app.sh`。普通文件和软链接支持新增/覆盖，文件内容、链接目标和权限均回读校验；写入项属主为 root。不保留 ACL/xattr 等完整元数据。

## 软链接与删除清单

在 SDK 根目录创建软链接；目标按板端路径解释，不会解引用宿主机上的目标：

```bash
mkdir -p overlay/overlay-debian/opt/myapp
ln -s releases/v1 overlay/overlay-debian/opt/myapp/current
```

`REMOVE.txt` 每行填写一个 rootfs 绝对路径，支持空行及 `#` 注释，例如：

```text
# 删除旧文件、软链接或空目录
/opt/myapp/old.conf
/opt/myapp/old-link
```

不支持通配符或递归删除非空目录；删除不存在的路径会明确记录并跳过。拒绝根目录、含 `..`、双引号、反斜线或换行的路径；清单本身不能是软链接。不要删除系统启动及硬件运行必需文件。

`buildall` 先安装配套模块/固件和设备树 overlay，再应用用户文件/软链接，最后执行删除清单；即使目录中只有软链接或 REMOVE.txt 也生效。清单本身不写入 rootfs。软链接目标、镜像内父目录链接（如 `/lib -> usr/lib`）均在镜像内处理。目标应用也必须随镜像提供，悬空链接不代表应用可运行。

```bash
./tools/build-rootfs.sh apply              # 输出 build/rootfs-overlay.img
./tools/build-rootfs.sh remove /opt/xxx    # 删除镜像中的文件
./tools/build-rootfs.sh extract <img> <dir>
./tools/build-rootfs.sh repack <dir> <img>
```

出厂固件使用 `source build.sh` 后运行 `buildall`；不要仅手工改临时 rootfs。独立 `remove` 每次从输入镜像生成工作副本，不会自动累积；持久删除使用本目录 REMOVE.txt。`extract/repack` 不会自动接入整包流程。

核验最终打包输入，而不只看构建日志：

```bash
debugfs -R 'stat /opt/myapp/current' build/Image/rootfs.img
debugfs -R 'stat /opt/myapp/old.conf' build/Image/rootfs.img
```

第一项应为 `Type: symlink` 且目标正确，第二项应报告不存在；普通文件另外导出后用 `cmp` 验证。

`OVERLAY_DIR` 可指定自定义输入目录；默认只读取 `overlay/overlay-debian/`。打包使用工作副本，不污染 `prebuilds/debian/base_image/`。

## 设备树 overlays

本目录根层的 `.dts` 编译为 `.dtbo`，完整打包时写入 rootfs `/boot/overlays/` 和 `/usr/share/qpi-config/overlays/`。后者由配套 U-Boot 在启动时按标记加载；打包不会清空底包原有的其它 overlay。

```bash
buildall
```

内核内建 i2c3/i2c7/spi1/uart1 disable 和 can0-enable 共 5 个 overlay。自定义 overlay 即使编译并打包成功，也必须有配套启动加载逻辑才能生效。

新设备树 overlay 使用 `/dts-v1/;`、`/plugin/;`，通过 `fragment` 和 `target-path` 描述节点覆盖。应用层打包跳过 `.dts/.dtbo` 和本 README，不会将源码直接放进 rootfs。