#import "../Engine/UI/WindowPlacement.h"
#include <assert.h>

static void testBarDrag(void){
    NSRect desktop=NSMakeRect(0,45,1280,758);
    NSRect phone=NSMakeRect(143,45,327,708);
    NSPoint down=NSMakePoint(293,780);
    NSPoint grab=mirrorBarGrab(phone,down);
    for(int i=0;i<2000;i++){
        NSPoint pointer=NSMakePoint(down.x+(i%113),i%2?831:0);
        NSRect next=mirrorDraggedFrame(phone.size,grab,pointer,desktop);
        assert(NSEqualRects(next,NSOffsetRect(phone,i%113,0)));
        assert(NSMinY(mirrorBarFrame(next,desktop))==NSMaxY(next)+barGap);
    }
    NSRect small=NSMakeRect(350,160,310,500);
    // The two off-screen positions seen in a 1280 point desktop. Keep
    // both the image and the bar flush with the outer edge.
    NSRect edge=NSMakeRect(204,45,326,705);
    NSPoint edgeGrab=mirrorBarGrab(edge,NSMakePoint(350,775));
    for(int x=-122;x<=1173;x++){
        NSRect next=mirrorDraggedFrame(edge.size,edgeGrab,NSMakePoint(x+146,775),desktop);
        assert(NSMinX(next)==MAX(0,MIN(x,954)));
        NSRect bar=mirrorBarFrame(next,desktop);
        assert(NSContainsRect(desktop,next) && NSContainsRect(desktop,bar));
        assert(NSMinX(next)==NSMinX(bar) && NSMinY(bar)==NSMaxY(next)+barGap);
    }
    NSRect dockLeft=NSMakeRect(-1380,15,1380,850);
    NSPoint smallGrab=mirrorBarGrab(small,NSMakePoint(492,680));
    NSRect corner=mirrorDraggedFrame(small.size,smallGrab,NSMakePoint(-1440,890),dockLeft);
    assert(NSMinX(corner)==NSMinX(dockLeft) && NSMaxY(corner)==NSMaxY(mirrorWorkArea(dockLeft)));
    assert(NSContainsRect(dockLeft,mirrorBarFrame(corner,dockLeft)));
    grab=mirrorBarGrab(small,NSMakePoint(492,680));
    for(int pass=0;pass<4;pass++){
        for(int y=0;y<=832;y++){
            NSPoint pointer=NSMakePoint(492,pass%2?832-y:y);
            NSRect next=mirrorDraggedFrame(small.size,grab,pointer,desktop);
            assert(next.origin.x==small.origin.x && next.origin.y==MAX(45,MIN(pointer.y-520,253)));
            assert(NSEqualSizes(next.size,small.size));
        }
    }
    for(NSValue *shift in @[[NSValue valueWithPoint:NSMakePoint(-1280,0)],
                             [NSValue valueWithPoint:NSMakePoint(0,832)]]){
        NSPoint offset=shift.pointValue;
        NSRect dest=NSOffsetRect(desktop,offset.x,offset.y);
        NSPoint point=NSMakePoint(492+offset.x,680+offset.y);
        assert(NSEqualRects(mirrorDraggedFrame(small.size,grab,point,dest),NSOffsetRect(small,offset.x,offset.y)));
    }
    puts("满高拖动、四边、反向移动、侧边 Dock、负坐标跨屏和悬浮栏对齐通过");
}

int main(void){ @autoreleasepool {
    testBarDrag();
    NSString *phone=NSUUID.UUID.UUIDString,*pad=NSUUID.UUID.UUIDString;
    assert(!mirrorPlacementKey(nil) && !mirrorPlacementKey(@"not a device"));
    assert([mirrorPlacementKey(phone) isEqual:mirrorPlacementKey(phone.lowercaseString)]);
    assert(![mirrorPlacementKey(phone) isEqual:mirrorPlacementKey(pad)]);
    assert(NSIsEmptyRect(mirrorReadRect(@42)) && NSIsEmptyRect(mirrorReadRect(@"")));
    assert(NSIsEmptyRect(mirrorRestorePlacement(nil,NSMakeSize(1170,2532))));
    NSRect display=NSMakeRect(0,0,1280,832),visible=NSMakeRect(0,45,1280,758);
    NSRect last=NSMakeRect(177,45,327,708);
    NSSize portrait=NSMakeSize(1170,2532);
    assert(NSEqualRects(mirrorReadRect(NSStringFromRect(last)),last));
    NSRect normal=mirrorRestoredFrame(last,display,display,visible,portrait);
    assert(NSEqualRects(normal,last));
    assert(NSEqualSizes(mirrorAspectSize(normal.size,portrait),last.size));
    NSSize tablet=NSMakeSize(715,470);
    assert(NSEqualSizes(mirrorAspectSize(tablet,NSMakeSize(2266,1488)),tablet));
    assert(NSEqualSizes(mirrorAspectSize(NSMakeSize(715,708),portrait),last.size));
    NSRect rotated=mirrorRestoredFrame(last,display,display,visible,NSMakeSize(2532,1170));
    assert(NSEqualRects(rotated,NSMakeRect(177,426,708,327)));
    assert(NSEqualRects(mirrorRestoredFrame(rotated,display,display,visible,portrait),last));

    NSRect left=NSOffsetRect(display,-1280,148),leftVisible=NSOffsetRect(visible,-1280,148);
    NSRect moved=mirrorRestoredFrame(last,display,left,leftVisible,portrait);
    assert(NSEqualRects(moved,NSOffsetRect(last,-1280,148)));
    NSRect unplugged=mirrorRestoredFrame(moved,left,display,visible,portrait);
    assert(NSEqualRects(unplugged,last));
    NSRect reduced=NSMakeRect(0,32,1024,620);
    NSRect smaller=mirrorRestoredFrame(NSMakeRect(1100,0,450,974),display,display,reduced,portrait);
    assert(NSContainsRect(mirrorWorkArea(reduced),smaller));
    assert(NSContainsRect(reduced,mirrorBarFrame(smaller,reduced)));
    assert(fabs(smaller.size.width-smaller.size.height*portrait.width/portrait.height)<1);
    puts("按设备保存布局、横竖屏互转、显示器重排与断开、可用区域缩小通过");
} }
