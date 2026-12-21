#import "../Engine/Media/AudioReports.h"
#include <assert.h>

static NSData *fixture(const uint8_t *bytes,size_t size) {
    uint8_t compressed[128];
    uLongf count=sizeof compressed;
    assert(!compress(compressed,&count,bytes,size));
    return [NSPropertyListSerialization dataWithPropertyList:@{
        @"avcMediaStreamNegotiatorMediaBlob":[NSData dataWithBytes:compressed length:count]
    } format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
}

int main(void){
    @autoreleasepool {
        uint8_t data[]={8,1,16,1,26,6,8,0xfe,0xff,0xff,0xff,0x0f};
        uint32_t receiver=0;
        assert(localAudioSource(fixture(data,sizeof data),&receiver) && ntohl(receiver)==0xfffffffe);
        for(size_t i=0;i<sizeof data;i++) assert(!localAudioSource(fixture(data,i),&receiver));
        data[11]=16;
        assert(!localAudioSource(fixture(data,sizeof data),&receiver));
        data[5]=0;
        assert(!localAudioSource(fixture(data,sizeof data),&receiver));
        uint32_t report[13];
        makeAudioReport(report,receiver,htonl(5),65538,htonl(444),32768);
        assert(ntohl(report[0])==0x81c90007 && report[1]==receiver && ntohl(report[2])==5);
        assert(ntohl(report[4])==65538 && ntohl(report[6])==444 && ntohl(report[7])==32768);
        assert(ntohl(report[8])==0x81ca0004 && report[9]==receiver && report[12]==0);
        puts("回报编号、变长字段、无效协商和 RTCP 复合包测试通过");
    }
}
