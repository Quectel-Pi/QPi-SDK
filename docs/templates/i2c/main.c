/*
 * ============================================================
 *  Quectel M2 (RK3576) I2C 寄存器读取示例
 * ------------------------------------------------------------
 *  功能: 用一次组合传输写入 8 位寄存器地址，再读取 1 字节
 *  预期现象: 打印总线设备路径、从设备地址、寄存器地址及读回值
 * ============================================================
 *  注意: 仅对已确认协议的外接设备操作；需要有效的总线号、7 位地址和寄存器地址
 *  不扫描总线，不强制访问已绑定的设备
 */

#include <errno.h>
#include <fcntl.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int parse(const char *text, int min, int max)
{
    char *end;
    errno = 0;
    long value = strtol(text, &end, 0);
    return errno || end == text || *end || value < min || value > max ? -1 : (int)value;
}

int main(int argc, char **argv)
{
    int bus = parse("{{I2C_BUS}}", 0, 65535);
    int addr = parse("{{DEV_ADDR}}", 0x08, 0x77);
    int reg = parse("{{REG_ADDR}}", 0, 0xff);
    if (argc == 4) {
        bus = parse(argv[1], 0, 65535);
        addr = parse(argv[2], 0x08, 0x77);
        reg = parse(argv[3], 0, 0xff);
    }
    if ((argc != 1 && argc != 4) || bus < 0 || addr < 0 || reg < 0) {
        fprintf(stderr, "Usage: %s bus 7-bit-address 8-bit-register\n", argv[0]);
        fprintf(stderr, "Use only for a confirmed external device with an 8-bit register protocol.\n");
        return 1;
    }
    char path[64];
    snprintf(path, sizeof(path), "/dev/i2c-%d", bus);
    int fd = open(path, O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror(path);
        return 1;
    }

    unsigned long funcs;
    int status = 1;
    if (ioctl(fd, I2C_FUNCS, &funcs) < 0) {
        perror("I2C_FUNCS");
    } else if (!(funcs & I2C_FUNC_I2C)) {
        fprintf(stderr, "%s does not support combined I2C transfers\n", path);
    } else if (ioctl(fd, I2C_SLAVE, addr) < 0) {
        perror("I2C_SLAVE");
    } else {
        unsigned char command = (unsigned char)reg, value = 0;
        struct i2c_msg msgs[] = {
            { .addr = (unsigned short)addr, .len = 1, .buf = &command },
            { .addr = (unsigned short)addr, .flags = I2C_M_RD, .len = 1, .buf = &value }
        };
        struct i2c_rdwr_ioctl_data transfer = { .msgs = msgs, .nmsgs = 2 };
        int count = ioctl(fd, I2C_RDWR, &transfer);
        if (count < 0) {
            perror("I2C_RDWR");
        } else if (count != 2) {
            fprintf(stderr, "I2C transfer completed %d/2 messages\n", count);
        } else {
            printf("%s: addr=0x%02x reg=0x%02x value=0x%02x\n", path, addr, reg, value);
            status = 0;
        }
    }
    close(fd);
    return status;
}
