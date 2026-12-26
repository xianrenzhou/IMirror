// A private pipe and an offscreen window exercise the production parser,
// connection gate and menu. No Bonjour, network or hardware input is used.
#include <assert.h>
#include "../Engine/Session/MirrorSession.m"
int MirrorSendReport(const void *p,const uint8_t *d,uint32_t s){abort();}
int MirrorBarrier(const void *p){abort();}
int MirrorTapButton(const void *p,NSInteger a,NSInteger b){abort();}
int32_t MirrorSetDeviceMediaMute(const void *p,int32_t v,double t,int32_t (*allowed)(double)){abort();}
@interface IMDirectStream (ReaderTest)
- (void)readFrom:(int)fd;
@end

@interface FakeDirect: IMDirectStream @end
@implementation FakeDirect
- (void)start {}
@end

static void checkRead(BOOL mismatch,BOOL broken){
    IMDirectStream *stream=[[IMDirectStream alloc] initWithFamily:@"iPad" name:@"Demo" identifier:nil frame:receiveFrame];
    NSMutableArray *events=[NSMutableArray array];
    stream.event=^(IMDirectEvent event,NSString *text){
        if(event==IMDirectPIN) assert([text isEqual:@"0000"]);
        [events addObject:@(event)];
    };
    int fds[2]; assert(!pipe(fds));
    uint8_t content[]={
        'R',1,0,0,0,0,0,0,
        'P',0,0,0,0,0,0,4,'0','0','0','0',
        'N',0,0,0,0,0,0,4,'D','e','m','o',
        'D',1,0,0,0,0,0,0,
        'E',1,0,0,0,0,0,0
    };
    if(mismatch) content[28]='X';
    if(broken) content[4]=255;
    assert(write(fds[1],content,sizeof content)==sizeof content); close(fds[1]);
    [stream readFrom:fds[0]]; close(fds[0]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.04]];
    NSArray *expected=broken?@[@(IMDirectFailed)]:mismatch?
        @[@(IMDirectReady),@(IMDirectPIN),@(IMDirectWrongDevice)]:
        @[@(IMDirectReady),@(IMDirectPIN),@(IMDirectVideo),@(IMDirectEnded)];
    assert([events isEqual:expected]);
    [stream stop];
}
static void checkDiscoveryHint(void){
    IMDirectPanel *panel=[[IMDirectPanel alloc] initWithReceiver:@"IMirror 1234"];
    NSTextField *hint=nil;
    NSButton *back=nil;
    for(NSView *v in panel.subviews){
        if([v isKindOfClass:NSTextField.class] && [[(NSTextField *)v stringValue] isEqualToString:IMDirectPanel.playbackHint])
            hint=(NSTextField *)v;
        if([v isKindOfClass:NSButton.class] && [[(NSButton*)v title] isEqualToString:MirrorText(@"Use Standard Wi-Fi")])
            back=(NSButton *)v;
    }
    assert(hint && back && !hint.hidden);
    assert([hint.stringValue containsString:MirrorText(@"Standard Wi-Fi")]);
    const NSSize sizes[]={{280,184},{320,693},{560,320},{930,612}};
    for(unsigned i=0;i<sizeof(sizes)/sizeof(sizes[0]);i++){
        [panel setFrameSize:sizes[i]];
        [panel layoutSubtreeIfNeeded];
        assert(!hint.hidden && NSWidth(hint.frame)>0 && NSHeight(hint.frame)>0);
        assert(NSContainsRect(panel.bounds,hint.frame) && NSContainsRect(panel.bounds,back.frame));
        assert(NSMaxY(hint.frame)<NSMinY(back.frame));
        for(NSView *v in panel.subviews){
            if(v!=hint && !v.hidden) assert(!NSIntersectsRect(hint.frame,v.frame));
        }
    }
    NSButton *fill=nil;
    for(NSView *v in panel.subviews)
        if([v isKindOfClass:NSButton.class] && [[(NSButton *)v title] isEqual:MirrorText(@"Autofill Code")]) fill=(NSButton *)v;
    assert(fill && fill.hidden);
    NSMutableArray *usages=[NSMutableArray array];
    __block dispatch_block_t resume=nil;
    panel.press=^BOOL(uint32_t usage,dispatch_block_t next){
        [usages addObject:@(usage)];resume=next;return YES;
    };
    [panel showCode:@"0901"];
    for(unsigned i=0;i<sizeof(sizes)/sizeof(sizes[0]);i++){
        [panel setFrameSize:sizes[i]];
        [panel layoutSubtreeIfNeeded];
        assert(hint.hidden && !back.hidden && !fill.hidden);
        for(NSView *a in panel.subviews) if(!a.hidden){
            assert(NSContainsRect(panel.bounds,a.frame));
            for(NSView *b in panel.subviews) if(a!=b && !b.hidden) assert(!NSIntersectsRect(a.frame,b.frame));
        }
    }
    assert(!usages.count);
    [fill performClick:nil];
    assert(usages.count==1 && resume && !fill.enabled);
    for(int i=0;i<4;i++){
        dispatch_block_t next=resume;resume=nil;assert(next);next();
    }
    assert(!resume && [usages isEqual:(@[@39,@38,@39,@30])]);
    [fill performClick:nil];
    assert(usages.count==4);
    [panel showCode:@"1234"];[fill performClick:nil];
    assert(usages.count==5 && resume);
    [panel showCode:@"0987"];resume();resume=nil;
    assert(usages.count==5);
    [fill performClick:nil];assert(usages.count==6 && resume);
    [panel cancelFill];resume();resume=nil;
    assert(usages.count==6);
    [panel showCode:@"123x"];assert(fill.hidden);
    [panel showCode:@"1111"];[fill performClick:nil];
    assert(usages.count==7 && resume);[panel showCode:nil];resume();resume=nil;
    assert(usages.count==7 && fill.hidden);
    [panel showCode:nil];
    assert(hint.hidden);
    printf("AWDL playback hint fits in 4 sizes and clears before PIN entry\n");
}
static void checkIdentity(void){
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *root=[fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *first=NSUUID.UUID.UUIDString,*second=NSUUID.UUID.UUIDString;
    IMDirectIdentity *a=[[IMDirectIdentity alloc] initWithIdentifier:first root:root];
    IMDirectIdentity *b=[[IMDirectIdentity alloc] initWithIdentifier:second root:root];
    assert(a && b && ![a.label isEqual:b.label] && ![a.directory isEqual:b.directory]);
    assert(![[IMDirectIdentity alloc] initWithIdentifier:@".." root:root]);
    assert([a prepare] && [b prepare] && !a.hasPairing && !b.hasPairing);
    NSData *mock=[@"mock-registration" dataUsingEncoding:NSASCIIStringEncoding];
    assert(![a rememberClient:[NSData data]] && [a rememberClient:mock]);
    IMDirectIdentity *again=[[IMDirectIdentity alloc] initWithIdentifier:first root:root];
    assert([a.label isEqual:again.label] && again.hasPairing && !b.hasPairing);
    NSURL *file=[a.directory URLByAppendingPathComponent:@"client.pub"];
    assert([[NSData dataWithContentsOfURL:file] isEqual:mock]);
    assert([[fm attributesOfItemAtPath:file.path error:nil][NSFilePosixPermissions] integerValue]==0600);
    assert([b rememberClient:mock] && [again forget] && b.hasPairing && !a.hasPairing);
    for(NSString *uuid in @[first,second]) [NSUserDefaults.standardUserDefaults removeObjectForKey:
        [@"MirrorAirPlayLabel." stringByAppendingString:uuid]];
    [fm removeItemAtURL:root error:nil];
    puts("Per-device receiver names, local registration permissions and forget isolation passed");
}
// The visit is simulated only by changing the displayed frame dimensions.
// The mock stream and HID stubs must stay untouched throughout.
static void checkPlaybackNotice(MirrorView *view){
    MirrorNoticeView *notice=view.notice;
    NSTextField *text=[notice valueForKey:@"caption"];
    CGSize screen=CGSizeMake(2194,1440),wide=CGSizeMake(2560,1440);
    mirror.display.info.nativeSize=CGSizeMake(2266,1488);
    mirror.display.frameSize=screen; mirror.frames.displayed=1;
    [notice dismiss]; tickDirect(YES);
    assert(notice.hidden);
    mirror.display.frameSize=wide; mirror.frames.displayed++;
    tickDirect(YES); assert(notice.hidden);
    mirror.airplay.playback.since-=.25; mirror.frames.displayed+=5; tickDirect(YES);
    assert(!notice.hidden && [text.stringValue containsString:MirrorText(@"App may not mirror playback controls")]);
    assert([text.stringValue containsString:@"iPad"] && [text.stringValue containsString:MirrorText(@"Standard Wi-Fi")]);
    NSSize sizes[]={{280,158},{320,180},{560,315},{1000,562}};
    for(unsigned i=0;i<sizeof(sizes)/sizeof(*sizes);i++){
        NSRect bounds=(NSRect){NSZeroPoint,sizes[i]};
        [notice placeIn:bounds];
        assert(NSContainsRect(bounds,notice.frame) && NSContainsRect(notice.bounds,text.frame));
        assert(![notice hitTest:NSMakePoint(NSMidX(notice.frame),NSMidY(notice.frame))]);
        NSSize required=[text.cell cellSizeForBounds:NSMakeRect(0,0,NSWidth(text.frame),CGFLOAT_MAX)];
        assert(required.height<=NSHeight(text.frame)+1);
    }
    NSUInteger revision=[[notice valueForKey:@"revision"] unsignedIntegerValue];
    mirror.display.frameSize=CGSizeMake(1280,720);
    for(int i=0;i<90;i++){ mirror.frames.displayed++; tickDirect(YES); }
    assert(revision==[[notice valueForKey:@"revision"] unsignedIntegerValue]);
    mirror.display.frameSize=screen; mirror.frames.displayed++;
    tickDirect(YES); mirror.airplay.playback.since-=.5; tickDirect(YES);
    assert(notice.hidden && !mirror.airplay.playback.active);
    mirror.display.frameSize=wide; mirror.frames.displayed++; tickDirect(YES);
    mirror.airplay.playback.since-=1; tickDirect(YES);
    assert(!notice.hidden && mirror.airplay.playback.active);
    [notice showVolume:64];
    mirror.display.frameSize=screen; mirror.frames.displayed++; tickDirect(YES);
    mirror.airplay.playback.since-=.5; tickDirect(YES);
    assert(!notice.hidden && [text.stringValue isEqual:@"64%"] && NSHeight(notice.frame)==38);
    assert(!mirror.route.pending && !mirror.route.reconnect && !controlPaused());
    [notice dismiss];
    puts("Direct video notice: one per transition, 4 widths, nonblocking, volume and screen restoration passed");
}

int main(void){@autoreleasepool{
    mirror.input.services=inputServices();
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    checkIdentity();checkDiscoveryHint();
    checkRead(NO,NO);checkRead(YES,NO);checkRead(NO,YES);
    mirror.ready=YES;
    mirror.route.transport=MirrorTransportNetwork;
    mirror.airplay.modeKey=[@"testDirect." stringByAppendingString:NSUUID.UUID.UUIDString];
    mirror.device.name=@"Demo";mirrorSetFamily(&mirror.device,@"iPad");
    mirror.source.direct=[[FakeDirect alloc] initWithFamily:@"iPad" name:@"Demo" identifier:nil frame:receiveFrame];
    mirror.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,560,320)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    MirrorView *view=makeMirrorView(mirror.window.contentView.bounds);
    mirror.window.contentView=view;
    NSMenu *main=[NSMenu new];[view addControlMenuTo:main];
    NSMenu *controls=[main itemWithTitle:MirrorText(@"Controls")].submenu;
    assert([controls itemWithTitle:MirrorText(@"Video Bitrate")].hidden);
    assert(![view canChangeQuality]);
    startDirect();
    assert(mirror.directPanel && controlPaused());
    mirror.source.direct.event(IMDirectPIN,@"0000");
    assert(mirror.airplay.pinUntil>nowSec() && controlPaused());
    mirror.source.direct.event(IMDirectVideo,nil);
    assert(!mirror.airplay.pinUntil && controlPaused());
    tickDirect(YES);
    assert(!mirror.directPanel && mirror.airplay.ready && !controlPaused());
    checkPlaybackNotice(view);
    mirrorDirectSelect(&mirror.airplay,YES);
    assert([NSUserDefaults.standardUserDefaults boolForKey:mirror.airplay.modeKey]);
    selectDirect(NO);
    assert(mirror.route.pending && ![NSUserDefaults.standardUserDefaults boolForKey:mirror.airplay.modeKey]);
    mirror.route.pending=NO;
    mirrorDirectSelect(&mirror.airplay,YES);
    directFallback(IMDirectFailed);
    assert(mirror.route.pending && ![NSUserDefaults.standardUserDefaults boolForKey:mirror.airplay.modeKey]);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:[mirror.airplay.modeKey stringByAppendingString:@".notice"]];
    [mirror.source.direct stop];
    puts("Direct stream framing, mismatch, length, pairing guard, bitrate, manual switch and fallback passed");
}}
