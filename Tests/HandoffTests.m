#import "../Engine/Connection/Handoff.h"
#include <assert.h>
int main(void){
    MirrorRouteState route={.transport=MirrorTransportWired,.mbps=60};
    MirrorLinkChange link=mirrorChangeLink(&route,MirrorTransportNetwork,YES,NO,10);
    assert(link.keepStream && link.graceSeconds==4.5 && route.observeUntil==14.5 && route.mbps==60);
    assert(mirrorObserveLink(&route,10,1,0)==MirrorKeepInput);
    assert(mirrorObserveLink(&route,10,9.75,9)==MirrorKeepInput);
    assert(mirrorObserveLink(&route,10.1,9.75,9)==MirrorPauseInput);
    assert(mirrorObserveLink(&route,10.3,9.75,9)==MirrorKeepInput);
    assert(mirrorObserveLink(&route,10.4,9.75,10.3)==MirrorResumeInput);
    assert(mirrorObserveLink(&route,11,10,10)==MirrorPauseInput);
    assert(mirrorObserveLink(&route,14.5,10,10)==MirrorResumeInput && !route.observeUntil);
    assert(mirrorChangeLink(&route,MirrorTransportWired,YES,NO,15).keepStream);
    assert(!mirrorSelectRate(&route,60,60) && !mirrorSelectRate(&route,7,60));
    assert(mirrorSelectRate(&route,6,60) && route.pending && route.requestedMbps==6);
    assert(!mirrorChangeLink(&route,MirrorTransportNetwork,YES,NO,16).keepStream);
    assert(!mirrorSelectRate(&route,40,60) && route.requestedMbps==6);
    route=(MirrorRouteState){0};
    assert(!mirrorChangeLink(&route,MirrorTransportWired,YES,YES,1).keepStream && route.pending);
    route=(MirrorRouteState){0};
    assert(!mirrorChangeLink(&route,MirrorTransportNetwork,NO,NO,1).keepStream && route.pending);
    puts("Transport migration, stale clocks, pause edges and explicit rate priority passed");
}
