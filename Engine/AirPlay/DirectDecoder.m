#import "DirectDecoder.h"
#import <VideoToolbox/VideoToolbox.h>
#import "../Session/Clock.h"

@implementation IMDirectDecoder {
    VTDecompressionSessionRef _session;
    CMVideoFormatDescriptionRef _format;
    MirrorFrameHandler _frame;
    NSData *_parameters[3];
    BOOL _hevc;
    unsigned _failures;
}
- (instancetype)initWithFrames:(MirrorFrameHandler)frame {
    if((self=[super init])) _frame=frame;
    return self;
}

- (void)close {
    if(_session){
        VTDecompressionSessionWaitForAsynchronousFrames(_session);
        VTDecompressionSessionInvalidate(_session);
        CFRelease(_session);
        _session=NULL;
    }
    if(_format){CFRelease(_format);_format=NULL;}
}
- (void)dealloc { [self close]; }

- (BOOL)configure {
    NSUInteger count=_hevc?3:2;
    const uint8_t *sets[3]; size_t lengths[3];
    for(unsigned i=0;i<count;i++){
        if(!_parameters[i]) return NO;
        sets[i]=_parameters[i].bytes; lengths[i]=_parameters[i].length;
    }
    CMVideoFormatDescriptionRef fmt=NULL;
    OSStatus err=_hevc?CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL,count,sets,lengths,4,NULL,&fmt):
        CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL,count,sets,lengths,4,&fmt);
    if(err || !fmt) return NO;
    CMVideoDimensions dims=CMVideoFormatDescriptionGetDimensions(fmt);
    if(dims.width<1 || dims.height<1 || dims.width>8192 || dims.height>8192 ||
       (int64_t)dims.width*dims.height>16000000){CFRelease(fmt);return NO;}
    if(_session && CMFormatDescriptionEqual(_format,fmt)){CFRelease(fmt);return YES;}
    [self close]; _format=fmt;
    NSDictionary *attrs=@{(id)kCVPixelBufferIOSurfacePropertiesKey:@{},
        (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)};
    err=VTDecompressionSessionCreate(NULL,fmt,NULL,(__bridge CFDictionaryRef)attrs,NULL,&_session);
    if(err) return NO;
    VTSessionSetProperty(_session,kVTDecompressionPropertyKey_RealTime,kCFBooleanTrue);
    NSLog(@"IMirror direct codec=%@ size=%dx%d",_hevc?@"HEVC":@"AVC",dims.width,dims.height);
    return YES;
}

static void decodedImage(MirrorFrameHandler frame,CVImageBufferRef image) {
    CMVideoFormatDescriptionRef format=NULL;
    if(!image || CMVideoFormatDescriptionCreateForImageBuffer(NULL,image,&format)) return;
    CMSampleTimingInfo timing={kCMTimeInvalid,CMTimeMakeWithSeconds(nowSec(),1000000),kCMTimeInvalid};
    CMSampleBufferRef sample=NULL;
    if(!CMSampleBufferCreateReadyWithImageBuffer(NULL,image,format,&timing,&sample)){
        frame(sample);
        CFRelease(sample);
    }
    CFRelease(format);
}

static size_t startCode(const uint8_t *p,size_t n,size_t i){
    for(;i+3<=n;i++) if(!p[i] && !p[i+1] && p[i+2]==1) return i;
    return n;
}

- (BOOL)decode:(NSData *)unit hevc:(BOOL)hevc {
    const uint8_t *bytes=unit.bytes;
    size_t n=unit.length;
    if(n<5 || n>16*1024*1024) return NO;
    if(_hevc!=hevc){
        [self close]; _hevc=hevc;
        for(int i=0;i<3;i++) _parameters[i]=nil;
    }
    NSMutableData *out=[NSMutableData dataWithCapacity:n];
    BOOL changed=NO,hasPicture=NO;
    size_t pos=startCode(bytes,n,0);
    if(pos>1) return NO;
    unsigned units=0;
    while(pos<n) {
        if(++units>1024) return NO;
        size_t from=pos+3;
        pos=startCode(bytes,n,from);
        size_t end=pos;
        while(end>from && !bytes[end-1]) end--;
        if(end-from<(hevc?2:1)) continue;
        int type=hevc?((bytes[from]>>1)&63):(bytes[from]&31);
        int index=hevc?type-32:type-7;
        if(index>=0 && index<(hevc?3:2)){
            if(end-from>65536)return NO;
            _parameters[index]=[NSData dataWithBytes:bytes+from length:end-from];
            changed=YES;
        }else{
            if(hevc?type<=31:(type>=1 && type<=5)) hasPicture=YES;
            uint32_t size=CFSwapInt32HostToBig((uint32_t)(end-from));
            [out appendBytes:&size length:4];
            [out appendBytes:bytes+from length:end-from];
        }
    }
    if(!hasPicture) return YES;
    if((changed || !_session) && ![self configure]) return NO;

    CMBlockBufferRef block=NULL;
    CMSampleBufferRef sample=NULL;
    size_t length=out.length;
    OSStatus err=CMBlockBufferCreateWithMemoryBlock(NULL,NULL,length,NULL,NULL,0,length,0,&block);
    if(!err) err=CMBlockBufferReplaceDataBytes(out.bytes,block,0,length);
    CMSampleTimingInfo timing={kCMTimeInvalid,CMTimeMakeWithSeconds(nowSec(),1000000),kCMTimeInvalid};
    if(!err) err=CMSampleBufferCreateReady(NULL,block,_format,1,1,&timing,1,&length,&sample);
    if(block) CFRelease(block);
    if(err) return NO;
    MirrorFrameHandler frame=_frame;
    __block OSStatus result=noErr;
    err=VTDecompressionSessionDecodeFrameWithOutputHandler(_session,sample,0,NULL,
        ^(OSStatus code,VTDecodeInfoFlags flags,CVImageBufferRef image,CMTime pts,CMTime duration){
            result=code;
            if(!code && image) decodedImage(frame,image);
        });
    CFRelease(sample);
    if(err || result){
        if(!_failures) NSLog(@"IMirror direct decode error %d",(int)(err?:result));
        return ++_failures<12;
    }
    _failures=0;
    return YES;
}
@end
