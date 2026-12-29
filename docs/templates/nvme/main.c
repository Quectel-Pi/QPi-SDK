/*
 * ============================================================
 *  Quectel M2 (RK3576) NVMe 存储检测示例
 * ------------------------------------------------------------
 *  功能: 通过 sysfs 只读枚举 NVMe 命名空间，读取型号和容量
 *  预期现象: 列出命名空间、型号和容量；未检测到命名空间时提示并返回非零
 * ============================================================
 *  注意: 不挂载、不格式化、不写盘；M2 的 PCIe 接口用于 NVMe SSD 或 5G 模组
 */

#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int report(const char *dir, const char *name)
{
    char path[512], model[128];
    snprintf(path, sizeof(path), "%s/%s/device/model", dir, name);
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); return -1; }
    int readable = fgets(model, sizeof(model), f) != NULL;
    fclose(f);
    if (!readable) {
        fprintf(stderr, "Cannot read NVMe model: %s\n", path);
        return -1;
    }
    size_t end = strlen(model);
    while (end && strchr(" \t\r\n", model[end - 1]))
        model[--end] = '\0';
    if (!end) {
        fprintf(stderr, "Empty NVMe model: %s\n", path);
        return -1;
    }

    snprintf(path, sizeof(path), "%s/%s/size", dir, name);
    f = fopen(path, "r");
    if (!f) { perror(path); return -1; }
    unsigned long long sectors;
    readable = fscanf(f, "%llu", &sectors) == 1;
    fclose(f);
    if (!readable || !sectors) {
        fprintf(stderr, "Cannot read NVMe capacity: %s\n", path);
        return -1;
    }
    printf("%s: %s, %.1f GB (%llu 512-byte sectors)\n",
           name, model, sectors * 512.0 / 1e9, sectors);
    return 0;
}

int main(void)
{
    const char *block_dir = "/sys/class/block";
    struct dirent **devices;
    int count = scandir(block_dir, &devices, NULL, alphasort);
    if (count < 0) {
        perror(block_dir);
        return 1;
    }
    int found = 0, failed = 0;
    for (int i = 0; i < count; ++i) {
        unsigned controller, ns;
        char suffix;
        const char *name = devices[i]->d_name;
        if (sscanf(name, "nvme%un%u%c", &controller, &ns, &suffix) == 2) {
            ++found;
            if (report(block_dir, name) < 0)
                failed = 1;
        }
        free(devices[i]);
    }
    free(devices);
    if (!found)
        fprintf(stderr, "No NVMe namespace detected; check device and PCIe enumeration\n");
    return failed || !found;
}
