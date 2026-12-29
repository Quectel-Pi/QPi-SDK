/*
 * ============================================================
 *  Quectel M2 (RK3576) TCP 客户端示例
 * ------------------------------------------------------------
 *  功能: 连接显式配置的 IPv4 TCP 服务，发送消息并尝试读取一次响应
 *  预期现象: 打印收到的响应；等待超时或服务端未回包就关闭连接时返回非零
 * ============================================================
 *  注意: 测试服务需主动回包，仅监听端口不够；本示例为明文通信，不传输凭据
 */

#include <arpa/inet.h>
#include <netdb.h>
#include <netinet/in.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#define SERVER_IP   "{{SERVER_IP}}"
#define SERVER_PORT "{{SERVER_PORT}}"
#define MESSAGE     "{{MESSAGE}}"

static int connect_with_timeout(int fd, const struct sockaddr_in *address)
{
    int flags = fcntl(fd, F_GETFL);
    if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) < 0)
        return -1;
    if (connect(fd, (const struct sockaddr *)address, sizeof(*address)) < 0) {
        if (errno != EINPROGRESS)
            return -1;
        struct pollfd wait = { .fd = fd, .events = POLLOUT };
        int ready = poll(&wait, 1, 3000);
        if (ready <= 0) {
            if (ready == 0) errno = ETIMEDOUT;
            return -1;
        }
        int error;
        socklen_t len = sizeof(error);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &len) < 0)
            return -1;
        if (error) {
            errno = error;
            return -1;
        }
    }
    return fcntl(fd, F_SETFL, flags);
}

int main(int argc, char **argv)
{
    const char *host = argc == 3 ? argv[1] : SERVER_IP;
    const char *port_text = argc == 3 ? argv[2] : SERVER_PORT;
    char *end;
    errno = 0;
    long port = strtol(port_text, &end, 10);
    struct sockaddr_in addr = { .sin_family = AF_INET };
    if ((argc != 1 && argc != 3) || errno || end == port_text || *end ||
        port < 1 || port > 65535 || inet_pton(AF_INET, host, &addr.sin_addr) != 1) {
        fprintf(stderr, "Usage: %s server-ipv4 port\n", argv[0]);
        return 1;
    }
    addr.sin_port = htons((unsigned short)port);

    int sock = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (sock < 0) { perror("socket"); return 1; }
    int result = 1;
    struct timeval limit = { .tv_sec = 3 };
    if (setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &limit, sizeof(limit)) < 0 ||
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit)) < 0) {
        perror("Set socket timeouts");
        goto cleanup;
    }
    printf("Connecting %s:%ld ...\n", host, port);
    if (connect_with_timeout(sock, &addr) < 0) {
        perror("connect");
        goto cleanup;
    }
    for (size_t sent = 0; sent < strlen(MESSAGE);) {
        ssize_t n = send(sock, MESSAGE + sent, strlen(MESSAGE) - sent, MSG_NOSIGNAL);
        if (n <= 0) {
            if (n == 0) errno = EIO;
            perror("send");
            goto cleanup;
        }
        sent += (size_t)n;
    }
    char buf[1024];
    ssize_t n = recv(sock, buf, sizeof(buf), 0);
    if (n < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK) errno = ETIMEDOUT;
        perror("recv");
    } else if (n == 0) {
        fprintf(stderr, "Server closed the connection without a reply\n");
    } else {
        printf("Server reply (%zd bytes): ", n);
        if (fwrite(buf, 1, (size_t)n, stdout) == (size_t)n && putchar('\n') != EOF)
            result = 0;
        else
            perror("stdout");
    }
cleanup:
    close(sock);
    return result;
}
