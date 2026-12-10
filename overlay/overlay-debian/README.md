# M2 Debian 增量预置目录

本目录由 Debian 的 `build-rootfs.sh` 和 `build-kernel.sh` 使用，不读取同级 `overlay-linux/`。

## 应用层文件

目录结构对应 rootfs 根路径，例如 `etc/test-overlay.conf` → `/etc/test-overlay.conf`、`opt/test-app.sh` → `/opt/test-app.sh`。可执行文件保留可执行权限。

```bash
./tools/build-rootfs.sh apply              # 输出 build/rootfs-overlay.img
./tools/build-rootfs.sh remove /opt/xxx    # 删除镜像中的文件
./tools/build-rootfs.sh extract <img> <dir>
./tools/build-rootfs.sh repack <dir> <img>
```

`OVERLAY_DIR` 可指定自定义输入目录；默认只读取 `overlay/overlay-debian/`。打包使用工作副本，不污染 `prebuilds/base_image/`。

## 设备树 overlays

本目录根层的 `.dts` 编译为 `.dtbo`，完整打包时写入 rootfs `/boot/overlays/`。

```bash
./tools/build-kernel.sh overlays
./tools/build-kernel.sh all
```

内核内建 i2c3/i2c7/spi1/uart1 disable 和 can0-enable 共 5 个 overlay。本目录保留 SDK 自有的 pwm2-disable，共发布 6 个；上游 2026-10 将 pwm2-disable 改名为 can0-enable，因此保留副本避免丢失原能力。

新设备树 overlay 使用 `/dts-v1/;`、`/plugin/;`，通过 `fragment` 和 `target-path` 描述节点覆盖。应用层打包跳过 `.dts/.dtbo` 和本 README，不会将源码直接放进 rootfs。