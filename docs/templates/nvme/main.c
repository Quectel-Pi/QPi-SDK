/*
 * ============================================================
 *  Quectel M2 (RK3576) NVMe 存储检测示例
 * ------------------------------------------------------------
 *  功能: 通过 sysfs 只读枚举 NVMe 命名空间，读取型号和容量
 *  预期现象: 列出命名空间、型号和容量；未检测到命名空间时提示并返回非零
 * ============================================================
 *  注意: 不挂载、不格式化、不写盘；M2 的 PCIe 接口用于 NVMe SSD 或 5G 模组
 */

#include <glob.h>
#include <stdio.h>
#include <string.h>

static int report(const char *device)
{
    char path[512], model[128];
    snprintf(path, sizeof(path), "%s/device/model", device);
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); return -1; }
    int readable = fgets(model, sizeof(model), f) != NULL;
    fclose(f);
    if (!readable) {
        fprintf(stderr, "Cannot read NVMe model: %s\n", path);
        return -1;
    }
    model[strcspn(model, "\r\n")] = '\0';

    snprintf(path, sizeof(path), "%s/size", device);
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
           strrchr(device, '/') + 1, model, sectors * 512.0 / 1e9, sectors);
    return 0;
}

int main(void)
{
    glob_t devices = {0};
    int rc = glob("/sys/class/block/nvme[0-9]*n[0-9]*", GLOB_ERR, NULL, &devices);
    if (rc != 0 && rc != GLOB_NOMATCH) {
        fprintf(stderr, "Cannot enumerate NVMe namespaces (glob error %d)\n", rc);
        globfree(&devices);
        return 1;
    }
    int found = 0, failed = 0;
    for (size_t i = 0; i < devices.gl_pathc; ++i) {
        unsigned controller, ns;
        char suffix;
        const char *name = strrchr(devices.gl_pathv[i], '/') + 1;
        if (sscanf(name, "nvme%un%u%c", &controller, &ns, &suffix) != 2)
            continue;
        ++found;
        if (report(devices.gl_pathv[i]) < 0)
            failed = 1;
    }
    globfree(&devices);
    if (!found)
        fprintf(stderr, "No NVMe namespace detected; check device and PCIe enumeration\n");
    return failed || !found;
}
