#import "DirectStream.h"
#import "../Media/AudioPlayer.h"
#include <stdatomic.h>
#include <signal.h>
#include <unistd.h>

@implementation IMDirectStream {
    NSString *_family,*_deviceName;
    IMDirectIdentity *_identity;
    NSPipe *_lifeline;
    NSTask *_task;
    IMDirectDecoder *_decoder;
    dispatch_group_t _reader;
    atomic_bool _stopping;
    atomic_uint_fast64_t _bytes;
}
+ (NSURL *)executable {
    return [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/DirectReceiver"];
}
+ (BOOL)installed { return [NSFileManager.defaultManager isExecutableFileAtPath:self.executable.path]; }
- (instancetype)initWithFamily:(NSString *)family name:(NSString *)name identifier:(NSString *)identifier frame:(MirrorFrameHandler)frame {
    if((self=[super init])){
        _family=[family copy]; _deviceName=[name copy];
        _identity=[IMDirectIdentity forDevice:identifier];
        _receiverName=_identity.label ?: @"IMirror";
        _decoder=[[IMDirectDecoder alloc] initWithFrames:frame];
        _reader=dispatch_group_create();
    }
    return self;
}
- (uint64_t)bytes { return atomic_load(&_bytes); }

static BOOL readAll(int fd,void *dest,size_t count){
    while(count){
        ssize_t n=read(fd,dest,count);
        if(n<0 && errno==EINTR) continue;
        if(n<=0) return NO;
        count-=n;dest=(char *)dest+n;
    }
    return YES;
}
- (void)notify:(IMDirectEvent)event text:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(),^{
        if(!atomic_load(&self->_stopping) && self.event) self.event(event,text);
    });
}
- (void)readFrom:(int)fd {
    BOOL admitted=NO,connected=NO;
    NSData *registration=nil;
    unsigned char header[8];
    while(!atomic_load(&_stopping) && readAll(fd,header,8)){
        @autoreleasepool {
            uint32_t size=0;
            memcpy(&size,header+4,sizeof size);size=CFSwapInt32BigToHost(size);
            unsigned type=header[0],value=header[1];
            if(size>(type=='V'?16*1024*1024:65536) || header[2] || header[3]) break;
            NSMutableData *data=[NSMutableData dataWithLength:size];
            if(!readAll(fd,data.mutableBytes,size) || atomic_load(&_stopping)) break;
            if(type=='R' && !connected){
                [self notify:IMDirectReady text:nil];
            }else if(type=='P' && size==4 && !connected){
                NSString *code=[[NSString alloc] initWithData:data encoding:NSASCIIStringEncoding];
                if(code && [code rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound)
                    [self notify:IMDirectPIN text:code];
                memset(data.mutableBytes,0,size);
            }else if(type=='N' && size<=512){
                NSString *name=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                // The PIN is the user's confirmation. Also reject an accidental
                // connection from another device before enabling any mirroring.
                if(!name.length || ![name isEqualToString:_deviceName]){
                    [self notify:IMDirectWrongDevice text:nil];return;
                }
                admitted=YES;
            }else if(type=='K' && admitted && !connected && size && size<=128){
                // The helper only reports a successful UxPlay registration.
                // Commit once the same peer has opened the scoped video link.
                registration=data;
            }else if(type=='D' && value==1 && admitted && !connected){
                connected=YES;
                if(registration && ![_identity rememberClient:registration])
                    NSLog(@"IMirror could not save AirPlay client registration");
                registration=nil;
                [self notify:IMDirectVideo text:nil];
            }else if(type=='A' && connected){
                mirrorAudioDirectPacket(value,data);
            }else if(type=='V' && connected && (value==1 || value==2)){
                atomic_fetch_add(&_bytes,size);
                if(![_decoder decode:data hevc:value==2]) break;
            }else if(type=='E'){
                [self notify:value==3?IMDirectWrongDevice:value==1?IMDirectEnded:IMDirectFailed text:nil];
                return;
            }else break;
        }
    }
    [self notify:IMDirectFailed text:nil];
}
- (void)start {
    if(![_identity prepare]){ [self notify:IMDirectFailed text:nil];return; }
    _task=[NSTask new];
    _task.currentDirectoryURL=_identity.directory;
    _task.executableURL=IMDirectStream.executable;
    _task.arguments=@[_receiverName,_family];
    _task.environment=@{@"PATH":@"/usr/bin:/bin"};
    _lifeline=[NSPipe pipe]; _task.standardInput=_lifeline;
    NSPipe *output=[NSPipe pipe]; _task.standardOutput=output;
    _task.standardError=NSFileHandle.fileHandleWithNullDevice;
    if(![_task launchAndReturnError:nil]){[self notify:IMDirectFailed text:nil];return;}
    dispatch_group_async(_reader,dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE,0),^{
        @autoreleasepool{
            [self readFrom:output.fileHandleForReading.fileDescriptor];
            [output.fileHandleForReading closeFile];
            [self->_decoder close];
        }
    });
}
- (void)stop {
    if(atomic_exchange(&_stopping,true)) return;
    self.event=nil;
    [_lifeline.fileHandleForWriting closeFile];
    if(dispatch_group_wait(_reader,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC)) && _task.running)
        [_task terminate];
    if(dispatch_group_wait(_reader,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC)) && _task.running)
        kill(_task.processIdentifier,SIGKILL);
    dispatch_group_wait(_reader,DISPATCH_TIME_FOREVER);
    if(_task.running) [_task waitUntilExit];
}
@end
