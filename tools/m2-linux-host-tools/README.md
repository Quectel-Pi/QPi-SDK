# M2-Linux 主机工具

此目录存放 M2-Linux 构建时使用的本机工具，不属于 `prebuilds/` 固件输入。

- `bin/e2fsck`：e2fsprogs 1.47.0，用于检查 M2-Linux 350V01 rootfs 的 ext4 特性；Ubuntu 22.04 自带的 e2fsck 1.46.5 不支持该镜像特性。
- `bin/resize2fs`：同为 e2fsprogs 1.47.0，用于将下载基线的 rootfs ext4 扩展至 `parameter.txt` 声明的分区容量。
- `lib/`：该 e2fsck 运行所需的共享库；二进制通过 `$ORIGIN/../lib` 查找依赖。
- `lib-resize2fs/`：与随附 `resize2fs` 匹配的 e2fsprogs 1.47.0 共享库，与 `lib/` 隔离以免混用 ABI 构建。
- `resize2fs` 与其配套库用基于 `$ORIGIN` 的 RUNPATH 定位同组共享库，不依赖构建机的绝对路径。
- `licenses/`：e2fsprogs NOTICE 和随附 util-linux 库的许可证说明/文本。

快速固件构建脚本会自动设置共享库路径并使用此目录中的 e2fsck/resize2fs，不需要手动 export；如需覆盖，可设置 `QPI_M2_LINUX_E2FSCK` 或 `QPI_M2_LINUX_RESIZE2FS`。独立检查命令：

```bash
tools/m2-linux-host-tools/bin/e2fsck -V
tools/m2-linux-host-tools/bin/e2fsck -fn prebuilds/linux/firmware-base/rootfs.img
LD_LIBRARY_PATH=tools/m2-linux-host-tools/lib-resize2fs tools/m2-linux-host-tools/bin/resize2fs
```

组件来源为 Quectel M2 Buildroot SDK 的 e2fsprogs 1.47.0；`e2fsck` 还使用 util-linux 2.39.3 的 `libblkid` 和 `libuuid`。上游许可证见 `licenses/`。这些工具仅供主机构建，不写入固件；扩容只操作临时 rootfs 副本，不改下载基线。
