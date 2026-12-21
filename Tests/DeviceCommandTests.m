#import "../Engine/Device/DeviceCommand.h"
#include <assert.h>

int main(void){ @autoreleasepool {
    MirrorDeviceCommand *client=[[MirrorDeviceCommand alloc] initWithIdentifier:NSUUID.UUID.UUIDString];
    NSString *failure=nil;
    NSData *oversized=[NSMutableData dataWithLength:MirrorDevicePayloadLimit+1];
    assert(![client clipboard:@[] input:oversized failure:&failure]);
    assert([failure containsString:@"2 MiB"]);
    [client cancel];
    [client cancel];
    failure=nil;
    assert(![client control:@[] failure:&failure]);
    assert([failure containsString:@"stopped"]);
    failure=nil;
    assert(![client clipboard:@[] input:[NSData data] failure:&failure]);
    assert([failure containsString:@"stopped"]);
    puts("控制命令取消、重复取消及剪贴板大小限制通过，未向设备发送请求");
}}
