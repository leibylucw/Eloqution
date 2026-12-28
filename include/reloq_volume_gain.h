#ifndef RELOQ_VOLUME_GAIN_H
#define RELOQ_VOLUME_GAIN_H

#include <stddef.h>
#include <stdint.h>

/* Optional output gain with a sample-peak limiter: 2 ms lookahead, 120 ms
 * release and a -1 dBFS ceiling. State is local to one utterance. */
#define RELOQ_VOLUME_GAIN_MAX_DB 12
#define RELOQ_VOLUME_GAIN_CAPACITY 98 /* 2 ms at 48 kHz, plus two */

struct reloq_volume_gain {
    double gain, release, level, ceiling;
    size_t lookahead, capacity;
    int16_t pending[RELOQ_VOLUME_GAIN_CAPACITY];
    int peak_value[RELOQ_VOLUME_GAIN_CAPACITY];
    size_t peak_index[RELOQ_VOLUME_GAIN_CAPACITY];
    size_t head, count, peak_head, peak_count, next, first;
};

/* Decibels are 1..12. Returns 0 on success. */
int reloq_volume_gain_init(struct reloq_volume_gain *, int sample_rate, int decibels);
/* Processes in place and returns the samples ready so far. This is at most
 * `count`; up to 2 ms stay pending for the lookahead. */
size_t reloq_volume_gain_process(struct reloq_volume_gain *, int16_t *pcm, size_t count);
/* Writes at most `capacity` pending samples. Call until it returns 0. */
size_t reloq_volume_gain_drain(struct reloq_volume_gain *, int16_t *pcm, size_t capacity);

#endif
