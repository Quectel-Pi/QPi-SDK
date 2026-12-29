/*
 * ============================================================
 *  Quectel M2 (RK3576) PCIe 设备枚举示例
 * ------------------------------------------------------------
 *  功能: 从 sysfs 枚举 PCI 总线设备（含桥），详细模式显示 ID、类别和可用的 PCIe 链路速率
 *  预期现象: 打印设备列表，未枚举到设备时给出提示
 * ============================================================
 *  注意: 枚举成功不代表功能可用；M2 的 PCIe 接口用于 5G 模组或 NVMe SSD
 */

#include <dirent.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DETAIL {{DETAIL_SELECT}}   /* 0=detail 1=brief */

static int print_attr(const char *dir, const char *name, const char *attr,
                      const char *label, int optional)
{
    char path[512], value[256];
    snprintf(path, sizeof(path), "%s/%s/%s", dir, name, attr);
    FILE *fp = fopen(path, "r");
    if (!fp) {
        if (optional && errno == ENOENT) {
            printf("  %-7s: ?\n", label);
            return 0;
        }
        perror(path);
    } else {
        int readable = fgets(value, sizeof(value), fp) != NULL;
        fclose(fp);
        if (readable) {
            value[strcspn(value, "\r\n")] = '\0';
            if (*value) {
                printf("  %-7s: %s\n", label, value);
                return 0;
            }
        }
        fprintf(stderr, "Cannot read PCI attribute: %s\n", path);
    }
    return 1;
}

int main(void)
{
    const char *dev_dir = "/sys/bus/pci/devices";
    struct dirent **list;
    int n = scandir(dev_dir, &list, NULL, alphasort);
    if (n < 0) { perror(dev_dir); return 1; }

    printf("PCI devices (including bridges) under %s:\n", dev_dir);
    int found = 0, failed = 0;
    for (int i = 0; i < n; i++) {
        if (list[i]->d_name[0] == '.') { free(list[i]); continue; }
        found = 1;
        printf("\n[%s]\n", list[i]->d_name);
        if (DETAIL == 0) {
            const char *name = list[i]->d_name;
            failed |= print_attr(dev_dir, name, "vendor", "vendor", 0);
            failed |= print_attr(dev_dir, name, "device", "device", 0);
            failed |= print_attr(dev_dir, name, "class", "class", 0);
            failed |= print_attr(dev_dir, name, "current_link_speed", "link", 1);
        }
        free(list[i]);
    }
    free(list);
    if (!found) printf("  (无 PCIe 设备, 请检查是否插入 5G 模组或 NVMe SSD)\n");

    if (!failed) printf("\nDone!\n");
    return failed;
}
