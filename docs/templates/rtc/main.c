/*
 * ============================================================
 *  Quectel M2 (RK3576) RTC 实时时钟示例
 * ------------------------------------------------------------
 *  功能: 默认只读 /dev/rtc0；同步模式把系统 UTC 时间写入 RTC，不修改系统时钟
 *  预期现象: 打印 RTC 时间（UTC）；同步后读回，若驱动报告低压致数据无效则报错
 * ============================================================
 *  注意: 同步前确认系统时间正确；写 RTC 需要相应权限（通常为 root）
 *  验证断电保持须接好 RTC 备用电池，读到时间不代表已验证断电保持
 */

#include <fcntl.h>
#include <linux/rtc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <errno.h>
#include <time.h>
#include <unistd.h>

#define RTC_DEV "{{RTC_DEV}}"
#define ACTION  {{ACTION_SELECT}}   /* 0=read 1=sync 2=both */

static int print_rtc(int fd, const char *tag)
{
    struct rtc_time tm;
    if (ioctl(fd, RTC_RD_TIME, &tm) < 0) {
        perror("RTC_RD_TIME");
        return -1;
    }
    printf("%s: %04d-%02d-%02d %02d:%02d:%02d\n", tag,
           tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday,
           tm.tm_hour, tm.tm_min, tm.tm_sec);
    return 0;
}

static int check_voltage(int fd)
{
    unsigned int flags = 0;
    if (ioctl(fd, RTC_VL_READ, &flags) < 0) {
        if (errno == ENOTTY || errno == EOPNOTSUPP) {
            fprintf(stderr, "RTC voltage status is not supported by this driver\n");
            return 0;
        }
        perror("RTC_VL_READ");
        return -1;
    }
    if (flags & RTC_VL_DATA_INVALID) {
        fprintf(stderr, "RTC reports invalid time after low voltage; check backup power and set time before use\n");
        return -1;
    }
    return 0;
}

static int sync_from_system(int fd)
{
    time_t now = time(NULL);
    struct tm utc;
    if (now == (time_t)-1 || !gmtime_r(&now, &utc)) {
        perror("Read system clock");
        return -1;
    }
    struct rtc_time rtc = {
        .tm_sec = utc.tm_sec, .tm_min = utc.tm_min, .tm_hour = utc.tm_hour,
        .tm_mday = utc.tm_mday, .tm_mon = utc.tm_mon, .tm_year = utc.tm_year,
        .tm_wday = utc.tm_wday
    };
    if (ioctl(fd, RTC_SET_TIME, &rtc) < 0) {
        perror("RTC_SET_TIME");
        return -1;
    }
    puts("RTC updated from system time (UTC)");
    return 0;
}

int main(void)
{
    int fd = open(RTC_DEV, (ACTION == 0 ? O_RDONLY : O_RDWR) | O_CLOEXEC);
    if (fd < 0) { perror("open " RTC_DEV); return 1; }

    int failed;
    if (ACTION == 0)
        failed = print_rtc(fd, "RTC time (UTC)") < 0 || check_voltage(fd) < 0;
    else
        failed = (ACTION == 2 && print_rtc(fd, "Before (UTC)") < 0) ||
                 sync_from_system(fd) < 0 ||
                 print_rtc(fd, "After (UTC)") < 0 || check_voltage(fd) < 0;
    close(fd);
    return failed;
}
