#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "MusicClockProbe.h"

// One core, one owner on the display thread.
void gameAudio(float *left,float *right,uint32_t frames);
void gameClearAudio(void);
// Switch only on the emulation thread while the audio consumer is stopped.
// The hardware still plays at 48 kHz: duration and pitch follow game speed.
static inline double gameAudioSampleRate(double speed) {
    return 48000.0 / ((speed >= 1.0 && speed <= 5.0) ? speed : 1.0);
}
void gameSetAudioSpeed(double speed);
// Experimental read-only diagnostic; never changes game audio or saves.
bool gameMusicClockProbe(MusicClockReport *out);
// Opt-in for the validated English cartridge only. No change at 1x.
bool gameSetNormalMusicEnabled(bool enabled);
void gameClose(void);
int gameWidth(void);
int gameHeight(void);
double gameRate(void);
bool gameRecognizes(const char *path);
int gameBoot(const char *rom, const char *save);
bool gameRestore(const void *data, size_t length);
bool gameSave(void *data);
#if defined(__APPLE__)
#include <TargetConditionals.h>
#if TARGET_OS_MACCATALYST || defined(STUDIO_CHECKPOINT_TEST)
// Mac reference host only. The core owns the size of its flat state.
size_t macCheckpointSize(void);
#endif
#endif
void gameStep(int buttons);
const uint32_t *gameVideo(void);
// Host clock override for deterministic replays. Does not change save data.
void gameSetClock(bool fixed, int64_t milliseconds);
