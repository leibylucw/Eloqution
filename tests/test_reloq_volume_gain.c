#include "reloq_volume_gain.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

enum { SAMPLES = 48000, CEILING = 29203 };

static int16_t input[SAMPLES], output[SAMPLES + 200];

static size_t run(int rate, int decibels, size_t block, int drain_midway)
{
    struct reloq_volume_gain gain;
    int16_t work[1100];
    size_t written = 0, ready;
    assert(!reloq_volume_gain_init(&gain, rate, decibels));
    for (size_t at = 0; at < SAMPLES; at += block) {
        size_t count = SAMPLES - at < block ? SAMPLES - at : block;
        for (size_t i = 0; i < count; ++i) work[i] = input[at + i];
        ready = reloq_volume_gain_process(&gain, work, count);
        assert(ready <= count);
        for (size_t i = 0; i < ready; ++i) output[written++] = work[i];
        if (drain_midway) {
            while ((ready = reloq_volume_gain_drain(&gain, work, 7)) != 0)
                for (size_t i = 0; i < ready; ++i) output[written++] = work[i];
            /* An index sent now follows exactly the samples before it. */
            assert(written == at + count);
        }
    }
    while ((ready = reloq_volume_gain_drain(&gain, work, 7)) != 0)
        for (size_t i = 0; i < ready; ++i) output[written++] = work[i];
    return written;
}

int main(void)
{
    static const int rates[] = {8000, 11025, 16000, 22050, 32000, 44100, 48000};
    struct reloq_volume_gain gain;
    assert(reloq_volume_gain_init(&gain, 22050, 0) == -1);
    assert(reloq_volume_gain_init(&gain, 22050, 13) == -1);
    assert(reloq_volume_gain_init(&gain, 96000, 3) == -1);
    for (size_t r = 0; r < sizeof rates / sizeof *rates; ++r)
        for (int decibels = 1; decibels <= 12; ++decibels) {
            double factor = pow(10.0, decibels / 20.0);
            /* Quiet speech gets the exact gain, without any limiting. */
            for (int i = 0; i < SAMPLES; ++i) input[i] = (int16_t)((i * 37) % 2001 - 1000);
            assert(run(rates[r], decibels, 1100, 0) == SAMPLES);
            for (int i = 0; i < SAMPLES; ++i)
                assert(output[i] == (int16_t)round(input[i] * factor));
            /* Full scale, including -32768, never passes the ceiling. */
            for (int i = 0; i < SAMPLES; ++i)
                input[i] = (int16_t)(i % 5000 < 2500 ? (i & 1 ? 32767 : -32768) : 500);
            for (int drain = 0; drain < 2; ++drain) {
                assert(run(rates[r], decibels, 11, drain) == SAMPLES);
                for (int i = 0; i < SAMPLES; ++i) assert(abs(output[i]) <= CEILING);
            }
        }
    puts("volume gain: exact quiet gain, peak ceiling, sample counts and index drains OK");
    return 0;
}
