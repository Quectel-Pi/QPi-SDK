/*
 * ============================================================
 *  Quectel M2 (RK3576) 系统信息监控示例
 * ------------------------------------------------------------
 *  功能: 查询板卡型号、thermal_zone0 温度、可用内存、负载、根文件系统和内核版本
 *  预期现象: 默认打印一份状态；循环模式每 2 秒刷新，按 Ctrl+C 退出
 * ============================================================
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define MONITOR {{MONITOR_SELECT}}   /* 0=once 1=loop */

static int read_file(const char *path, char *out, size_t size)
{
    FILE *fp = fopen(path, "r");
    if (!fp) { snprintf(out, size, "(不可读)"); return -1; }
    int readable = fgets(out, size, fp) != NULL;
    if (!readable) snprintf(out, size, "(空)");
    fclose(fp);
    /* 去掉换行 */
    size_t n = strlen(out);
    while (n && (out[n-1] == '\n' || out[n-1] == '\r')) out[--n] = '\0';
    return readable ? 0 : -1;
}

static void print_sysinfo(void)
{
    char buf[256];

    printf("======== M2 System Info ========\n");

    /* CPU */
    read_file("/proc/device-tree/model", buf, sizeof(buf));
    printf("Model   : %s\n", buf);
    read_file("/proc/cpuinfo", buf, sizeof(buf));
    char *hw = strstr(buf, "Hardware");
    if (hw) { char *e = strchr(hw, '\n'); if (e) *e = '\0'; printf("%s\n", hw); }
    read_file("/proc/device-tree/compatible", buf, sizeof(buf));
    printf("SoC     : %s\n", buf);

    /* 温度 (thermal zone 0) */
    char zone[64];
    read_file("/sys/class/thermal/thermal_zone0/type", zone, sizeof(zone));
    long temp;
    if (read_file("/sys/class/thermal/thermal_zone0/temp", buf, sizeof(buf)) == 0 &&
        sscanf(buf, "%ld", &temp) == 1)
        printf("Temp    : %.1f °C (%s)\n", temp / 1000.0, zone);
    else
        printf("Temp    : 不可用 (%s)\n", zone);

    /* 内存 */
    long mem_total = 0, mem_available = -1;
    FILE *fp = fopen("/proc/meminfo", "r");
    if (fp) {
        char line[128];
        while (fgets(line, sizeof(line), fp)) {
            if (sscanf(line, "MemTotal: %ld kB", &mem_total) == 1) continue;
            if (sscanf(line, "MemAvailable: %ld kB", &mem_available) == 1) break;
        }
        fclose(fp);
    }
    if (mem_total > 0 && mem_available >= 0 && mem_available <= mem_total)
        printf("Memory  : %ld MiB total, %ld MiB available (%.0f%% used estimate)\n",
               mem_total / 1024, mem_available / 1024,
               100.0 * (mem_total - mem_available) / mem_total);
    else
        printf("Memory  : 不可用（缺少有效的 MemTotal/MemAvailable）\n");

    /* 负载 */
    read_file("/proc/loadavg", buf, sizeof(buf));
    printf("Load    : %s\n", buf);

    /* 磁盘 */
    FILE *df = popen("df -h / | tail -1", "r");
    if (df) {
        if (fgets(buf, sizeof(buf), df)) printf("Disk    : %s", buf);
        pclose(df);
    }

    /* 内核版本 */
    read_file("/proc/version", buf, sizeof(buf));
    printf("Kernel  : %s\n", buf);
    printf("================================\n");
}

int main(void)
{
    do {
        print_sysinfo();
        if (MONITOR == 1) {
            printf("(refreshing in 2s, Ctrl+C to exit)\n");
            sleep(2);
        }
    } while (MONITOR == 1);
    printf("Done!\n");
    return 0;
}
