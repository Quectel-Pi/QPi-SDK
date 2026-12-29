#include "app_config.h"

#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void set_error(char *error, size_t capacity, const char *message)
{
    if (error && capacity > 0)
        (void)snprintf(error, capacity, "%s", message);
}

void app_config_print_usage(const char *program)
{
    printf("用法: %s --source NAME --sink NAME --confirm-live-audio [选项]\n", program);
    puts("实时采集麦克风 PCM 并低增益送到扬声器；不落盘、不联网。");
    puts("  --duration SEC   运行秒数，范围 1..30，默认 5 秒");
    puts("  --gain VALUE     回放软件增益，范围 0..0.02，默认 0.01");
    puts("  --help           显示帮助");
}

int app_config_parse(int argc, char **argv, app_config_t *config,
                     char *error, size_t error_capacity)
{
    if (!config || argc < 1 || !argv) {
        set_error(error, error_capacity, "无效的参数");
        return -1;
    }

    *config = (app_config_t){
        .duration_seconds = APP_DEFAULT_DURATION_SECONDS,
        .gain = APP_DEFAULT_GAIN,
    };
    int confirmed_live_audio = 0;

    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--help") == 0) {
            return 1;
        } else if (strcmp(argv[i], "--source") == 0 && i + 1 < argc) {
            config->source_name = argv[++i];
        } else if (strcmp(argv[i], "--sink") == 0 && i + 1 < argc) {
            config->sink_name = argv[++i];
        } else if (strcmp(argv[i], "--duration") == 0 && i + 1 < argc) {
            const char *text = argv[++i];
            char *end = NULL;
            errno = 0;
            unsigned long value = strtoul(text, &end, 10);
            if (errno != 0 || end == text || *end != '\0' || value == 0 ||
                value > APP_MAX_DURATION_SECONDS) {
                set_error(error, error_capacity, "duration 必须是 1..30 秒的整数");
                return -1;
            }
            config->duration_seconds = (unsigned int)value;
        } else if (strcmp(argv[i], "--gain") == 0 && i + 1 < argc) {
            const char *text = argv[++i];
            char *end = NULL;
            errno = 0;
            float value = strtof(text, &end);
            if (errno != 0 || end == text || *end != '\0' || !isfinite(value) ||
                value < 0.0f || value > APP_MAX_GAIN) {
                set_error(error, error_capacity, "gain 必须是 0..0.02 范围内的有限数值");
                return -1;
            }
            config->gain = value;
        } else if (strcmp(argv[i], "--confirm-live-audio") == 0) {
            confirmed_live_audio = 1;
        } else {
            set_error(error, error_capacity, "参数缺失或不受支持；使用 --help 查看用法");
            return -1;
        }
    }

    if (!config->source_name || config->source_name[0] == '\0' ||
        !config->sink_name || config->sink_name[0] == '\0' ||
        !confirmed_live_audio) {
        set_error(error, error_capacity,
                  "必须指定 --source、--sink，并显式确认实时麦克风扬声器回环");
        return -1;
    }

    return 0;
}