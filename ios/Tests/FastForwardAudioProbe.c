// Synthetic PCM only: no ROM, music, or external assets are used.
#include "GameCore.h"
#include <mgba/core/blip_buf.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>

int main(void) {
    const double clock = 16777216.0;
    const unsigned tickClocks = 280896;
    const double speeds[] = {1, 1.5, 2, 2.5, 3, 3.5, 4, 5, 1};
    blip_t *channel[2] = {blip_new(4096), blip_new(4096)};
    assert(channel[0] && channel[1]);
    for (unsigned j = 0; j < sizeof speeds / sizeof *speeds; j++) {
        double speed = speeds[j], rate = gameAudioSampleRate(speed);
        assert(fabs(rate * speed - 48000.0) < .001);
        int ticks = (int)(600 * speed);
        for (int c = 0; c < 2; c++) {
            blip_set_rates(channel[c], clock, rate);
            blip_clear(channel[c]);
        }
        long total = 0;
        int nonzero[2] = {0, 0};
        for (int i = 0; i < ticks; i++) {
            int count = -1;
            for (int c = 0; c < 2; c++) {
                short samples[4096];
                blip_add_delta(channel[c], 0, c ? -1000 : 1000);
                blip_add_delta(channel[c], tickClocks / 2, c ? 1000 : -1000);
                blip_end_frame(channel[c], tickClocks);
                int n = blip_samples_avail(channel[c]);
                assert(n > 0 && n <= 4096);
                assert(blip_read_samples(channel[c], samples, n, 0) == n);
                for (int k = 0; k < n; k++) if (samples[k]) nonzero[c]++;
                if (c == 0) count = n;
                else assert(n == count);
            }
            total += count;
        }
        double expected = ticks * (double)tickClocks / clock * rate;
        assert(fabs(total - expected) <= 1.0);
        assert(nonzero[0] > total / 2 && nonzero[1] > total / 2);
        printf("%gx: %ld output frames, both channels audible\n", speed, total);
    }
    blip_delete(channel[0]);
    blip_delete(channel[1]);
    return 0;
}
