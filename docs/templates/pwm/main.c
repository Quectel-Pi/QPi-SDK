/*
 * ============================================================
 *  Quectel M2 (RK3576) PWM 控制示例
 * ------------------------------------------------------------
 *  功能: 通过 sysfs 控制空闲 PWM 通道，默认按控制器标识定位板载 LED
 *  预期现象: 默认以 1 kHz、10% 占空比点亮 LED，最多运行 10 秒并释放通道
 * ============================================================
 *  注意: 不用于风扇或背光；程序拒绝选择板载风扇的 PWM 控制器
 *  指定其他通道前，先确认控制器、引脚复用和通道归属
 */

#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define PWM_CHIP     {{PWM_CHIP}} /* -1: discover the onboard LED controller */
#define PWM_CHANNEL  {{PWM_CHANNEL}}
#define PERIOD_NS    {{PERIOD_NS}}
#define DUTY_PERCENT {{DUTY_PERCENT}}

static volatile sig_atomic_t stopped;

static void stop(int sig)
{
    stopped = sig;
}

static int find_chip(char *out, size_t size)
{
    if (PWM_CHIP >= 0) {
        snprintf(out, size, "/sys/class/pwm/pwmchip%d", PWM_CHIP);
        char link[PATH_MAX], path[PATH_MAX];
        if (snprintf(link, sizeof(link), "%s/device", out) >= (int)sizeof(link)) {
            fprintf(stderr, "PWM device path too long: %s\n", out);
            return -1;
        }
        if (!realpath(link, path)) {
            perror(link);
            return -1;
        }
        const char *name = strrchr(path, '/');
        if (name && strcmp(name + 1, "2add1000.pwm") == 0) {
            fprintf(stderr, "Onboard fan PWM is reserved; use the pwmfan hwmon interface\n");
            return -1;
        }
        return 0;
    }
    glob_t chips = {0};
    int rc = glob("/sys/class/pwm/pwmchip[0-9]*", GLOB_ERR, NULL, &chips);
    int found = 0;
    if (rc == 0) {
        for (size_t i = 0; i < chips.gl_pathc; ++i) {
            char link[PATH_MAX], path[PATH_MAX];
            if (snprintf(link, sizeof(link), "%s/device", chips.gl_pathv[i]) >= (int)sizeof(link) ||
                !realpath(link, path))
                continue;
            const char *name = strrchr(path, '/');
            if (name && strcmp(name + 1, "27330000.pwm") == 0) {
                if (snprintf(out, size, "%s", chips.gl_pathv[i]) >= (int)size)
                    break;
                ++found;
            }
        }
    }
    globfree(&chips);
    if (found != 1) {
        fprintf(stderr, "Cannot identify a unique PWM controller for the onboard LED (27330000.pwm)\n");
        return -1;
    }
    return 0;
}

static int write_attr(const char *dir, const char *attr, long value)
{
    char path[PATH_MAX], text[32];
    if (snprintf(path, sizeof(path), "%s/%s", dir, attr) >= (int)sizeof(path)) {
        fprintf(stderr, "PWM attribute path too long: %s/%s\n", dir, attr);
        return -1;
    }
    int fd = open(path, O_WRONLY | O_CLOEXEC);
    if (fd < 0) { perror(path); return -1; }
    int length = snprintf(text, sizeof(text), "%ld", value);
    ssize_t written = write(fd, text, (size_t)length);
    int status = 0;
    if (written != length) {
        if (written >= 0) errno = EIO;
        perror(path);
        status = -1;
    }
    if (close(fd) < 0) {
        perror(path);
        status = -1;
    }
    return status;
}

int main(void)
{
    const long period = PERIOD_NS, percent = DUTY_PERCENT;
    if (PWM_CHIP < -1 || PWM_CHANNEL < 0 || (PWM_CHIP == -1 && PWM_CHANNEL != 0) ||
        period <= 0 || percent < 0 || percent > 100) {
        fprintf(stderr, "Invalid PWM chip, channel, period or duty\n");
        return 1;
    }
    long duty = (period / 100) * percent + (period % 100) * percent / 100;
    char chip[128], pwm[160];
    if (find_chip(chip, sizeof(chip)) < 0)
        return 1;
    snprintf(pwm, sizeof(pwm), "%s/pwm%d", chip, PWM_CHANNEL);

    struct sigaction action = { .sa_handler = stop };
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) < 0 || sigaction(SIGTERM, &action, NULL) < 0) {
        perror("sigaction"); return 1;
    }
    if (write_attr(chip, "export", PWM_CHANNEL) < 0)
        return 1;

    int enabled = 0, status = 1;
    if (!stopped && write_attr(pwm, "period", period) == 0 &&
        write_attr(pwm, "duty_cycle", duty) == 0 &&
        write_attr(pwm, "enable", 1) == 0) {
        enabled = 1;
        printf("%s enabled: period=%ld ns duty=%ld ns (up to 10 seconds)\n",
               pwm, period, duty);
        fflush(stdout);
        const struct timespec delay = { .tv_sec = 10 };
        int waited = stopped ? 0 : nanosleep(&delay, NULL);
        if (waited == 0 || stopped)
            status = 0;
        else
            perror("nanosleep");
    }
    if (enabled && write_attr(pwm, "enable", 0) < 0)
        status = 1;
    if (write_attr(chip, "unexport", PWM_CHANNEL) < 0)
        status = 1;
    return status ? status : (stopped ? 128 + stopped : 0);
}
