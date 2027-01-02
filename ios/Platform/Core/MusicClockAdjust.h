#pragma once
#include "MusicClockProbe.h"

// This opt-in experiment adjusts only the identified BGM player during
// one emulated frame, then removes its overrides. No ROM or SRAM writes.
typedef void (*MusicClockWriteByte)(void *, uint32_t, uint8_t);
typedef void (*MusicClockWriteHalf)(void *, uint32_t, uint16_t);
typedef struct {
    void *context;
    MusicClockReadWord read;
    MusicClockWriteByte byte;
    MusicClockWriteHalf half;
} MusicClockIO;
typedef struct {
    uint32_t address;
    uint8_t high, low, appliedHigh, appliedLow;
} MusicClockTrackPatch;
typedef struct {
    uint32_t player, song, tracks, clock;
    uint16_t originalScale, appliedScale;
    unsigned count;
    MusicClockTrackPatch track[10];
} MusicClockFramePatch;

static inline uint8_t musicClockByte(MusicClockIO io, uint32_t address) {
    return (uint8_t)(io.read(io.context, address & ~3u) >> ((address & 3u) * 8));
}
static inline uint16_t musicClockHalf(MusicClockIO io, uint32_t address) {
    return (uint16_t)(io.read(io.context, address & ~3u) >> ((address & 2u) * 8));
}
static inline uint16_t musicClockTicks(uint16_t nativeTempo, uint16_t scale) {
    return (uint16_t)(((uint32_t)nativeTempo * scale) >> 8);
}
static inline bool musicClockBegin(MusicClockIO io, double speed, MusicClockFramePatch *patch) {
    if (!patch) return false;
    *patch = (MusicClockFramePatch){0};
    MusicClockCompensation correction;
    if (!io.read || !io.byte || !io.half || !musicClockTarget(speed, &correction) || speed <= 1) return false;
    uint32_t player = musicClockBackground(io.read, io.context);
    if (!player) return false;
    uint32_t status = io.read(io.context, player + 4);
    uint32_t song = io.read(io.context, player);
    if ((status & 0x80000000u) || !(status & 0x3ffu) ||
        (status & 0xfc00u) || song < 0x08000000u || song >= 0x0e000000u) return false;

    uint16_t tempo = musicClockHalf(io, player + 0x1c);
    uint16_t scale = musicClockHalf(io, player + 0x1e);
    uint16_t ticks = musicClockHalf(io, player + 0x20);
    if (!scale || scale > 1024 || !tempo || tempo > 512 ||
        ticks != musicClockTicks(tempo, scale)) return false;
    uint16_t slower = (uint16_t)lround(scale * correction.tempoFactor);
    if (!slower || !musicClockTicks(tempo, slower)) return false;

    patch->player = player;
    patch->song = song;
    patch->clock = io.read(io.context, player + 0x0c);
    patch->tracks = io.read(io.context, player + 0x2c);
    patch->originalScale = scale;
    patch->appliedScale = slower;
    int pitchDelta = (int)lround(correction.pitchSemitones * 256);
    for (unsigned i = 0; i < 10; ++i) {
        uint32_t at = patch->tracks + i * 0x50;
        if (!(musicClockByte(io, at) & 0x80)) continue;
        uint8_t high = musicClockByte(io, at + 0x0b);
        uint8_t low = musicClockByte(io, at + 0x0d);
        int pitch = (int)(int8_t)high * 256 + low + pitchDelta;
        if (pitch < -32768 || pitch > 32767) continue;
        // Split signed fixed point into high and low bytes without relying
        // on implementation-defined signed right shifts.
        uint16_t bits = (uint16_t)pitch;
        patch->track[patch->count++] = (MusicClockTrackPatch){
            at, high, low, (uint8_t)(bits >> 8), (uint8_t)bits
        };
    }
    io.half(io.context, player + 0x1e, slower);
    io.half(io.context, player + 0x20, musicClockTicks(tempo, slower));
    for (unsigned i = 0; i < patch->count; ++i) {
        MusicClockTrackPatch t = patch->track[i];
        io.byte(io.context, t.address + 0x0b, t.appliedHigh);
        io.byte(io.context, t.address + 0x0d, t.appliedLow);
        io.byte(io.context, t.address, musicClockByte(io, t.address) | 0x0c);
    }
    return true;
}

static inline void musicClockEnd(MusicClockIO io, const MusicClockFramePatch *patch) {
    if (!patch || !patch->player || !io.read || !io.byte || !io.half) return;
    // The game may stop its frame while an unrelated effects player is
    // inside its update. The BGM address was validated before the frame;
    // check its own identity and current fields, not other players' locks.
    uint32_t player = patch->player;
    if (!musicClockIsRam(player, 0x40)) return;
    uint32_t ident = io.read(io.context, player + 0x34);
    if ((ident != 0x68736d53u && ident != 0x68736d54u) ||
        io.read(io.context, player) != patch->song ||
        io.read(io.context, player + 0x2c) != patch->tracks ||
        io.read(io.context, player + 0x0c) < patch->clock) return;
    // Respect native tempo and pitch changes made inside the frame.
    if (musicClockHalf(io, player + 0x1e) == patch->appliedScale) {
        uint16_t tempo = musicClockHalf(io, player + 0x1c);
        if (tempo && tempo <= 512) {
            io.half(io.context, player + 0x1e, patch->originalScale);
            io.half(io.context, player + 0x20, musicClockTicks(tempo, patch->originalScale));
        }
    }
    for (unsigned i = 0; i < patch->count; ++i) {
        MusicClockTrackPatch t = patch->track[i];
        uint8_t flags = musicClockByte(io, t.address);
        if (!(flags & 0x80) || musicClockByte(io, t.address + 0x0b) != t.appliedHigh ||
            musicClockByte(io, t.address + 0x0d) != t.appliedLow) continue;
        io.byte(io.context, t.address + 0x0b, t.high);
        io.byte(io.context, t.address + 0x0d, t.low);
        // If fast-forward or the option is turned off, the driver restores
        // the unmodified pitch on its next native sound update.
        io.byte(io.context, t.address, flags | 0x0c);
    }
}
