#include "../Engine/Input/InputQueue.h"
#include <assert.h>
int main(void){ @autoreleasepool {
    InputQueue q={0};
    InputJob job={0};
    for(unsigned round=0;round<200;round++){
        for(unsigned i=0;i<PendingLimit;i++){
            Event e={.kind=Move,.gesture=round*PendingLimit+i};
            assert(inputPush(&q,e,nil,16)==InputAccepted);
        }
        assert(inputPush(&q,(Event){.kind=Up},nil,16)==InputFull);
        for(unsigned i=0;i<PendingLimit;i++){
            assert(inputAdvance(&q,&job));
            assert(job.event.gesture==round*PendingLimit+i);
        }
        assert(!inputAdvance(&q,&job));
    }
    // A slow transport must not overflow the queue or eat the end of
    // a gesture. Coalesce only adjacent updates with the same identity.
    for(int scroll=0;scroll<=1;scroll++){
        Event e={.kind=scroll?ScrollPrecise:Down,.mode=scroll?Scroll:Touch,.generation=8,.gesture=24};
        if(scroll) e.scroll=(ScrollReport){.starts=YES,.phase=1};
        assert(inputPush(&q,e,nil,16)==InputAccepted);
        e.kind=scroll?ScrollPrecise:Move;
        if(scroll) e.scroll=(ScrollReport){.phase=2};
        for(unsigned i=0;i<2000;i++){
            e.submit=i;
            assert(inputPush(&q,e,nil,16)==InputAccepted);
        }
        assert(q.count==8);
        Event other=e;
        other.generation++;
        assert(!inputReplacesMotion(e,other));
        other=e;
        other.gesture++;
        assert(!inputReplacesMotion(e,other));
        other=e;
        if(scroll) other.scroll=(ScrollReport){.momentum=1};
        else other.kind=KeyHome;
        assert(!inputReplacesMotion(e,other));
        e.kind=scroll?ScrollEnd:Up;
        if(scroll) e.scroll=(ScrollReport){.ends=YES,.phase=4};
        assert(inputPush(&q,e,nil,16)==InputAccepted && q.count==9);
        assert(inputAdvance(&q,&job) && (scroll?job.event.scroll.starts:job.event.kind==Down));
        for(int i=0;i<7;i++) assert(inputAdvance(&q,&job));
        assert(job.event.submit==1999 && !isEnd(job.event));
        assert(inputAdvance(&q,&job) && isEnd(job.event));
        assert(!inputAdvance(&q,&job));
    }
    puts("触控和连续滚动各积压 2000 个采样，保留起止事件与最新位置，未跨手势合并");
    NSData *ten=[NSMutableData dataWithLength:10];
    Event paste={.kind=PasteText};
    assert(inputPush(&q,paste,ten,16)==InputAccepted);
    assert(inputAdvance(&q,&job) && job.text==ten);
    assert(!q.items[0].text && q.bytes==10);
    assert(inputPush(&q,paste,ten,16)==InputTextFull && q.count==0);
    assert(!inputAdvance(&q,&job) && q.bytes==0);
    assert(inputPush(&q,paste,nil,16)==InputAccepted);
    assert(inputPush(&q,paste,ten,16)==InputAccepted);
    assert(inputAdvance(&q,&job) && job.text==nil);
    assert(!inputReservePaste(&q,7,16) && inputReservePaste(&q,6,16));
    assert(inputAdvance(&q,&job) && q.bytes==10);
    assert(!inputAdvance(&q,&job) && q.bytes==0);
    assert(isEnd((Event){.kind=KeyboardState}) && isEnd((Event){.kind=Up}));
    assert(isEnd((Event){.kind=ScrollEnd,.scroll.ends=YES}));
    assert(!isEnd((Event){.kind=KeyboardState,.keyboardState.bits[0]=1}));
    uint32_t usages[232];
    assert(ipbKeyboardUsages(ipbInputSourceStep(1),usages)==2 && ipbKeyboardUsage(49)==usages[0]);
    puts("输入队列循环、满载、按键释放和剪贴板内存上限通过");
}}
