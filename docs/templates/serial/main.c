/*
 * ============================================================
 *  Quectel M2 (RK3576) 串口通信示例
 * ------------------------------------------------------------
 *  功能: 打开指定 UART，配置波特率（默认 115200），把收到的字节写回同一串口
 *  预期现象: 板端终端实时显示收到的内容，串口对端收到原样回显
 * ============================================================
 *  注意: 指定已启用且未被占用的串口；Ctrl+C 退出时恢复原串口配置
 */

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <poll.h>
#include <signal.h>
#include <termios.h>
#include <unistd.h>

#define SERIAL_DEV "{{SERIAL_DEV}}"
#define BAUD_RATE  {{BAUD}}

static volatile sig_atomic_t stopped;

static void stop(int sig)
{
    stopped = sig;
}

static int set_baud(struct termios *tio, int baud)
{
    speed_t speed;
    switch (baud) {
        case 9600:   speed = B9600;   break;
        case 115200: speed = B115200; break;
        case 460800: speed = B460800; break;
        case 921600: speed = B921600; break;
        default: errno = EINVAL; return -1;
    }
    return cfsetispeed(tio, speed) < 0 || cfsetospeed(tio, speed) < 0 ? -1 : 0;
}

static int echo_data(int fd, const char *buf, size_t count)
{
    size_t sent = 0;
    while (sent < count && !stopped) {
        ssize_t n = write(fd, buf + sent, count - sent);
        if (n > 0) {
            sent += (size_t)n;
        } else if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            struct pollfd wait = { .fd = fd, .events = POLLOUT };
            int rc = poll(&wait, 1, 2000);
            if (rc > 0 && !(wait.revents & (POLLERR | POLLHUP | POLLNVAL)))
                continue;
            if (rc == 0) errno = ETIMEDOUT;
            else if (rc > 0) errno = EIO;
            return -1;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            if (n == 0) errno = EIO;
            return -1;
        }
    }
    return 0;
}

int main(int argc, char **argv)
{
    const char *device = argc == 2 ? argv[1] : SERIAL_DEV;
    if (argc > 2 || !*device) {
        fprintf(stderr, "Usage: %s /dev/ttySN (use a verified, unoccupied UART)\n", argv[0]);
        return 1;
    }
    struct sigaction action = { .sa_handler = stop };
    sigemptyset(&action.sa_mask);
    struct sigaction ignore_pipe = { .sa_handler = SIG_IGN };
    sigemptyset(&ignore_pipe.sa_mask);
    if (sigaction(SIGINT, &action, NULL) < 0 || sigaction(SIGTERM, &action, NULL) < 0 ||
        sigaction(SIGPIPE, &ignore_pipe, NULL) < 0) {
        perror("sigaction");
        return 1;
    }
    int fd = open(device, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        perror(device);
        return 1;
    }

    struct termios previous;
    if (tcgetattr(fd, &previous) < 0) {
        perror("tcgetattr"); close(fd); return 1;
    }
    struct termios tio = previous;
    cfmakeraw(&tio);
    tio.c_cflag |= (CLOCAL | CREAD);
    tio.c_cflag &= ~(CRTSCTS | CSTOPB);
    tio.c_iflag = IGNPAR;
    if (set_baud(&tio, BAUD_RATE) < 0 || tcsetattr(fd, TCSANOW, &tio) < 0) {
        perror("Configure UART"); close(fd); return 1;
    }
    fprintf(stderr, "Serial demo on %s @ %d baud\n", device, BAUD_RATE);
    fprintf(stderr, "Displaying and echoing received data, Ctrl+C to exit...\n");
    int status = 0;
    while (!stopped) {
        struct pollfd wait = { .fd = fd, .events = POLLIN };
        int ready = poll(&wait, 1, 500);
        if (ready == 0 || (ready < 0 && errno == EINTR))
            continue;
        if (ready < 0 || (wait.revents & (POLLERR | POLLHUP | POLLNVAL))) {
            if (ready < 0) perror("poll UART");
            else fprintf(stderr, "UART disconnected or unavailable\n");
            status = 1;
            break;
        }
        char buf[256];
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n > 0) {
            if (fwrite(buf, 1, (size_t)n, stdout) != (size_t)n || fflush(stdout) == EOF) {
                if (!stopped) {
                    perror("Write received data to stdout");
                    status = 1;
                }
                break;
            }
            if (echo_data(fd, buf, (size_t)n) < 0 && !stopped) {
                perror("write UART");
                status = 1;
                break;
            }
        } else if (n == 0 || (errno != EAGAIN && errno != EINTR)) {
            if (n == 0) errno = EIO;
            perror("read");
            status = 1;
            break;
        }
    }
    if (tcsetattr(fd, TCSANOW, &previous) < 0) {
        perror("Restore UART settings");
        status = 1;
    }
    close(fd);
    return status ? status : (stopped ? 128 + stopped : 0);
}
