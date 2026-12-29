# 已交付工具链入口

| 目录 | 用途 | 实际编译器 |
|---|---|---|
| gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu | 两系统内核编译，保留官方发行名 | 本目录中的 Linaro GCC 10.3 |
| m2-debian-rootfs-toolchain | Debian 应用 wrapper | 默认 prebuilds/debian/sysroot 内的 Debian GCC 14，经 QEMU/binfmt 运行 |

M2-Linux 应用的 Buildroot SDK **不在这里再复制一份**，统一由安装器放在 prebuilds/linux/app-sdk；归档缓存放 prebuilds/linux/downloads/。
内核、Debian 应用、M2-Linux 应用三者用途不同，不能只看 aarch64 就互换编译器。
详见 [目录规范](../docs/directory-layout.md)。