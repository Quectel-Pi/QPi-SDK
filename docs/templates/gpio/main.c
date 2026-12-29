/*
 * ============================================================
 *  Quectel M2 (RK3576) GPIO 字符设备示例
 * ------------------------------------------------------------
 *  功能: 通过 GPIO 字符设备 v2 读取输入，或演示限时高电平和高低电平交替输出
 *  预期现象: 默认读取并打印一次电平；输出模式结束时拉低并释放该引脚
 * ============================================================
 *  注意: 运行时传入 /dev/gpiochipN 和行偏移，不使用 sysfs 全局编号
 *  切换到输出模式前，先确认引脚复用、占用状态和外接电路
 */

#include <errno.h>
#include <fcntl.h>
#include <linux/gpio.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#define MODE {{MODE_SELECT}} /* 0=blink, 1=steady, 2=input */

static volatile sig_atomic_t stopped;

static void stop(int sig)
{
    stopped = sig;
}

static int set_value(int fd, int value)
{
    struct gpio_v2_line_values values = { .mask = 1, .bits = value };
    if (ioctl(fd, GPIO_V2_LINE_SET_VALUES_IOCTL, &values) == 0)
        return 0;
    perror("GPIO_V2_LINE_SET_VALUES_IOCTL");
    return -1;
}

int main(int argc, char **argv)
{
    if (argc != 3) {
        fprintf(stderr, "Usage: %s /dev/gpiochipN line-offset\n", argv[0]);
        return 1;
    }

    char *end;
    errno = 0;
    long offset = strtol(argv[2], &end, 10);
    if (errno || end == argv[2] || *end || offset < 0 || offset > 1023) {
        fprintf(stderr, "Invalid GPIO line offset: %s\n", argv[2]);
        return 1;
    }

    struct sigaction action = { .sa_handler = stop };
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) < 0 ||
        sigaction(SIGTERM, &action, NULL) < 0) {
        perror("sigaction");
        return 1;
    }
    int chip = open(argv[1], O_RDONLY | O_CLOEXEC);
    if (chip < 0) {
        perror(argv[1]);
        return 1;
    }
    struct gpio_v2_line_request req = {
        .offsets = { (unsigned)offset },
        .consumer = "qpi-gpio-demo",
        .config.flags = MODE == 2 ? GPIO_V2_LINE_FLAG_INPUT : GPIO_V2_LINE_FLAG_OUTPUT,
        .num_lines = 1
    };
    if (MODE != 2) {
        req.config.num_attrs = 1;
        req.config.attrs[0].attr.id = GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES;
        req.config.attrs[0].attr.values = 0;
        req.config.attrs[0].mask = 1;
    }
    if (ioctl(chip, GPIO_V2_GET_LINE_IOCTL, &req) < 0) {
        perror("GPIO_V2_GET_LINE_IOCTL");
        close(chip);
        return 1;
    }
    close(chip);

    int status = 0;
    if (MODE == 2) {
        struct gpio_v2_line_values values = { .mask = 1 };
        if (ioctl(req.fd, GPIO_V2_LINE_GET_VALUES_IOCTL, &values) < 0) {
            perror("GPIO_V2_LINE_GET_VALUES_IOCTL");
            status = 1;
        } else {
            printf("%s line %ld = %u\n", argv[1], offset,
                   (unsigned)(values.bits & 1));
        }
    } else {
        const struct timespec delay = { .tv_sec = MODE == 1 ? 5 : 0,
                                        .tv_nsec = MODE == 1 ? 0 : 500000000 };
        for (int step = 0; !stopped && step < (MODE == 1 ? 1 : 10); ++step) {
            if (set_value(req.fd, (step % 2) == 0) < 0) {
                status = 1;
                break;
            }
            if (nanosleep(&delay, NULL) < 0 && !stopped) {
                perror("nanosleep");
                status = 1;
                break;
            }
        }
        if (set_value(req.fd, 0) < 0)
            status = 1;
    }
    if (close(req.fd) < 0) {
        perror("close GPIO line");
        status = 1;
    }
    return status ? status : (stopped ? 128 + stopped : 0);
}
