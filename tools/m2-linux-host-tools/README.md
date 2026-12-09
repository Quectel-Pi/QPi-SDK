# M2-Linux 主机工具

此目录存放 M2-Linux 构建时使用的本机工具，不属于 `prebuilds/` 固件输入。

- `bin/e2fsck`：e2fsprogs 1.47.0，用于检查 M2-Linux 350V01 rootfs 的 ext4 特性；Ubuntu 22.04 自带的 e2fsck 1.46.5 不支持该镜像特性。
- `lib/`：该 e2fsck 运行所需的共享库；二进制通过 `$ORIGIN/../lib` 查找依赖。
- `licenses/`：e2fsprogs NOTICE 和随附 util-linux 库的许可证说明/文本。

快速固件构建脚本会自动设置共享库路径并使用此目录中的 e2fsck，不需要手动 export；如需覆盖，可设置 `QPI_M2_LINUX_E2FSCK`。独立检查命令：

```bash
tools/m2-linux-host-tools/bin/e2fsck -V
tools/m2-linux-host-tools/bin/e2fsck -fn prebuilds/m2-linux-350V01-base/rootfs.img
```

组件来源为 M2 Buildroot SDK：e2fsprogs 1.47.0、util-linux 2.39.3 的 `libblkid` 和 `libuuid`。上游 Buildroot 许可证标识见 `licenses/` 中的材料；工具仅作为本机构建辅助程序，不写入固件。
