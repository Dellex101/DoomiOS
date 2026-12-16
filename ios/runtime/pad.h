#pragma once
#include <math.h>
#include <stdint.h>
#include <string.h>
#include <stdatomic.h>

// Each nibble selects a destination bit in the XInput button word.
#define PAD_IDENTITY UINT64_C(0xfedcba9876543210)
static _Atomic uint64_t routing = PAD_IDENTITY;
static atomic_int leftZone;
static atomic_int rightZone;
static atomic_bool swapTriggers;

static uint16_t remapButtons(uint16_t buttons) {
    uint64_t map = atomic_load_explicit(&routing, memory_order_relaxed);
    if (map == PAD_IDENTITY) return buttons;
    uint16_t output = 0;
    while (buttons) {
        int bit = __builtin_ctz((unsigned)buttons);
        output |= 1u << ((map >> (bit * 4)) & 15);
        buttons &= buttons - 1;
    }
    return output;
}

static void applyZone(int16_t *xy, int percent) {
    if (percent <= 0 || percent >= 100) return;
    float radius = hypotf(xy[0], xy[1]);
    float threshold = percent * 327.67f;
    if (radius <= threshold) {
        xy[0] = 0;
        xy[1] = 0;
    } else if (radius < 32767) {
        float factor = (1 - threshold / radius) / (1 - percent / 100.0f);
        xy[0] = lroundf(xy[0] * factor);
        xy[1] = lroundf(xy[1] * factor);
    }
}

static void adjustPad(uint16_t buttons, uint8_t state[12], int16_t axes[4]) {
    uint16_t mapped = remapButtons(buttons);
    memcpy(state, &mapped, 2);
    if (atomic_load(&swapTriggers)) {
        uint8_t temp = state[2];
        state[2] = state[3];
        state[3] = temp;
    }
    applyZone(axes, atomic_load(&leftZone));
    applyZone(axes + 2, atomic_load(&rightZone));
}
