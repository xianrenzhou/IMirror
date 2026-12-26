#import "../Engine/AirPlay/DirectSession.h"
#include <assert.h>
int main(void){
    MirrorDirectSession session={0};
    CGSize tablet={2266,1488},wide={2560,1440};
    mirrorDirectBegin(&session,1);
    assert(!mirrorDirectAdvance(&session,180,NO,tablet,tablet,0));
    assert(mirrorDirectAdvance(&session,182,NO,tablet,tablet,0)==MirrorDirectTimeout);
    mirrorDirectSignal(&session,IMDirectPIN,200);
    assert(mirrorDirectAllowsKey(&session,201,39,YES));
    assert(!mirrorDirectAllowsKey(&session,201,40,YES));
    assert(!mirrorDirectAllowsKey(&session,201,41,NO));
    assert(mirrorDirectAllowsKey(&session,201,42,NO));
    assert(!mirrorDirectAllowsKey(&session,261,39,NO));
    assert(mirrorDirectAdvance(&session,261,NO,tablet,tablet,0)==MirrorDirectClearPIN);
    mirrorDirectSignal(&session,IMDirectVideo,271);
    assert(!mirrorDirectAllowsKey(&session,272,30,YES));
    assert(mirrorDirectAdvance(&session,272,YES,tablet,tablet,1)==MirrorDirectConnected);
    assert(!mirrorDirectAdvance(&session,273,YES,tablet,wide,2));
    assert(mirrorDirectAdvance(&session,274,YES,tablet,wide,3)==MirrorDirectShowHint);
    assert(!mirrorDirectAdvance(&session,275,YES,tablet,wide,4));
    assert(!mirrorDirectAdvance(&session,276,YES,tablet,tablet,5));
    assert(mirrorDirectAdvance(&session,277,YES,tablet,tablet,6)==(MirrorDirectHideHint|MirrorDirectSample));
    puts("AWDL startup deadlines, input gate, first frame and playback transitions passed");
}
