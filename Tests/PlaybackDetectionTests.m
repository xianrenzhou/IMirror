#include "../Engine/AirPlay/PlaybackDetection.h"
#include <assert.h>
#include <stdio.h>

static const CGSize tablet={2266,1488},screen={2194,1440},video={2560,1440};

static void recordedTransitions(void){
    // Relative times from a single iPad AirPlay session. Simulate 30 Hz
    // between format reports, including a 19 ms initial screen frame.
    const double changes[]={0,.019,35.820,41.797,46.967,61.609};
    IMPlaybackDetection d={0};
    unsigned starts=0,stops=0;
    uint64_t counter=0;
    for(unsigned i=0;i<sizeof changes/sizeof *changes;i++){
        double end=i+1<sizeof changes/sizeof *changes?changes[i+1]:64;
        bool external=i%2==1;
        for(double now=changes[i];now<end;now+=1./30){
            bool was=d.active;
            IMPlaybackUpdate(&d,tablet,external?video:screen,++counter,now);
            starts+=!was && d.active;
            stops+=was && !d.active;
            if(now-changes[i]>.25) assert(d.active==external);
        }
    }
    assert(starts==3 && stops==2 && d.active);
}

int main(void){
    recordedTransitions();
    // Rotation, padding, and encoder scaling preserve the device aspect.
    assert(IMPlaybackClassify(tablet,screen)==IMPlaybackScreen);
    assert(IMPlaybackClassify(tablet,CGSizeMake(1440,2194))==IMPlaybackScreen);
    assert(IMPlaybackClassify(tablet,CGSizeMake(1504,2272))==IMPlaybackScreen);
    assert(IMPlaybackClassify(tablet,CGSizeMake(1440,2560))==IMPlaybackUnknown);
    assert(IMPlaybackClassify(CGSizeMake(750,1334),video)==IMPlaybackScreen);
    assert(IMPlaybackClassify(CGSizeMake(1170,2532),CGSizeMake(1920,1088))==IMPlaybackWide);
    assert(IMPlaybackClassify(tablet,CGSizeMake(1280,720))==IMPlaybackWide);
    assert(IMPlaybackClassify(tablet,CGSizeMake(1920,804))==IMPlaybackUnknown);
    assert(IMPlaybackClassify(CGSizeZero,video)==IMPlaybackUnknown);
    assert(IMPlaybackClassify(tablet,CGSizeMake(NAN,1440))==IMPlaybackUnknown);

    IMPlaybackDetection d={0};
    IMPlaybackUpdate(&d,tablet,video,0,0);
    assert(!d.active);
    IMPlaybackUpdate(&d,tablet,video,1,1);
    assert(!d.active);
    IMPlaybackUpdate(&d,tablet,video,20,1.09);
    assert(!d.active);
    IMPlaybackUpdate(&d,tablet,screen,21,1.1);
    IMPlaybackUpdate(&d,tablet,screen,22,1.3);
    assert(!d.active);

    // Repeated ticks cannot satisfy the frame threshold. The bounded
    // fallback covers a paused first frame, and a static return frame.
    IMPlaybackUpdate(&d,tablet,video,23,2);
    IMPlaybackUpdate(&d,tablet,video,23,2.75);
    assert(!d.active);
    IMPlaybackUpdate(&d,tablet,video,23,2.9);
    assert(d.active);
    IMPlaybackUpdate(&d,tablet,screen,24,3);
    IMPlaybackUpdate(&d,tablet,video,25,3.1);
    assert(d.active);
    IMPlaybackUpdate(&d,tablet,screen,26,4);
    IMPlaybackUpdate(&d,tablet,screen,26,4.5);
    assert(!d.active);

    // A bitrate change must not repeat the notice. A sustained change
    // to another aspect resets detection for the next video.
    IMPlaybackUpdate(&d,tablet,video,27,5);
    IMPlaybackUpdate(&d,tablet,CGSizeMake(1280,720),29,5.25);
    assert(d.active);
    IMPlaybackUpdate(&d,tablet,CGSizeMake(1000,1000),31,5.26);
    assert(d.active);
    IMPlaybackUpdate(&d,tablet,CGSizeMake(1000,1000),31,6.1);
    assert(!d.active);
    puts("AirPlay playback detection: format changes, rotation, static frames and brief resizes passed");
}
