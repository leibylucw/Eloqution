#include "reloq_volume_gain.h"

#include <math.h>
#include <string.h>

int reloq_volume_gain_init(struct reloq_volume_gain *g, int sample_rate, int decibels)
{
    if (!g || sample_rate < 1000 || sample_rate > 48000 || decibels < 1 ||
        decibels > RELOQ_VOLUME_GAIN_MAX_DB) return -1;
    memset(g, 0, sizeof *g);
    g->gain = pow(10.0, decibels / 20.0);
    g->release = exp(-1.0 / (0.120 * sample_rate));
    g->level = 1.0;
    g->ceiling = floor(INT16_MAX * pow(10.0, -1.0 / 20.0));
    g->lookahead = (size_t)sample_rate * 2 / 1000;
    g->capacity = g->lookahead + 2;
    return 0;
}

static int16_t emit(struct reloq_volume_gain *g)
{
    int sample = g->pending[g->head];
    g->head = (g->head + 1) % g->capacity;
    --g->count;
    /* The front of this decreasing queue is the loudest pending sample. */
    double peak = g->peak_value[g->peak_head] * g->gain;
    double target = peak > g->ceiling ? g->ceiling / peak : 1.0;
    if (target < g->level) {
        double next = g->level - (1.0 - target) / (double)g->lookahead;
        g->level = next > target ? next : target;
    } else {
        double next = 1.0 - (1.0 - g->level) * g->release;
        g->level = next < target ? next : target;
    }
    double value = sample * g->gain;
    if (fabs(value) * g->level > g->ceiling) g->level = g->ceiling / fabs(value);
    value = round(value * g->level);
    if (g->peak_index[g->peak_head] == g->first) {
        g->peak_head = (g->peak_head + 1) % g->capacity;
        --g->peak_count;
    }
    ++g->first;
    if (value > g->ceiling) value = g->ceiling;
    if (value < -g->ceiling) value = -g->ceiling;
    return (int16_t)value;
}

size_t reloq_volume_gain_process(struct reloq_volume_gain *g, int16_t *pcm, size_t count)
{
    size_t ready = 0;
    for (size_t i = 0; i < count; ++i) {
        int magnitude = pcm[i] < 0 ? -(int)pcm[i] : pcm[i];
        while (g->peak_count && g->peak_value[
                (g->peak_head + g->peak_count - 1) % g->capacity] <= magnitude)
            --g->peak_count;
        size_t tail = (g->peak_head + g->peak_count++) % g->capacity;
        g->peak_index[tail] = g->next++;
        g->peak_value[tail] = magnitude;
        g->pending[(g->head + g->count++) % g->capacity] = pcm[i];
        /* pcm[i] was copied above, so writing at or before it is safe. */
        if (g->count > g->lookahead) pcm[ready++] = emit(g);
    }
    return ready;
}

size_t reloq_volume_gain_drain(struct reloq_volume_gain *g, int16_t *pcm, size_t capacity)
{
    size_t ready = 0;
    while (g->count && ready < capacity) pcm[ready++] = emit(g);
    return ready;
}
