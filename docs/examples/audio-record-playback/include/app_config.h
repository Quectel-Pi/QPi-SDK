#ifndef AUDIO_LIVE_LOOPBACK_APP_CONFIG_H
#define AUDIO_LIVE_LOOPBACK_APP_CONFIG_H

#include <stddef.h>

#define APP_SAMPLE_RATE 16000U
#define APP_CHANNELS 1U
#define APP_MAX_DURATION_SECONDS 30U
#define APP_DEFAULT_DURATION_SECONDS 5U
#define APP_DEFAULT_GAIN 0.01f
#define APP_MAX_GAIN 0.02f

typedef struct {
    const char *source_name;
    const char *sink_name;
    unsigned int duration_seconds;
    float gain;
} app_config_t;

/* Returns 0 on success, 1 for --help, and -1 for invalid arguments. */
int app_config_parse(int argc, char **argv, app_config_t *config,
                     char *error, size_t error_capacity);
void app_config_print_usage(const char *program);

#endif