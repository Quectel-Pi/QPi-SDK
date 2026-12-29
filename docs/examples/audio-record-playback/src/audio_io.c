#include "audio_io.h"

#include "app_config.h"

#include <pulse/error.h>
#include <pulse/simple.h>

#include <math.h>
#include <stdio.h>
#include <string.h>

#define FRAMES_PER_BLOCK 320U

static void set_error(char *error, size_t capacity, const char *message)
{
    if (error && capacity > 0)
        (void)snprintf(error, capacity, "%s", message);
}

static pa_sample_spec make_sample_spec(void)
{
    return (pa_sample_spec){
        .format = PA_SAMPLE_S16LE,
        .rate = APP_SAMPLE_RATE,
        .channels = APP_CHANNELS,
    };
}

int audio_loopback_run(const char *source_name, const char *sink_name,
                       unsigned int duration_seconds, float gain,
                       const volatile sig_atomic_t *stop_requested,
                       audio_loopback_stats_t *stats,
                       char *error, size_t error_capacity)
{
    if (!source_name || !sink_name || duration_seconds == 0 ||
        duration_seconds > APP_MAX_DURATION_SECONDS || !isfinite(gain) ||
        gain < 0.0f || gain > APP_MAX_GAIN || !stats) {
        set_error(error, error_capacity, "实时音频回环参数无效");
        return -1;
    }
    memset(stats, 0, sizeof(*stats));

    pa_sample_spec spec = make_sample_spec();
    pa_buffer_attr capture_attr = {
        .maxlength = (uint32_t)-1,
        .tlength = (uint32_t)-1,
        .prebuf = (uint32_t)-1,
        .minreq = (uint32_t)-1,
        .fragsize = FRAMES_PER_BLOCK * sizeof(int16_t),
    };
    pa_buffer_attr playback_attr = {
        .maxlength = APP_SAMPLE_RATE * sizeof(int16_t) / 5U,
        .tlength = APP_SAMPLE_RATE * sizeof(int16_t) / 20U,
        .prebuf = (uint32_t)-1,
        .minreq = (uint32_t)-1,
        .fragsize = (uint32_t)-1,
    };
    int pa_error = 0;
    pa_simple *capture = pa_simple_new(NULL, "qpi-audio-live-loopback",
        PA_STREAM_RECORD, source_name, "live-microphone-capture", &spec,
        NULL, &capture_attr, &pa_error);
    if (!capture) {
        if (error && error_capacity > 0)
            (void)snprintf(error, error_capacity, "打开录音 source 失败: %s",
                           pa_strerror(pa_error));
        return -1;
    }

    pa_simple *playback = pa_simple_new(NULL, "qpi-audio-live-loopback",
        PA_STREAM_PLAYBACK, sink_name, "live-microphone-loopback", &spec,
        NULL, &playback_attr, &pa_error);
    if (!playback) {
        if (error && error_capacity > 0)
            (void)snprintf(error, error_capacity, "打开播放 sink 失败: %s",
                           pa_strerror(pa_error));
        pa_simple_free(capture);
        return -1;
    }

    fprintf(stderr, "实时 source=%s sink=%s rate=%u channels=%u gain=%.3f\n",
            source_name, sink_name, APP_SAMPLE_RATE, APP_CHANNELS, gain);
    const uint64_t target_frames = (uint64_t)duration_seconds * APP_SAMPLE_RATE;
    int16_t block[FRAMES_PER_BLOCK];
    int result = 0;
    while (stats->captured_frames < target_frames &&
           !(stop_requested && *stop_requested)) {
        size_t frames = FRAMES_PER_BLOCK;
        uint64_t remaining = target_frames - stats->captured_frames;
        if (frames > remaining)
            frames = (size_t)remaining;
        if (pa_simple_read(capture, block, frames * sizeof(*block), &pa_error) < 0) {
            if (stop_requested && *stop_requested)
                break;
            if (error && error_capacity > 0)
                (void)snprintf(error, error_capacity, "PulseAudio 录音失败: %s",
                               pa_strerror(pa_error));
            result = -1;
            break;
        }
        stats->captured_frames += frames;
        for (size_t i = 0; i < frames; ++i)
            block[i] = (int16_t)lrintf((float)block[i] * gain);
        if (pa_simple_write(playback, block, frames * sizeof(*block), &pa_error) < 0) {
            if (error && error_capacity > 0)
                (void)snprintf(error, error_capacity, "PulseAudio 实时回放失败: %s",
                               pa_strerror(pa_error));
            result = -1;
            break;
        }
        stats->played_frames += frames;
    }

    if (result == 0 && !(stop_requested && *stop_requested) &&
        pa_simple_drain(playback, &pa_error) < 0) {
        if (error && error_capacity > 0)
            (void)snprintf(error, error_capacity, "等待实时回放队列结束失败: %s",
                           pa_strerror(pa_error));
        result = -1;
    }
    pa_simple_free(playback);
    pa_simple_free(capture);
    return result;
}