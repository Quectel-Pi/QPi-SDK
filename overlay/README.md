# 按系统隔离的 Overlay 定制目录

本目录统一管理两套系统的定制输入。**文件必须放进对应子目录，不要直接放在本目录根层。**

| 子目录 | 目标系统 | 内容 | 构建入口 |
|---|---|---|---|
| [overlay-debian/](overlay-debian/README.md) | M2 Debian | rootfs 文件覆盖、SDK 自有设备树 `.dts` | `buildrootfs`、`buildoverlays`、`buildall`、`buildpack` |
| [overlay-linux/](overlay-linux/README.md) | M2-Linux / Buildroot 350V01 | rootfs 文件覆盖、符号链接及 `REMOVE.txt` 删除清单 | `buildm2linux`、`buildm2linux rootfs` |

## 如何放文件

- Debian：`overlay/overlay-debian/etc/example.conf` → 板端 `/etc/example.conf`。
- Linux：`overlay/overlay-linux/etc/example.conf` → 板端 `/etc/example.conf`。
- 两个子目录都以各自的 rootfs 根目录为起点；**子目录名不会被写进镜像**。
- `README.md` 是说明文件，不写入 rootfs；Debian `.dts/.dtbo` 由设备树流程处理；Linux `REMOVE.txt` 只作为删除清单。

## 构建边界

Debian 的 rootfs 打包只读取 `overlay/overlay-debian/`，设备树 overlay 编译也只读取其中根层的 `.dts`，再收集内核内建 overlays。Linux 默认只读取 `overlay/overlay-linux/`。两套流程不扫描父目录，不自动合并另一系统的文件。

`buildm2linux` 会先编译仓库内核及配套模块，再执行 Linux 用户文件覆盖和删除；`buildm2linux rootfs` 只定制基线 rootfs，保留基线 boot 和模块。

两个系统均使用镜像工作副本，下载的 `prebuilds/` 分区基线不被修改。

## 旧目录迁移

原 `overlay/` 根层的 Debian 内容已移至 `overlay/overlay-debian/`；原 `overlays/m2-linux/` 已移至 `overlay/overlay-linux/`。所有默认构建入口已经同步，原命令无需更换。

显式配置过 `OVERLAY_DIR` 或 `QPI_M2_LINUX_OVERLAY_DIR` 的环境、CI 和外部脚本，需要更新为对应新路径；不要把 `overlay/` 父目录指定为输入。
