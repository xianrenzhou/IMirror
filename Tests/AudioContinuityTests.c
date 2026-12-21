#include "../Engine/Media/AudioContinuity.h"
#include <assert.h>
#include <stdio.h>
#include <limits.h>

static void testBurst(bool wireless){
    AudioContinuity a=mirrorAudioPlan(wireless);
    unsigned oldCapacity=wireless?28:12;
    unsigned burst=wireless?14:6,normal=a.target-2;
    assert(normal+burst>oldCapacity && normal+burst<=a.capacity);
    assert(a.prefill<=a.target && a.capacity<=AudioSlotCount);
    int16_t in[960],out[960];
    for(int i=0;i<480;i++){
        in[i*2]=16000-i*31;
        in[i*2+1]=-in[i*2];
    }
    assert(mirrorWritePCM(&a,out,in,0)==480);
    assert(out[0]==0 && out[1]==0 && out[288]==in[288]);
    for(int i=0;i<500;i++){
        assert(mirrorWritePCM(&a,out,in,normal)==480);
        assert(!memcmp(in,out,PCMBytes));
    }
    for(unsigned i=0;i<burst;i++) assert(mirrorWritePCM(&a,out,in,normal+i)==480);
    unsigned queuedFrames=(normal+burst)*480,shortened=0;
    for(int i=0;i<3000;i++){
        unsigned count=mirrorWritePCM(&a,out,in,queuedFrames/480);
        assert(count>=476 && count<=480);
        if(count<480) shortened++;
        assert(out[0]==in[0] && out[2*count-2]==in[958]);
        for(unsigned j=0;j<count;j++) assert(out[j*2]==-out[j*2+1]);
        queuedFrames-=480-count;
    }
    assert(shortened && queuedFrames/480<=a.target+2 && queuedFrames/480>=a.target);
    assert(mirrorWritePCM(&a,out,in,normal)==480);
    int16_t last[2]={out[958],out[959]};
    for(int i=0;i<480;i++){ in[2*i]=INT16_MIN; in[2*i+1]=INT16_MAX; }
    a.discontinuity=true;
    assert(mirrorWritePCM(&a,out,in,normal)==480);
    assert(out[0]==last[0] && out[1]==last[1]);
    for(int i=1;i<=144;i++){
        int l=out[2*i]-out[2*i-2],r=out[2*i+1]-out[2*i-1];
        assert(l>=-460 && l<=0 && r<=460 && r>=0);
    }
    assert(!memcmp(in+288,out+288,PCMBytes-576));
    assert(mirrorWritePCM(&a,out,in,0)==480 && !out[0] && !out[1]);
    for(int i=0;i<250;i++){
        for(int j=0;j<960;j++) in[j]=(j&2)?INT16_MAX:INT16_MIN;
        unsigned n=mirrorWritePCM(&a,out,in,a.capacity-1);
        assert(n>=476 && n<=480);
    }
}
int main(void){
    AudioContinuity active=mirrorAudioPlan(false);
    active.depth=8.5; active.last[0]=-550; active.last[1]=712; active.discontinuity=false;
    mirrorRetuneAudio(&active,true);
    assert(active.capacity==AudioSlotCount && active.prefill==12 && active.target==18);
    mirrorRetuneAudio(&active,false);
    assert(active.capacity==28 && active.prefill==6 && active.target==12);
    assert(active.depth==8.5 && active.last[0]==-550 && active.last[1]==712 && !active.discontinuity);
    testBurst(false); testBurst(true);
    puts("USB 和无线音频突发、稳定播放、积压恢复、极值和断音平滑测试通过");
}
