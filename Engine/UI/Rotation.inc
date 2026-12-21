// Main thread. Only unsent turns may accumulate during a metadata refresh.
static NSString *rotationHint(void){
    return [NSString stringWithFormat:MirrorText(@"Turn off Rotation Lock in Control Center on your %@"),mirror.device.family];
}

static void updateRotation(NSDictionary *result,int quarter,BOOL requested,BOOL failed){
    id locked=result[@"orientation"][@"currentDeviceOrientationLocked"];
    mirror.display.rotationLocked=[locked isKindOfClass:NSNumber.class] && [locked boolValue];
    BOOL changed=quarter!=mirror.display.info.deviceQuarter;
    if(mirror.display.rotationLocked || failed){
        BOOL notify=requested || mirror.display.pendingRotation || mirror.display.rotationCheck;
        mirror.display.pendingRotation=0;
        mirror.display.rotationCheck=0;
        if(notify && !deviceNeedsAttention())
            mirrorNotice(mirror.display.rotationLocked?@"lock.rotation":@"rotate.left",mirror.display.rotationLocked?rotationHint():MirrorText(@"The device declined the rotation request"));
    }else if(changed){
        mirror.display.rotationCheck=0;
    }else if(requested){
        // The first read may precede the rotation animation. Never resend it.
        mirror.display.rotationCheck=nowSec()+0.8;
    }else if(mirror.display.rotationCheck && nowSec()>=mirror.display.rotationCheck){
        mirror.display.rotationCheck=0;
        if(!deviceNeedsAttention()) mirrorNotice(@"rotate.left",MirrorText(@"No change. Check Rotation Lock or the current app."));
    }
}

static void rotateDisplay(int delta){
    if(mirror.closing || atomic_load(&mirror.failure) || deviceNeedsAttention()){ mirror.display.pendingRotation=0; return; }
    mirror.display.pendingRotation=(mirror.display.pendingRotation+delta)%4;
    if(!mirror.display.pendingRotation) return;
    if(mirror.display.rotationLocked){
        mirror.display.pendingRotation=0;
        mirrorNotice(@"lock.rotation",rotationHint());
        return;
    }
    if(mirror.device.metadataBusy || mirror.display.updating) return;
    NSArray *names=@[@"portrait",@"landscapeLeft",@"portraitUpsideDown",@"landscapeRight"];
    int target=(mirror.display.info.deviceQuarter+mirror.display.pendingRotation+4)&3;
    mirror.display.pendingRotation=0;
    refreshDisplay(names[target]);
}
