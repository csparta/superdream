#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <math.h>

// Read-only MP2K player introspection. No song/instrument data is read and
// no guest memory is modified. The player count / track capacity heuristic is
// deliberately a diagnostic, not sufficient authorization to change audio.
typedef uint32_t (*MusicClockReadWord)(void *context, uint32_t address);
typedef struct {
    uint32_t players;
    uint32_t backgroundCandidates;
    uint32_t activeCandidates;
    uint32_t tempoScale;
    uint32_t tempoTicks;
    uint32_t sequenceClock;
} MusicClockReport;

static inline bool musicClockIsRam(uint32_t address, uint32_t length) {
    if ((address & 3u) || !length) return false;
    return (address >= 0x02000000u && address < 0x02040000u &&
            length <= 0x02040000u - address) ||
           (address >= 0x03000000u && address < 0x03008000u &&
            length <= 0x03008000u - address);
}

static inline bool musicClockInspect(MusicClockReadWord read, void *context, MusicClockReport *out) {
    if (!out) return false;
    *out = (MusicClockReport){0};
    if (!read) return false;
    // Driver's RAM pointer, signature, and linked player records; see
    // VGMDocs MusicPlayer2000 overview and the documented 32-bit structs.
    const uint32_t signature = 0x68736d53u;
    const uint32_t sound = read(context, 0x03007ff0u);
    if (!musicClockIsRam(sound, 0x28) || read(context, sound) != signature) return false;
    uint32_t player = read(context, sound + 0x24);
    uint32_t seen[16];
    MusicClockReport result = {0};
    while (player) {
        if (result.players == 16 || !musicClockIsRam(player, 0x40)) return false;
        for (uint32_t i = 0; i < result.players; ++i) if (seen[i] == player) return false;
        if (read(context, player + 0x34) != signature) return false;
        uint32_t count = read(context, player + 8) & 0xff;
        uint32_t tracks = read(context, player + 0x2c);
        if (count == 0 || count > 16 || !musicClockIsRam(tracks, count * 0x50)) return false;
        seen[result.players++] = player;
        // A high-capacity player is a BGM candidate, not a verified identity.
        if (count >= 8) {
            ++result.backgroundCandidates;
            uint32_t status = read(context, player + 4);
            uint32_t songPointer = read(context, player);
            uint32_t tempo = read(context, player + 0x20) & 0xffff;
            uint32_t ticks = read(context, player + 0x1c) & 0xffff;
            if (!(status & 0x80000000u) && (status & 0xffffu) &&
                songPointer >= 0x08000000u && songPointer < 0x0e000000u &&
                tempo > 0 && tempo <= 1024 && ticks > 0) {
                ++result.activeCandidates;
                result.tempoScale = tempo;
                result.tempoTicks = ticks;
                result.sequenceClock = read(context, player + 0x0c);
            }
        }
        player = read(context, player + 0x3c);
    }
    if (result.players < 2) return false;
    if (result.backgroundCandidates != 1 || result.activeCandidates != 1) {
        result.tempoScale = result.tempoTicks = result.sequenceClock = 0;
    }
    *out = result;
    return true;
}

// Mathematical target only: if the game runs s times faster, its sequence
// clock needs a reciprocal factor and the mixed stream needs pitch offset
// -12*log2(s). Real driver envelopes and unpitched percussion still need
// verification. This function does not modify a cartridge.
typedef struct {
    double tempoFactor;
    double pitchSemitones;
} MusicClockCompensation;
static inline bool musicClockTarget(double speed, MusicClockCompensation *result) {
    if (!result || !isfinite(speed) || speed < 1.0 || speed > 5.0) return false;
    result->tempoFactor = 1.0 / speed;
    result->pitchSemitones = -12.0 * log2(speed);
    return true;
}
