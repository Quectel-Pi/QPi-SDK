---
name: kernel-driver
description: "Quectel PI M2 内核驱动：安全字符设备示例、platform/I2C compatible 匹配、外部 .ko 编译、Debian/M2-Linux 内核构建树区别、模块部署与 dmesg/probe 调试。WHEN: kernel driver, kernel module, .ko, insmod, rmmod, char device, platform driver, i2c driver, probe, compatible, printk, 写驱动, 内核模块, 字符设备, 驱动课程实验, 模块编译. DO NOT USE FOR: 只改 DTS（sdk-devicetree）、内核固件整体编译（sdk-build）、用户态程序（app-build）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 内核驱动：先匹配运行内核与构建树

## 1. 系统/工具链/产物不可混用

源码修改在仓库 kernel；不改 prebuilds、sources 或生成镜像里的副本。

| 目标 | 匹配的内核构建位置 | 依据 |
|---|---|---|
| Debian | kernel（当前脚本树内构建） | [build-kernel.sh](../../../tools/build-kernel.sh) |
| M2-Linux | build/m2-linux/kernel（独立源码镜像及产物） | [build-m2-linux-kernel.sh](../../../tools/build-m2-linux-kernel.sh)、[源码同步](../../../tools/m2-linux-kernel-source.sh) |

不能用 Debian 的 kernel/.config、Module.symvers 给 M2-Linux 编模块。先查目标板 uname、运行配置（若可读）、已安装模块 vermagic/依赖，再对应构建的 include/config/kernel.release、.config、Module.symvers。只有版本号相同不保证 ABI 相同。

内核使用脚本选定的内核工具链（默认随 SDK 的 Linaro 10.3），不是 source build.sh 建立的 Debian **应用** wrapper。外部模块构建使用已核实的绝对 KDIR、绝对 M 路径、ARCH=arm64 和该内核的 CROSS_COMPILE；清除应用 sysroot/用户自定义构建污染应放在隔离进程中，不擅改用户全局环境。

需要准备树时转 [sdk-build](../../10-build-deploy/sdk-build/SKILL.md)，先征求构建范围；modules_prepare 不会生成 CONFIG_MODVERSIONS 所需的完整 Module.symvers。不默认编巨大 SDK，也不 make clean/mrproper。

## 2. 最小只读字符设备（Linux 6.1）

以下是教学代码，**不接管任何 GPIO/硬件**。使用 miscdevice 避免手工主次设备号与创建设备节点；仍须在匹配内核中编译并由用户要求才加载。

```c
#include <linux/fs.h>
#include <linux/miscdevice.h>
#include <linux/module.h>

static ssize_t my_read(struct file *file, char __user *buf,
                       size_t len, loff_t *ppos)
{
        static const char message[] = "hello from kernel\n";

        return simple_read_from_buffer(buf, len, ppos,
                                       message, sizeof(message) - 1);
}

static const struct file_operations my_fops = {
        .owner = THIS_MODULE,
        .read = my_read,
        .llseek = no_llseek,
};

static struct miscdevice my_device = {
        .minor = MISC_DYNAMIC_MINOR,
        .name = "qpi_mychar",
        .fops = &my_fops,
        .mode = 0400,
};

static int __init my_init(void)
{
        return misc_register(&my_device);
}

static void __exit my_exit(void)
{
        misc_deregister(&my_device);
}

module_init(my_init);
module_exit(my_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("QPi read-only teaching device");
```

Kbuild/Makefile 中 obj-m += mychar.o，对应源码 mychar.c。simple_read_from_buffer 的本仓库实现见 [libfs.c](../../../kernel/fs/libfs.c)：尊重 len、文件偏移、EOF、负偏移与 copy_to_user 结果；不把 sizeof(message) 含 NUL 无条件拷给任意长度用户缓冲区。

misc_register 返回原始 errno；注册失败不执行已注册路径的清理。若改用 cdev，必须保存每步错误并逆序回滚 cdev/class/device/设备号；不可 return -1 丢失 errno 或泄漏已申请资源。需要 write 时另行设计有界缓冲、并发与错误语义，本例不假装支持写入。

## 3. platform / I2C 驱动

- 先读本仓库对应子系统已有驱动与头文件，核对 probe/remove 签名；不同内核版本 API 不照搬。
- DTS compatible 与 of_device_id、MODULE_DEVICE_TABLE 对应；I2C client address、寄存器协议、of/id match 同时检查。没有资源的节点不虚构 mydev@0/reg 占位属性。
- 优先 devm_* 管理适用资源，但不能代替工作队列/定时器/IRQ 等异步操作的正确停止。probe 每个错误返回准确 errno，延迟依赖保留 -EPROBE_DEFER，remove 不留悬挂回调。
- 电源/reset/引脚由 regulator、reset、pinctrl、GPIO descriptor 等合适子系统管理；不抢现有 consumer，不在 probe 里随意切整板电源。

## 4. 验证、部署与诊断

1. file/readelf 验证 .ko 为 AArch64；modinfo 查 vermagic、depends、签名，核对配置和符号版本。不对主机内核 insmod 板端模块。
2. 用户要求测试后才推到目标板私有临时目录。先保存 dmesg/现有模块状态，再加载；insmod 不自动解依赖，安装后 modprobe 依赖 depmod 元数据。
3. miscdevice 的 /dev 节点需要 devtmpfs/udev 等支持；无节点先查 /sys/class/misc/qpi_mychar/dev，不硬编码 major，也不 chmod 666。
4. 只读示例测试覆盖：len=0、短读（1 字节分段）、正常读取、读完 EOF、重新打开；返回字节数不超过请求，无越界/日志告警。未执行这些测试就注明未验证。
5. 用户要求卸载后确认无打开引用/异步任务，正常 rmmod；不强制卸载。永久安装按 [rootfs](../../10-build-deploy/sdk-rootfs/SKILL.md) 的目标系统路径和精确 kernel release 配置加载/依赖。

invalid module format 查完整内核日志、vermagic/CRC/架构；Unknown symbol 查符号导出/依赖/配置；Operation not permitted 查权限、签名策略、lockdown 等，**不建议关闭安全机制**。probe 未执行查 DT 生效、驱动绑定、disabled、deferred devices，不能只比较 compatible 字符串。

交付记录源码改动、目标内核构建证据、模块依赖、实际测试与卸载结果；没有实板不宣称加载通过。相关：[DTS](../../10-build-deploy/sdk-devicetree/SKILL.md)、[构建](../../10-build-deploy/sdk-build/SKILL.md)、[上板验证](../../10-build-deploy/sdk-board-test/SKILL.md)
