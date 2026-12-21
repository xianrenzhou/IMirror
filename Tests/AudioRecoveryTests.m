// Exercise the actual macOS AudioQueue, always with silent PCM. No device
// connection, recording, or change to the system volume is involved.
#include "../Engine/Media/AudioPlayer.m"
#include <assert.h>
#include <stdio.h>

static const int16_t silence[FramesPerPacket*2]={0};

static void waitForDrain(void){
    double deadline=nowSec()+3;
    while(atomic_load(&audio.played)<audio.submitted && nowSec()<deadline) usleep(2000);
    assert(atomic_load(&audio.played)==audio.submitted);
    assert(!atomic_load(&audio.failed));
}

int main(int argc,char **argv){@autoreleasepool{
    bool wireless=argc>1;
    assert(mirrorAudioPrepare(socket(AF_INET6,SOCK_DGRAM,0),"::1",wireless,0));
    unsigned needed=wireless?12:6;
    for(unsigned cycle=0;cycle<3;cycle++){
        uint64_t base=audio.submitted;
        for(unsigned i=1;i<needed;i++){
            queueAudio(silence,false);
            assert(!audio.started && audio.submitted==base+i);
        }
        usleep(40000);
        assert(atomic_load(&audio.played)==base);
        assert(audio.empty==cycle);
        queueAudio(silence,false);
        assert(audio.started && audio.resumed==cycle);
        Float32 gain=-1;
        assert(!AudioQueueGetParameter(audio.output,kAudioQueueParam_Volume,&gain));
        assert(gain==0);
        waitForDrain();
    }
    assert(!atomic_load(&audio.dropped) && !atomic_load(&audio.signalPlayed));
    mirrorAudioStop();
    printf("%s 静音播放、连续两次队列耗尽、重新缓冲和音量保持通过\n",wireless?"Wi-Fi":"USB");
}}
