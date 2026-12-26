#import "MediaSource.h"
#import "AudioPlayer.h"
#import "../AirPlay/DirectStream.h"

void mirrorSourceSelect(MirrorMediaSource *source,MirrorTransport transport,BOOL preferDirect,
                        NSString *family,NSString *name,NSString *identifier,MirrorFrameHandler frame){
    source->socket=-1;
    if(transport==MirrorTransportNetwork && preferDirect && IMDirectStream.installed)
        source->direct=[[IMDirectStream alloc] initWithFamily:family name:name identifier:identifier frame:frame];
}

int mirrorSourceOpen(MirrorMediaSource *source,MediaConfiguration options,
                     MirrorFrameHandler frame,MirrorStreamError error){
    if(source->direct){
        // The receiver starts only after the window can present its PIN panel.
        if(!mirrorAudioPrepareDirect(options.volume)) NSLog(@"IMirror direct audio output unavailable");
        return 0;
    }
    int result=mirrorMediaOpen(options,frame,error);
    // A partially negotiated HD stream may still qualify for a fallback.
    source->desktop=mirrorDesktopProfile();
    source->negotiatedMbps=mirrorNegotiatedMbps();
    source->socket=mirrorVideoSocket();
    return result;
}

void mirrorSourceClose(MirrorMediaSource *source){
    if(source->direct){
        // Join the receiver before releasing its audio sink.
        [source->direct stop];
        mirrorAudioStop();
    }else mirrorMediaClose();
    source->socket=-1;
}

uint64_t mirrorSourceBytes(const MirrorMediaSource *source){ return source->direct.bytes; }
