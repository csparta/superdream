// Shared implementation. Include in exactly one translation unit per host.
#pragma once
#include "GameCore.h"
#include "GameRead.h"
#include <string.h>
#include <mgba/core/core.h>
#include <mgba/core/log.h>
static struct mCore *core;
#include <mgba/core/blip_buf.h>
#include <stdatomic.h>
#include "GameReadImpl.h"
#include "MusicClockAdjust.h"

static bool musicClockSupported, musicClockEnabled;
static double musicClockSpeed = 1.0;
static uint32_t musicClockAdjustedFrames;

static uint32_t musicProbeWord(void *context, uint32_t address) {
    (void)context;
    return core->busRead32(core, address);
}
static void musicProbeWriteByte(void *context, uint32_t address, uint8_t value) {
    (void)context;
    core->busWrite8(core, address, value);
}
static void musicProbeWriteHalf(void *context, uint32_t address, uint16_t value) {
    (void)context;
    core->busWrite16(core, address, value);
}
static MusicClockIO musicProbeIO(void) {
    return (MusicClockIO){NULL, musicProbeWord, musicProbeWriteByte, musicProbeWriteHalf};
}
bool gameSetNormalMusicEnabled(bool enabled) {
    musicClockEnabled = enabled && musicClockSupported;
    musicClockAdjustedFrames = 0;
    return !enabled || musicClockEnabled;
}
bool gameMusicClockProbe(MusicClockReport *out) {
    if (!out) return false;
    *out = (MusicClockReport){0};
    if (!core || core->platform(core) != mPLATFORM_GBA || !core->busRead32) return false;
    bool valid = musicClockInspect(musicProbeWord, NULL, out);
    if (valid) out->adjustedFrames = musicClockAdjustedFrames;
    return valid;
}

// Single producer on the emulation thread, single consumer in AVAudioEngine.
// Indices wrap as unsigned counters. Reset only with the engine stopped.
enum { Capacity = 8192 };
static int16_t pcm[2][Capacity];
static atomic_uint produced, consumed;
static bool primed;
void gameClearAudio(void){
    produced=consumed=0;
    primed=false;
}
void gameSetAudioSpeed(double speed) {
    // The caller stops the consumer before changing the resampling factor.
    gameClearAudio();
    musicClockSpeed = (speed >= 1.0 && speed <= 5.0) ? speed : 1.0;
    if (!core) return;
    for (int i = 0; i < 2; i++) {
        blip_t *channel = core->getAudioChannel(core, i);
        blip_set_rates(channel, core->frequency(core), gameAudioSampleRate(speed));
        blip_clear(channel);
    }
}
void gameAudio(float *left,float *right,uint32_t frames){
    unsigned read=atomic_load_explicit(&consumed,memory_order_relaxed);
    unsigned available=atomic_load_explicit(&produced,memory_order_acquire)-read;
    if(!primed && available>=1600)primed=true;
    unsigned count=primed?(frames<available?frames:available):0;
    for(unsigned i=0;i<count;i++){
        unsigned slot=(read+i)%Capacity;
        left[i]=pcm[0][slot]/32768.f;
        right[i]=pcm[1][slot]/32768.f;
    }
    if(count<frames){
        primed=false;
        memset(left+count,0,(frames-count)*sizeof(float));
        memset(right+count,0,(frames-count)*sizeof(float));
    }
    atomic_store_explicit(&consumed,read+count,memory_order_release);
}
// Drain every sample from this cartridge frame, before accepting the next
// input.
static void collectAudio(void) {
  unsigned write = atomic_load_explicit(&produced, memory_order_relaxed);
  unsigned used = write - atomic_load_explicit(&consumed, memory_order_acquire);
  blip_t *l = core->getAudioChannel(core, 0),
         *r = core->getAudioChannel(core, 1);
  int16_t temp[2][4096];
  while (blip_samples_avail(l) > 0 && blip_samples_avail(r) > 0) {
    int count = blip_samples_avail(l);
    if (count > blip_samples_avail(r))
      count = blip_samples_avail(r);
    if (count > 4096)
      count = 4096;
    blip_read_samples(l, temp[0], count, 0);
    blip_read_samples(r, temp[1], count, 0);
    // Keep latency bounded if the audio device is interrupted.
    if (used + count > 4096)
      continue;
    for (int i = 0; i < count; i++, write++) {
      pcm[0][write % Capacity] = temp[0][i];
      pcm[1][write % Capacity] = temp[1][i];
    }
    used += count;
  }
  atomic_store_explicit(&produced, write, memory_order_release);
}
static color_t video[256*224];
static unsigned width,height;
int gameWidth(void){return width;}
int gameHeight(void){return height;}
double gameRate(void){return (double)core->frequency(core)/core->frameCycles(core);}
void gameClose(void){
    musicClockSupported = musicClockEnabled = false;
    musicClockAdjustedFrames = 0;
    if(!core)return;
    releaseImage();
    mCoreConfigDeinit(&core->config);
    core->deinit(core);
    core=NULL;
}
bool gameRecognizes(const char *path){
    struct mCore *candidate=mCoreFind(path);
    if(!candidate)return false;
    free(candidate);
    return true;
}
_Static_assert(sizeof(color_t)==4,"expected RGBA8");
static void quiet(struct mLogger*l,int c,enum mLogLevel v,const char*f,va_list args){}
static struct mLogger logger={quiet,0};
int gameBoot(const char *rom,const char *save){
    mLogSetDefaultLogger(&logger);
    gameClose();
    core=mCoreFind(rom);
    if(!core)return 0;
    if(!core->init(core)){free(core);core=NULL;return 0;}
    mCoreInitConfig(core,"field");

    if(!mCoreLoadFile(core,rom)||!mCoreLoadSaveFile(core,save,false)){gameClose();return 0;}
    core->desiredVideoDimensions(core,&width,&height);
    if(!width||!height||width>256||height>224){gameClose();return 0;}
    memset(video,0,sizeof(video));
    core->setVideoBuffer(core,video,width);
    core->reset(core);
    // The existing enhanced reader recognizes this exact BPEE revision.
    // A different ROM, hack, or unsupported layout never receives writes.
    GameReadPort musicPort;
    musicClockSupported = gameReadPort(&musicPort) && musicPort.advanced &&
        musicPort.crc32 == 0x1f1c08fbu && core->busRead32 && core->busWrite8 && core->busWrite16;
    core->setAudioBufferSize(core,4096);
    gameSetAudioSpeed(1.0);
    // GB selects its model during reset, which can turn off the SGB border.
    core->desiredVideoDimensions(core,&width,&height);
    core->setVideoBuffer(core,video,width);
    return (int)core->stateSize(core);
}
bool gameRestore(const void *data,size_t length){
    return length==core->stateSize(core)&&core->loadState(core,data);
}
bool gameSave(void *data){return core->saveState(core,data);}
void gameStep(int buttons) {
  core->setKeys(core, buttons & (width == 240 ? 1023 : 255));
  MusicClockFramePatch musicPatch;
  bool adjusting = musicClockEnabled && musicClockSpeed > 1.0 &&
    musicClockBegin(musicProbeIO(), musicClockSpeed, &musicPatch);
  core->runFrame(core);
  if (adjusting) {
      musicClockEnd(musicProbeIO(), &musicPatch);
      ++musicClockAdjustedFrames;
  }
  collectAudio();
}
const uint32_t *gameVideo(void){return video;}
