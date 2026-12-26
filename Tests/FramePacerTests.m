#include "../Engine/Media/FramePacer.h"
#include <assert.h>
#include <stdio.h>

static const double step=1./60;
typedef struct { int shown,stalls; double longest; } Results;

// Feed a 60 Hz source into a 60 Hz display. The link occasionally stops
// delivering for 66 ms, then releases all delayed frames in timestamp order.
static Results replay(CMSampleBufferRef sample,bool adaptive){
    MirrorFramePacer p={.adaptive=adaptive};
    Results r={0};
    uint64_t replaced=0;
    int index=0,total=1200;
    double previous=-1,arrival=-1;
    for(int tick=0;tick<total+10;tick++){
        double now=tick*step+.006;
        while(index<total){
            double pts=index*step;
            double phase=fmod(pts+.115,.524288);
            double t=fmax(arrival+.0004,pts+fmax(0,.066-phase));
            if(t>now) break;
            replaced+=mirrorQueueFrame(&p,sample,t,step);
            assert(p.count<=MirrorFrameSlots && p.frames[p.count-1].due<=t+.050001);
            arrival=t;
            index++;
        }
        MirrorPendingFrame frame=mirrorTakeFrame(&p,now+(adaptive?.004:0),&replaced);
        if(!frame.sample) continue;
        assert(frame.arrival<=now && now-frame.arrival<.067);
        if(previous>=0){
            r.longest=fmax(r.longest,now-previous);
            if(now-previous>.040) r.stalls++;
        }
        previous=now;
        r.shown++;
        CFRelease(frame.sample);
    }
    assert(index==total && !p.count && replaced+r.shown==(uint64_t)total);
    return r;
}

int main(void){
    CVPixelBufferRef image=NULL;
    CMVideoFormatDescriptionRef format=NULL;
    CMSampleBufferRef sample=NULL;
    CMSampleTimingInfo timing={CMTimeMake(1,60),kCMTimeZero,kCMTimeInvalid};
    assert(!CVPixelBufferCreate(NULL,16,16,kCVPixelFormatType_32BGRA,NULL,&image));
    assert(!CMVideoFormatDescriptionCreateForImageBuffer(NULL,image,&format));
    assert(!CMSampleBufferCreateReadyWithImageBuffer(NULL,image,format,&timing,&sample));
    CFIndex references=CFGetRetainCount(sample);

    MirrorFramePacer p={.adaptive=true};
    uint64_t replaced=0;
    double now=1;
    for(int hz=15;hz<=60;hz+=15){
        for(int i=0;i<60;i++){
            now+=1./hz;
            assert(mirrorFrameDeadline(&p,now,1./hz)==now && p.reserve==0);
        }
    }
    double t=now+.082;
    assert(mirrorFrameDeadline(&p,t,step)<=t && p.reserve==3);
    for(int i=0;i<200;i++) mirrorFrameDeadline(&p,t+=step,step);
    assert(!p.reserve);
    mirrorFrameDeadline(&p,t+=.035,step);
    assert(p.reserve==1);
    mirrorFrameDeadline(&p,t+=.048,step);
    assert(p.reserve==2);
    t+=.34;
    assert(mirrorFrameDeadline(&p,t,step)==t && !p.reserve);
    assert(mirrorFrameDeadline(&p,t,NAN)==t && !p.reserve);

    // Bounded ownership, switching routes while full, and an idle last frame.
    mirrorQueueFrame(&p,sample,t,step);
    t+=.083;
    for(int i=0;i<12;i++) replaced+=mirrorQueueFrame(&p,sample,t+=step,step);
    assert(p.count==MirrorFrameSlots && replaced+p.count==13);
    assert(mirrorResetPacer(&p,false,true)==MirrorFrameSlots-1);
    assert(p.count==1 && !p.reserve && !p.adaptive);
    MirrorPendingFrame last=mirrorTakeFrame(&p,t,&replaced);
    assert(last.sample && last.arrival==t && !p.count);
    CFRelease(last.sample);
    for(int i=0;i<15;i++){
        mirrorQueueFrame(&p,sample,t+=.081,step);
        assert(p.count==1 && p.frames[0].due==t && p.reserve==0);
    }
    assert(mirrorResetPacer(&p,true,false)==1);
    mirrorQueueFrame(&p,sample,t,step);
    mirrorQueueFrame(&p,sample,t+=.074,step);
    for(int i=0;i<3;i++) mirrorQueueFrame(&p,sample,t+=.001,step);
    MirrorPendingFrame first=mirrorTakeFrame(&p,t,&replaced);
    assert(first.sample && p.count);
    CFRelease(first.sample);
    assert(!mirrorTakeFrame(&p,t,&replaced).sample);
    last=mirrorTakeFrame(&p,t+.051,&replaced);
    assert(last.sample && last.arrival==t && !p.count);
    CFRelease(last.sample);
    Results raw=replay(sample,false), paced=replay(sample,true);
    printf("Simulated 60 Hz, 20 s: presented %d -> %d, gaps >40 ms %d -> %d, max %.1f -> %.1f ms\n",
           raw.shown,paced.shown,raw.stalls,paced.stalls,raw.longest*1000,paced.longest*1000);
    assert(paced.shown>raw.shown && paced.stalls<raw.stalls/4);
    assert(CFGetRetainCount(sample)==references);
    CFRelease(sample);
    CFRelease(format);
    CFRelease(image);
}
