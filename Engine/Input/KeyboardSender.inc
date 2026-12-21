// Includes code adapted from ipb 0.6.0 (MIT). See Engine/LICENSE-ipb.
// A keyboard operation owns the serial input worker until its barrier and
// any clipboard exchange have finished. Only value snapshots cross queues.
static int sendKeyboardState(IPBKeyboardState state){
    uint32_t usages[232];
    unsigned count=ipbKeyboardUsages(state,usages);
    return sendReportBounded(keyboardReport(usages,count));
}

static int64_t clipboardChangeCount(NSString **error){
    NSDictionary *info=[mirror.device.commands control:@[@"device",@"pasteboard",@"info"] failure:error];
    id count=info[@"changeCount"];
    if(![count isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)count)==CFBooleanGetTypeID() || [count longLongValue]<0){
        if(!*error) *error=@"device clipboard has no valid change count";
        return -1;
    }
    return [count longLongValue];
}

static void publishClipboard(Event event,NSString *text,NSString *error,BOOL unchanged){
    if(event.keyboardEpoch!=atomic_load(&mirror.input.keyboardEpoch)) return;
    if(unchanged){
        NSBeep();
        mirrorNotice(@"clipboard",event.kind==CutText?MirrorText(@"Couldn’t cut text"):MirrorText(@"Couldn’t copy text"));
        return;
    }
    if(error){ fail(MirrorControlFailed,error); return; }
    NSPasteboard *board=NSPasteboard.generalPasteboard;
    if(board.changeCount!=event.hostClipboardCount){
        // Universal Clipboard can already have installed exactly this text.
        if(!text || ![[board stringForType:NSPasteboardTypeString] isEqualToString:text]){
            mirrorNotice(@"clipboard",MirrorText(@"Kept newer text on the Mac clipboard"));
            return;
        }
    }else{
        if(!text) return;
        [board clearContents];
        if(![board setString:text forType:NSPasteboardTypeString]){
            fail(MirrorControlFailed,@"could not write Mac text clipboard");
            return;
        }
    }
    mirrorNotice(event.kind==CutText?@"scissors":@"doc.on.doc",event.kind==CutText?MirrorText(@"Cut to Mac"):MirrorText(@"Copied to Mac"));
}

static void copyClipboardResult(Event event,int64_t before){
    dispatch_group_async(mirror.device.group,mirror.device.queue,^{ @autoreleasepool {
        NSString *error=nil;
        NSData *data=nil;
        BOOL unchanged=NO;
        double deadline=nowSec()+1;
        while(event.keyboardEpoch==atomic_load(&mirror.input.keyboardEpoch)){
            int64_t count=clipboardChangeCount(&error);
            if(error) break;
            if(count!=before){
                data=[mirror.device.commands clipboard:@[@"device",@"pasteboard",@"paste"] input:nil failure:&error];
                break;
            }
            if(nowSec()>=deadline){ unchanged=YES; break; }
            usleep(50000);
        }
        NSString *text=data?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:nil;
        if(data && !text) error=@"invalid UTF-8 from device clipboard";
        dispatch_async(dispatch_get_main_queue(),^{
            publishClipboard(event,text,error,unchanged);
            finishKey();
        });
    }});
}

static void keyboardStep(Event event,unsigned step,int64_t before){
    BOOL stateEvent=event.kind==KeyboardState;
    BOOL repeat=stateEvent && event.keyboardUsage!=0;
    unsigned barrierStep=stateEvent?(repeat?2:1):4;
    BOOL interrupted=event.keyboardEpoch!=atomic_load(&mirror.input.keyboardEpoch) || event.generation!=atomic_load(&mirror.input.generation);
    if(interrupted && !isEnd(event)){
        // A chord may already have reached the device. Always release it.
        int code=sendKeyboardState((IPBKeyboardState){0});
        if(!code) code=flushInput();
        if(code) inputError(@"keyboard release failed");
        finishKey();
        return;
    }
    BOOL tracing=stateEvent && atomic_load(&mirror.trace.enabled);
    double start=tracing?nowSec():0;
    int code;
    if(step==barrierStep) code=flushInput();
    else {
        IPBKeyboardState held={0};
        if(stateEvent){
            held=event.keyboardState;
            if(repeat && step==0) ipbKeyboardSet(&held,event.keyboardUsage,false);
        }else if(event.kind==NextDeviceInputSource) held=ipbInputSourceStep(step);
        else {
            uint32_t key=event.kind==PasteText?0x19:event.kind==CutText?0x1b:0x06;
            if(step<2) ipbKeyboardSet(&held,0xe3,true);
            if(step==1 || step==2) ipbKeyboardSet(&held,key,true);
        }
        code=sendKeyboardState(held);
    }
    if(tracing){
        double end=nowSec();
        pthread_mutex_lock(&mirror.input.lock);
        if(!step) measure(&mirror.trace.samples.queued,start-event.submit);
        measure(step==barrierStep?&mirror.trace.samples.barrier:&mirror.trace.samples.send,end-start);
        pthread_mutex_unlock(&mirror.input.lock);
    }
    if(code){
        inputError(@"keyboard/clipboard sender failed; input is not replayed");
        finishKey();
    }else if(step==barrierStep){
        if(event.kind==CopyText || event.kind==CutText) copyClipboardResult(event,before);
        else finishKey();
    }else{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,stateEvent?0:20*NSEC_PER_MSEC),mirror.input.queue,^{
            keyboardStep(event,step+1,before);
        });
    }
}

static void transferClipboard(Event event,NSData *text){
    dispatch_group_async(mirror.device.group,mirror.device.queue,^{ @autoreleasepool {
        NSString *error=nil;
        int64_t before=-1;
        if(event.keyboardEpoch==atomic_load(&mirror.input.keyboardEpoch)){
            if(event.kind==PasteText)
                (void)[mirror.device.commands clipboard:@[@"device",@"pasteboard",@"copy"] input:text failure:&error];
            else before=clipboardChangeCount(&error);
        }
        dispatch_async(mirror.input.queue,^{
            if(event.keyboardEpoch!=atomic_load(&mirror.input.keyboardEpoch)) finishKey();
            else if(error){ fail(MirrorControlFailed,error); finishKey(); }
            else keyboardStep(event,0,before);
        });
    }});
}

static void beginKeyboard(Event event,NSData *text){
    if(event.kind==KeyboardState || event.kind==NextDeviceInputSource){ keyboardStep(event,0,-1); return; }
    if(event.keyboardEpoch!=atomic_load(&mirror.input.keyboardEpoch)){ finishKey(); return; }
    if(!event.pasteFromHost){ transferClipboard(event,text); return; }
    // This read must see a preceding Copy published on the main thread.
    dispatch_async(dispatch_get_main_queue(),^{
        if(event.keyboardEpoch!=atomic_load(&mirror.input.keyboardEpoch)){ finishKey(); return; }
        NSData *payload=[[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString] dataUsingEncoding:NSUTF8StringEncoding];
        pthread_mutex_lock(&mirror.input.lock);
        BOOL admitted=inputReservePaste(&mirror.input.events,payload.length,MirrorDevicePayloadLimit);
        pthread_mutex_unlock(&mirror.input.lock);
        if(admitted) transferClipboard(event,payload);
        else{
            NSBeep();
            mirrorNotice(@"clipboard",MirrorText(@"No text to paste (2 MiB limit)"));
            finishKey();
        }
    });
}
