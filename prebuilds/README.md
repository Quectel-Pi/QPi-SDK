# 本地下载和开发资源

本目录除本说明外不提交 Git。没有这些大文件是正常的，初始化工具会按需下载/提取。

| 名称 | 用途 | 创建方式 |
|---|---|---|
| base_image | Debian 分区底包，历史名保留兼容 | buildenv / fetch-base-image |
| debian-sysroot | Debian 应用 sysroot 工作副本 | buildenv / extract-sysroot |
| downloads/m2-linux-350V01 | M2-Linux 官方原始归档 | buildm2linux fetch |
| m2-linux-350V01-base | M2-Linux 原始分区基线 | buildm2linux fetch |
| m2_buildroot_sdk.tar.gz | Buildroot 应用 SDK 缓存 | setup-m2-linux-sdk |
| m2-linux-sdk | 解压、重定位后的 Buildroot SDK | setup-m2-linux-sdk |

底包不手改；sysroot 可由配套工具补齐开发包；新编译的固件/应用放 build，不放这里。
工具可能在本目录创建下载锁、临时解包目录和带时间戳备份；不要在下载/提取进行时清理。
旧 tools/sysroot、prebuilds/sysroot 的迁移见 [统一目录规范](../docs/directory-layout.md)。