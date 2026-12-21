#import <Foundation/Foundation.h>
#import <math.h>
#import <assert.h>
#import "../Engine/UI/DisplayGeometry.h"
#import "../Engine/Input/Reports.h"
#import "../Engine/Input/KeyboardInput.h"
#import "../Engine/Input/WheelMotion.h"

int main(void) { @autoreleasepool {
    NSArray *orientations=@[@"portrait",@"landscapeLeft",@"portraitUpsideDown",@"landscapeRight"];
    for(int q=0;q<4;q++) {
        IPBDisplayInfo info;
        NSDictionary *screen=@{@"primary":@YES,@"nativeSize":@[@2266,@1488],
            @"nativeOrientation":@"rot270",@"currentOrientation":@"rot180",@"displayId":@1,@"pointScale":@2};
        NSDictionary *result=@{@"orientation":@{@"currentDeviceOrientation":orientations[q]},@"displays":@[screen]};
        assert(ipbParseDisplayInfo(result,&info));
        assert(info.nativeQuarter==3 && info.deviceQuarter==q);
        assert((((info.deviceQuarter+info.nativeQuarter)&3)%2)==((q+1)%2));
        NSDictionary *phone=@{@"primary":@YES,@"nativeSize":@[@1170,@2532],
            @"nativeOrientation":@"rot0",@"currentOrientation":@"rot0",@"displayId":@1,@"pointScale":@3};
        IPBDisplayInfo mobile;
        assert(ipbParseDisplayInfo(@{@"orientation":result[@"orientation"],@"displays":@[phone]},&mobile));
        assert(mobile.nativeQuarter==0 && mobile.deviceQuarter==q);
        assert(ipbInterfaceQuarter(info,NO)==q); // preserve the tablet transform
        assert(ipbInterfaceQuarter(mobile,YES)==0); // portrait-only UI
        mobile.contentQuarter=(-q)&3;
        mobile.deviceQuarter=0;
        assert(ipbInterfaceQuarter(mobile,YES)==q);
        CGPoint touch=ipbRotateUnit(CGPointMake(.27,.64),-ipbInterfaceQuarter(mobile,YES));
        CGPoint roundtrip=ipbRotateUnit(touch,q);
        assert(hypot(roundtrip.x-.27,roundtrip.y-.64)<1e-8);
        CGPoint input=CGPointMake(.44,.16);
        CGPoint native=ipbRotateUnit(input,-info.deviceQuarter);
        CGPoint output=ipbRotateUnit(native,info.deviceQuarter);
        assert(hypot(output.x-input.x,output.y-input.y)<1e-8);
        if(q==3) assert(hypot(native.x-.16,native.y-.56)<1e-8);
    }
    // USB iPhone 12, face up, player top edge on the right. Fullscreen
    // changes currentOrientation while native dimensions remain portrait.
    for(NSString *rotation in @[@"rot0",@"rot270",@"rot0",@"rot90",@"rot0"]){
        IPBDisplayInfo phone;
        NSDictionary *result=@{@"orientation":@{@"currentDeviceOrientation":@"faceUp",
            @"currentDeviceNonFlatOrientation":@"portrait",@"currentDeviceOrientationLocked":@YES},
            @"displays":@[@{@"primary":@YES,@"nativeSize":@[@1170,@2532],@"nativeOrientation":@"rot0",
            @"currentOrientation":rotation,@"displayId":@1,@"pointScale":@3}]};
        assert(ipbParseDisplayInfo(result,&phone));
        int q=ipbInterfaceQuarter(phone,YES);
        assert(q==([rotation isEqual:@"rot270"] ? 1 : [rotation isEqual:@"rot90"] ? 3 : 0));
        CGPoint top=ipbRotateUnit(CGPointMake(.5,0),-q);
        if(q) assert(top.x==(q==1?1:0) && top.y==.5);
    }
    puts("iPhone 平放全屏、双向横屏、退出全屏和触控映射通过");
    IPBDisplayInfo bad;
    assert(!ipbParseDisplayInfo(@{},&bad));
    MirrorInputReport point=touchReport(.5,1,true,-1);
    assert(point.data[0]==9 && point.data[3]==0xc0 && point.data[5]==128 && point.data[7]==255);
    assert(touchReport(0,0,false,-1).data[3]==0);
    // Spell nihao on a physical keyboard, then choose a candidate with Space.
    unsigned macKeys[]={45,34,4,0,31,49};
    unsigned physical[]={17,12,11,4,18,44};
    for(unsigned i=0;i<6;i++){
        assert(ipbKeyboardUsage(macKeys[i])==physical[i]);
        IPBKeyboardState held={0};
        ipbKeyboardSet(&held,physical[i],true);
        uint32_t usages[232]={0};
        assert(ipbKeyboardUsages(held,usages)==1 && usages[0]==physical[i]);
        assert(!ipbKeyboardHas(held,0xe3) && !ipbKeyboardHas(held,0x19));
    }
    for(unsigned step=0;step<4;step++){
        IPBKeyboardState state=ipbInputSourceStep(step);
        assert(ipbKeyboardHas(state,0xe0)==(step<3));
        assert(ipbKeyboardHas(state,0x2c)==(step==1));
        assert(ipbKeyboardEmpty(state)==(step==3));
    }
    const uint32_t key=4;
    assert(keyboardReport(&key,1).data[1]==16 && keyboardReport(NULL,0).data[1]==0);
    assert(pointerReport(.5,1).data[2]==0x80);
    assert(scrollReport(-1,2,1,0,-1,2).data[3]==255);
    WheelMotion wheel={0};
    CGPoint cursor=CGPointMake(.5,.35),v;
    CGSize area=CGSizeMake(900,600);
    assert(!wheelAccumulate(&wheel,cursor,area,NAN,10,1));
    assert(!wheelAccumulate(&wheel,cursor,area,0,0,1));
    assert(wheelAccumulate(&wheel,cursor,area,0,-100,1));
    assert(wheelStep(&wheel,&v)==1 && v.y==32 && wheel.started);
    assert(wheelStep(&wheel,&v)==2 && v.y==32);
    assert(wheelAccumulate(&wheel,cursor,area,0,20,1.02));
    assert(wheelStep(&wheel,&v)==2 && v.y==-20);
    assert(wheelStep(&wheel,&v)==0 && wheel.endAfter>1.14);
    for(int i=0;i<100;i++) assert(wheelAccumulate(&wheel,cursor,area,2000,-4000,2));
    unsigned count=0;
    while(wheelStep(&wheel,&v)){
        assert(hypot(v.x,v.y)<32.00001 && v.x<0 && v.y>0);
        assert(++count<=10);
    }
    assert(count==10);
    puts("连续滚动方向、反向响应、手势阶段及积压上限通过");
    puts("四个方向、触控、按键、滚动编码通过");
}}
