#ifndef AUDIO_LIVE_LOOPBACK_AUDIO_IO_H
#define AUDIO_LIVE_LOOPBACK_AUDIO_IO_H

#include <signal.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint64_t captured_frames;
    uint64_t played_frames;
    uint64_t dropped_frames;
} audio_loopback_stats_t;

/* Live MIC->speaker loopback. No file is created. Returns 0 on normal stop. */
int audio_loopback_run(const char *source_name, const char *sink_name,
                       unsigned int duration_seconds, float gain,
                       const volatile sig_atomic_t *stop_requested,
                       audio_loopback_stats_t *stats,
                       char *error, size_t error_capacity);

#endif