#include "app_config.h"
#include "audio_io.h"

#include <signal.h>
#include <stdio.h>
#include <string.h>

static volatile sig_atomic_t stop_requested = 0;

static void handle_signal(int signal_number)
{
    (void)signal_number;
    stop_requested = 1;
}

int main(int argc, char **argv)
{
    app_config_t config;
    char error[256] = {0};
    const int parse_result = app_config_parse(argc, argv, &config,
                                               error, sizeof(error));
    if (parse_result == 1) {
        app_config_print_usage(argv[0]);
        return 0;
    }
    if (parse_result < 0) {
        fprintf(stderr, "参数错误: %s\n", error);
        app_config_print_usage(argv[0]);
        return 2;
    }

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = handle_signal;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) < 0 ||
        sigaction(SIGTERM, &action, NULL) < 0) {
        perror("安装退出信号处理器失败");
        return 1;
    }

    audio_loopback_stats_t stats = {0};
    const int result = audio_loopback_run(config.source_name, config.sink_name,
        config.duration_seconds, config.gain, &stop_requested, &stats,
        error, sizeof(error));
    fprintf(stderr,
            "结束: captured_frames=%llu played_frames=%llu dropped_frames=%llu\n",
            (unsigned long long)stats.captured_frames,
            (unsigned long long)stats.played_frames,
            (unsigned long long)stats.dropped_frames);
    if (result != 0) {
        fprintf(stderr, "音频回环失败: %s\n", error);
        return 1;
    }
    puts(stop_requested ? "状态: 收到停止信号" : "状态: 正常结束");
    return 0;
}
