#include "MusicClockAdjust.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static uint8_t ram[0x8000];
static const uint32_t base=0x03000000, sound=0x03000100;
static uint32_t p(unsigned i){return 0x03000200+i*0x40;}
static uint32_t t(unsigned i){return 0x03001000+i*0x500;}
static unsigned writes;
static uint32_t readWord(void *c,uint32_t a){
    (void)c; assert(a>=base && a<=base+sizeof(ram)-4 && !(a&3));
    unsigned o=a-base;
    return (uint32_t)ram[o]|((uint32_t)ram[o+1]<<8)|((uint32_t)ram[o+2]<<16)|((uint32_t)ram[o+3]<<24);
}
static void put(uint32_t a,uint32_t v){
    assert(a>=base && a<=base+sizeof(ram)-4 && !(a&3));
    for(unsigned i=0;i<4;++i)ram[a-base+i]=(uint8_t)(v>>(i*8));
}
static void wb(void *c,uint32_t a,uint8_t v){
    (void)c;assert(a>=base && a<base+sizeof(ram));ram[a-base]=v;++writes;
}
static void wh(void *c,uint32_t a,uint16_t v){
    wb(c,a,(uint8_t)v);wb(c,a+1,(uint8_t)(v>>8));
}
static MusicClockIO io={NULL,readWord,wb,wh};
static void setup(void){
    memset(ram,0,sizeof(ram));put(base+0x7ff0,sound);put(sound,0x68736d53);put(sound+0x24,p(0));
    const unsigned counts[]={2,2,1,9,3,10};
    for(unsigned i=0;i<6;++i){
        put(p(i),0x08001000+i*4);put(p(i)+4,1);put(p(i)+8,counts[i]);
        put(p(i)+0x0c,42);put(p(i)+0x1c,(256u<<16)|150);put(p(i)+0x20,150);
        put(p(i)+0x2c,t(i));put(p(i)+0x34,0x68736d53);put(p(i)+0x3c,i==5?0:p(i+1));
        wb(NULL,t(i),0x80);
        wb(NULL,t(i)+0x0b,1);wb(NULL,t(i)+0x0d,128);
    }
    writes=0;
}
int main(void){
    setup(); MusicClockReport r;
    assert(musicClockInspect(readWord,NULL,&r) && r.players==6 && r.backgroundCandidates==2 &&
           r.identified==1 && r.tempoScale==256 && r.tempoTicks==150);
    MusicClockFramePatch patch;
    uint8_t before[sizeof ram];memcpy(before,ram,sizeof ram);
    assert(musicClockBegin(io,2,&patch) && patch.player==p(5));
    assert(musicClockHalf(io,p(5)+0x1e)==128 && musicClockHalf(io,p(5)+0x20)==75);
    assert((int8_t)musicClockByte(io,t(5)+0x0b)==-11 && musicClockByte(io,t(5)+0x0d)==128);
    for(unsigned i=0;i<5;++i){
        assert(memcmp(ram+p(i)-base,before+p(i)-base,0x40)==0);
        assert(memcmp(ram+t(i)-base,before+t(i)-base,0x50)==0);
    }
    musicClockEnd(io,&patch);
    assert(musicClockHalf(io,p(5)+0x1e)==256 && musicClockHalf(io,p(5)+0x20)==150);
    assert(musicClockByte(io,t(5)+0x0b)==1 && musicClockByte(io,t(5)+0x0d)==128);
    setup();assert(musicClockBegin(io,5,&patch));wh(NULL,p(5)+0x1c,180);
    musicClockEnd(io,&patch);assert(musicClockHalf(io,p(5)+0x20)==180);
    setup();assert(musicClockBegin(io,3,&patch));
    put(p(5),0x08002000);wh(NULL,p(5)+0x1e,256);wh(NULL,p(5)+0x20,150);
    wb(NULL,t(5)+0x0b,0);wb(NULL,t(5)+0x0d,0);writes=0;
    musicClockEnd(io,&patch); assert(writes==0);
    setup();put(p(3)+8,10);assert(!musicClockBegin(io,5,&patch) && writes==0);
    setup();put(p(5)+4,0x80000000);assert(!musicClockBegin(io,5,&patch) && writes==0);
    setup();assert(!musicClockBegin(io,1,&patch) && writes==0);
    const double speeds[]={1.5,2,2.5,3,3.5,4,5};
    for(unsigned i=0;i<7;++i){setup();assert(musicClockBegin(io,speeds[i],&patch));musicClockEnd(io,&patch);
        assert(musicClockHalf(io,p(5)+0x1e)==256 && musicClockByte(io,t(5)+0x0b)==1);}
    puts("BGM-only compensation and restoration tests passed");
}
