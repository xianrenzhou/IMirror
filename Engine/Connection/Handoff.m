#import "Handoff.h"
#import "../Media/QualityPolicy.h"

MirrorLinkChange mirrorChangeLink(MirrorRouteState *route,MirrorTransport next,
                                  BOOL sameTunnel,BOOL direct,double now){
    // Device media can migrate on the same tunnel. A direct AirPlay stream
    // cannot migrate to the USB media service, even if its control path can.
    route->transport=next;
    if((direct && next==MirrorTransportWired) || mirrorNeedsNewStream(next,sameTunnel))
        route->pending=YES;
    if(route->pending) return (MirrorLinkChange){0};
    const double grace=4.5;
    route->observeUntil=now+grace;
    return (MirrorLinkChange){.keepStream=YES,.graceSeconds=grace};
}

MirrorInputTransition mirrorObserveLink(MirrorRouteState *route,double now,double video,double audio){
    if(!route->observeUntil) return MirrorKeepInput;
    if(now>=route->observeUntil) route->observeUntil=0;
    // Static video alone is not evidence of a stall. Both clocks must have
    // started and both must be stale before we suspend new gestures.
    BOOL pause=route->observeUntil && video>0 && audio>0 && now-MAX(video,audio)>.25;
    if(pause==route->inputPaused) return MirrorKeepInput;
    route->inputPaused=pause;
    return pause ? MirrorPauseInput : MirrorResumeInput;
}

BOOL mirrorSelectRate(MirrorRouteState *route,int32_t rate,int32_t current){
    if(route->pending || !mirrorVideoRateSupported(rate) || rate==current) return NO;
    route->requestedMbps=rate;
    route->pending=YES;
    return YES;
}
