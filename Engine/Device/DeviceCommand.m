// CoreDevice command transport adapted from ipb 0.6.0. See LICENSE-ipb.
#import "DeviceCommand.h"
#include <signal.h>

static NSString *const deviceTool=@"/Library/Developer/PrivateFrameworks/CoreDevice.framework/Versions/A/Resources/bin/devicectl";

BOOL MirrorDeviceToolAvailable(void){
    return [NSFileManager.defaultManager isExecutableFileAtPath:deviceTool];
}

@implementation MirrorDeviceCommand {
    NSString *_identifier;
    NSTask *_active;
    BOOL _cancelled;
}
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if((self=[super init])) _identifier=[identifier copy];
    return self;
}
- (void)cancel {
    @synchronized(self){
        _cancelled=YES;
        if(_active.running) kill(_active.processIdentifier,SIGKILL);
    }
}
- (NSData *)run:(NSArray<NSString *> *)arguments input:(NSData *)input json:(BOOL)jsonOutput
        failure:(NSString **)failure {
    BOOL discovery=(_identifier==nil);
    if(input.length>MirrorDevicePayloadLimit){ *failure=@"clipboard text exceeds 2 MiB"; return nil; }
    NSTask *task=[NSTask new];
    NSMutableArray *args=[arguments mutableCopy];
    if(!discovery) [args addObjectsFromArray:@[@"--device",_identifier]];
    [args addObjectsFromArray:@[@"--timeout",discovery?@"7":@"5",@"--quiet"]];
    if(jsonOutput) [args addObjectsFromArray:@[@"--json-output",@"-"]];
    task.executableURL=[NSURL fileURLWithPath:deviceTool];
    task.arguments=args;
    NSMutableDictionary *env=[NSProcessInfo.processInfo.environment mutableCopy];
    [env removeObjectsForKeys:@[@"DEVELOPER_DIR",@"SDKROOT"]];
    task.environment=env;
    NSPipe *pipe=[NSPipe pipe]; task.standardOutput=pipe;
    task.standardError=discovery?NSFileHandle.fileHandleWithNullDevice:NSFileHandle.fileHandleWithStandardError;
    NSPipe *inPipe=input?[NSPipe pipe]:nil;
    task.standardInput=inPipe ?: [NSFileHandle fileHandleWithNullDevice];
    NSError *error=nil;
    @synchronized(self) {
        if(_cancelled || _active){ *failure=@"device control stopped"; return nil; }
        if (![task launchAndReturnError:&error]) { *failure=error.localizedDescription; return nil; }
        _active=task;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(discovery?8:6)*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @synchronized(self) { if(self->_active==task && task.running) kill(task.processIdentifier,SIGKILL); }
    });
    dispatch_group_t writes=dispatch_group_create();
    __block BOOL writeFailed=NO;
    if(inPipe) dispatch_group_async(writes,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @try { [inPipe.fileHandleForWriting writeData:input]; }
        @catch(NSException *exception) { writeFailed=YES; }
        @finally { [inPipe.fileHandleForWriting closeFile]; }
    });
    NSMutableData *data=[NSMutableData data]; BOOL oversized=NO;
    for(;;){
        NSData *chunk=[pipe.fileHandleForReading readDataOfLength:65536];
        if(!chunk.length) break;
        if(!discovery && data.length+chunk.length>MirrorDevicePayloadLimit){ oversized=YES; kill(task.processIdentifier,SIGKILL); break; }
        [data appendData:chunk];
    }
    [pipe.fileHandleForReading closeFile];
    [task waitUntilExit];
    BOOL writerTimedOut=dispatch_group_wait(writes,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC))!=0;
    @synchronized(self) { if(_active==task) _active=nil; }
    if(task.terminationStatus || oversized || writerTimedOut || writeFailed){
        *failure=[NSString stringWithFormat:@"devicectl %@ failed (exit %d)%@",arguments,task.terminationStatus,
            oversized?@": output exceeds 2 MiB":writerTimedOut || writeFailed?@": stdin transfer failed":@""];
        return nil;
    }
    return data;
}

- (NSData *)clipboard:(NSArray<NSString *> *)arguments input:(NSData *)input failure:(NSString **)failure {
    return [self run:arguments input:input json:NO failure:failure];
}
- (NSDictionary *)displayInfo:(NSString **)failure {
    return [self control:@[@"device",@"info",@"displays"] failure:failure];
}
- (NSDictionary *)control:(NSArray<NSString *> *)arguments failure:(NSString **)failure {
    NSData *data=[self run:arguments input:nil json:YES failure:failure];
    if(!data) return nil;
    NSError *error=nil;
    NSDictionary *json=[NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
    if(![json isKindOfClass:NSDictionary.class]) json=nil;
    NSDictionary *info=[json[@"info"] isKindOfClass:NSDictionary.class]?json[@"info"]:nil;
    if (![json isKindOfClass:NSDictionary.class] || json[@"error"] ||
        ![info[@"outcome"] isEqual:@"success"]) {
        *failure=[NSString stringWithFormat:@"devicectl %@ failed: %@",arguments,
                  json[@"error"] ?: error.localizedDescription ?: @"missing successful result"];
        return nil;
    }
    return [json[@"result"] isKindOfClass:NSDictionary.class] ? json[@"result"] : @{};
}
@end

NSData *MirrorQueryDevices(NSArray<NSString *> *arguments){
    NSString *failure=nil;
    return [[MirrorDeviceCommand new] run:arguments input:nil json:YES failure:&failure];
}

@implementation MirrorInitialDisplay
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if(!(self=[super init])) return nil;
    if(![[NSUUID alloc] initWithUUIDString:identifier]) return nil;
    _identifier=[identifier copy];
    NSString *error=nil;
    _metadata=[[[MirrorDeviceCommand alloc] initWithIdentifier:_identifier] displayInfo:&error];
    return _metadata ? self : nil;
}
@end
