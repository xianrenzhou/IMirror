#include "../Engine/Media/AudioPackets.h"
#include "../Engine/Media/AudioPolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void){
    int16_t samples[960]={0};
    assert(!mirrorAudioHasSignal(samples,960));
    samples[0]=INT16_MIN;
    assert(!mirrorAudioHasSignal(samples,960));
    for(int i=1;i<9;i++) samples[i]=i%2?-90:90;
    assert(mirrorAudioHasSignal(samples,960));
    uint8_t data[64]={0x80,101,0xff,0xfe};
    AudioPacket packet;
    for(size_t i=0;i<=12;i++) assert(!parseAudioPacket(data,i,&packet));
    assert(parseAudioPacket(data,16,&packet));
    assert(packet.sequence==65534 && packet.length==4 && packet.payload==data+12);
    data[1]=200;
    assert(!parseAudioPacket(data,32,&packet)); // RTCP sender report
    data[1]=101|0x80;
    data[0]=0xb1; // extension, padding and one CSRC
    data[19]=1;
    data[31]=4;
    assert(parseAudioPacket(data,32,&packet) && packet.length==4 && packet.payload==data+24);
    data[31]=8;
    assert(!parseAudioPacket(data,32,&packet));
    data[31]=0;
    assert(!parseAudioPacket(data,32,&packet));
    data[18]=0xff;
    assert(!parseAudioPacket(data,32,&packet));
    for(unsigned i=0;i<=255;i++){
        data[0]=i;
        for(size_t n=0;n<=sizeof data;n++){
            if(parseAudioPacket(data,n,&packet))
                assert(packet.payload>=data+12 && packet.length>0 && packet.payload+packet.length<=data+n);
        }
    }
    puts("音频 RTP、RTCP 分离、扩展头、填充和截断测试通过");
}
