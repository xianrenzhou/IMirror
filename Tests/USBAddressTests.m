#import "../Engine/Connection/USBAddress.m"
#include <assert.h>
static NSData *endpoint(uint32_t ip){
    struct sockaddr_in a={.sin_family=AF_INET,.sin_len=sizeof a};
    a.sin_addr.s_addr=htonl(ip);
    return [NSData dataWithBytes:&a length:sizeof a];
}
int main(void){
    @autoreleasepool {
        NSArray *wifi=@[@0,@[@12,@"en0"]];
        NSArray *other=@[@0,@[@9,@"en1"]];
        NSArray *correct=@[@1,@[endpoint(0xc0a80232),endpoint(0x0a000009),@12]];
        NSArray *wrong=@[@1,@[endpoint(0x0a000005),endpoint(0xc0a80232),@9]];
        for(int i=0;i<2;i++){
            PadWiFiSample *sample=[PadWiFiSample new];
            for(id invalid in @[@1,@[],@[@0,@[]],@[@1,@[[NSData data],@1,@12]],@[@1,@[@"bad",@1,@12]],other,wrong])
                assert([sample accept:invalid]==0);
            assert([sample accept:i?correct:wifi]==0);
            assert([sample accept:i?wifi:correct]==0xc0a80232);
            assert([sample accept:nil]==0xc0a80232);
        }
        puts("USB 地址提取通过，已覆盖事件顺序、无效数据和其他接口");
    }
}
