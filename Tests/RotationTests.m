#import <Foundation/Foundation.h>
#import "../Engine/UI/DisplayGeometry.h"
#include <stdatomic.h>
#include <assert.h>
#include "../Engine/Session/MirrorSessionState.h"
static MirrorSessionState mirror;
static NSString *lastTarget,*hint;
static void mirrorNotice(NSString *symbol,NSString *message){ hint=message; }
static double stamp=10;
static int calls;
static BOOL deviceNeedsAttention(void){return NO;}
static double nowSec(void){return stamp;}
static void refreshDisplay(NSString *target){calls++;lastTarget=target;}
#include "../Engine/Session/Rotation.inc"
int main(void){ @autoreleasepool {
    mirrorSetFamily(&mirror.device,@"iPad"); mirror.display.info.deviceQuarter=1;
    NSDictionary *locked=@{@"orientation":@{@"currentDeviceOrientationLocked":@YES}};
    NSDictionary *free=@{@"orientation":@{@"currentDeviceOrientationLocked":@NO}};
    updateRotation(locked,1,NO,NO);
    assert(mirror.display.rotationLocked && !hint);
    rotateDisplay(1);
    assert(!calls && [hint isEqualToString:rotationHint()] && !mirror.display.pendingRotation);
    updateRotation(free,1,NO,NO);
    rotateDisplay(0);
    assert(!calls);
    mirror.device.metadataBusy=YES;
    rotateDisplay(-1);
    updateRotation(locked,1,NO,NO);
    mirror.device.metadataBusy=NO;
    updateRotation(@{},1,NO,NO);
    rotateDisplay(0);
    assert(!calls);
    rotateDisplay(-1);
    assert(calls==1 && [lastTarget isEqual:@"portrait"]);
    hint=nil;
    updateRotation(free,1,YES,NO);
    stamp+=1;
    updateRotation(free,0,NO,NO);
    assert(!hint);
    rotateDisplay(1);
    assert(calls==2 && [lastTarget isEqual:@"portraitUpsideDown"]);
    updateRotation(free,1,YES,NO);
    stamp+=1;
    updateRotation(free,1,NO,NO);
    assert([hint isEqualToString:MirrorText(@"No change. Check Rotation Lock or the current app.")] && calls==2);
    updateRotation(free,1,YES,YES);
    assert([hint isEqualToString:MirrorText(@"The device declined the rotation request")] && calls==2);
    puts("方向锁提示、排队取消、左右旋转、延迟反馈和失败不重放通过");
} }
