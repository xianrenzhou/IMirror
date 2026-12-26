#import "DirectSession.h"

void mirrorDirectBegin(MirrorDirectSession *s,double now){
    s->deadline=now+180;
}
void mirrorDirectSignal(MirrorDirectSession *s,IMDirectEvent event,double now){
    if(event==IMDirectPIN){
        s->pinUntil=now+60;
        s->deadline=now+120;
    }else if(event==IMDirectVideo){
        s->pinUntil=0;
        s->deadline=now+14;
    }
}

BOOL mirrorDirectAllowsKey(const MirrorDirectSession *s,double now,uint32_t usage,BOOL sequence){
    return !s->ready && s->pinUntil && now<=s->pinUntil && usage>=30 &&
        usage<=(sequence?39:42) && usage!=41;
}

MirrorDirectAction mirrorDirectAdvance(MirrorDirectSession *s,double now,BOOL received,
                                      CGSize native,CGSize frame,uint64_t displayed){
    MirrorDirectAction actions=0;
    if(s->pinUntil && now>s->pinUntil){
        s->pinUntil=0;
        actions|=MirrorDirectClearPIN;
    }
    if(!s->ready){
        if(!received) return actions | (now>s->deadline ? MirrorDirectTimeout : 0);
        s->ready=YES;
        s->pinUntil=0;
        s->statsAt=now+5;
        actions|=MirrorDirectConnected;
    }
    BOOL wasPlaying=s->playback.active;
    IMPlaybackUpdate(&s->playback,native,frame,displayed,now);
    if(wasPlaying!=s->playback.active)
        actions|=s->playback.active ? MirrorDirectShowHint : MirrorDirectHideHint;
    if(now>=s->statsAt){
        s->statsAt=now+5;
        actions|=MirrorDirectSample;
    }
    return actions;
}

BOOL mirrorDirectPreferred(const MirrorDirectSession *s){
    return s->modeKey && [NSUserDefaults.standardUserDefaults boolForKey:s->modeKey];
}
void mirrorDirectSelect(const MirrorDirectSession *s,BOOL enabled){
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if(enabled) [prefs setBool:YES forKey:s->modeKey];
    else [prefs removeObjectForKey:s->modeKey];
    [prefs synchronize];
}
void mirrorDirectRecordFailure(const MirrorDirectSession *s,IMDirectEvent reason){
    [NSUserDefaults.standardUserDefaults setInteger:reason forKey:[s->modeKey stringByAppendingString:@".notice"]];
    mirrorDirectSelect(s,NO);
}
NSInteger mirrorDirectTakeFailure(const MirrorDirectSession *s){
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSString *key=[s->modeKey stringByAppendingString:@".notice"];
    NSInteger reason=[prefs integerForKey:key];
    if(reason) [prefs removeObjectForKey:key];
    return reason;
}
