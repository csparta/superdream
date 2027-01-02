#include "MusicClockProbe.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

// Synthetic RAM, not an actual game or music sequence.
static uint32_t ram[0x8000 / 4];
static uint32_t readWord(void *context, uint32_t address) {
    (void)context;
    assert(address >= 0x03000000 && address < 0x03008000 && (address & 3) == 0);
    return ram[(address - 0x03000000) / 4];
}
static void put(uint32_t address, uint32_t value) {
    ram[(address - 0x03000000) / 4] = value;
}
static void fakePlayer(uint32_t address, uint32_t count, uint32_t next, uint32_t tracks) {
    put(address, 0x08002000);
    put(address+4, 1);
    put(address+8, count);
    put(address+0x0c, 121);
    put(address+0x1c, (256u<<16)|150);
    put(address+0x20, 150);
    put(address+0x2c, tracks);
    put(address+0x34, 0x68736d53);
    put(address+0x3c, next);
}
int main(void) {
    const uint32_t sound = 0x03000100, a=0x03000200, b=0x03000300;
    put(0x03007ff0, sound); put(sound, 0x68736d53); put(sound+0x24,a);
    fakePlayer(a, 10, b, 0x03001000); fakePlayer(b, 2, 0, 0x03002000);
    MusicClockReport r;
    assert(musicClockInspect(readWord, NULL, &r));
    assert(r.players==2 && r.backgroundCandidates==1 && r.activeCandidates==1);
    assert(r.tempoScale==256 && r.tempoTicks==150 && r.sequenceClock==121);
    put(a+4, 0x80000000u);
    assert(musicClockInspect(readWord,NULL,&r) && r.activeCandidates==0 && r.tempoScale==0);
    put(a+4, 1); put(b+8, 10);
    assert(musicClockInspect(readWord,NULL,&r) && r.backgroundCandidates==2 && r.tempoScale==0);
    put(b+8, 2); put(b+0x3c,a);
    assert(!musicClockInspect(readWord,NULL,&r) && r.players==0);
    put(b+0x3c,0); put(b+0x2c,0xffffffff);
    assert(!musicClockInspect(readWord,NULL,&r));
    put(b+0x2c,0x03002000); put(sound,0);
    assert(!musicClockInspect(readWord,NULL,&r));
    const double rates[] = {1,1.5,2,2.5,3,3.5,4,5};
    for (size_t i=0;i<sizeof rates/sizeof *rates;++i) {
        MusicClockCompensation t;
        assert(musicClockTarget(rates[i],&t));
        assert(fabs(t.tempoFactor*rates[i]-1)<1e-12);
        assert(fabs(pow(2,t.pitchSemitones/12)*rates[i]-1)<1e-12);
    }
    MusicClockCompensation t;
    assert(!musicClockTarget(0,&t) && !musicClockTarget(NAN,&t) && !musicClockTarget(6,&t));
    puts("Read-only player detection and reciprocal clock calculations passed");
    return 0;
}
