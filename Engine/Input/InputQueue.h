// Touch, scroll and keyboard events adapted from ipb (see LICENSE-ipb).
#pragma once
#import <Foundation/Foundation.h>
#include "KeyboardInput.h"

typedef enum { Down, Move, Up, ScrollPrecise, ScrollWheel, ScrollEnd,
               KeyHome, KeyRecents, KeyVolumeUp, KeyVolumeDown, KeyLock, KeyKeyboard,
               KeyboardState, NextDeviceInputSource, PasteText, CopyText, CutText } Kind;
typedef enum { Touch, BottomEdge, Scroll } InputMode;
typedef struct {
    int rawX,rawY;
    double accelX,accelY;
    uint32_t phase,momentum;
    BOOL starts,ends;
} ScrollReport;
typedef struct {
    uint64_t generation,gesture;
    Kind kind;
    double x,y,submit;
    InputMode mode;
    int edgeQuarter;
    ScrollReport scroll;
    double pointerX,pointerY;
    BOOL pointerValid;
    uint32_t keyboardUsage;
    IPBKeyboardState keyboardState;
    uint64_t keyboardEpoch;
    NSInteger hostClipboardCount;
    BOOL pasteFromHost,fromMacro;
} Event;

static inline bool isScroll(Kind kind){ return kind>=ScrollPrecise && kind<=ScrollEnd; }
static inline bool isEnd(Event e){
    return e.kind==Up || (isScroll(e.kind) && e.scroll.ends) ||
        (e.kind==KeyboardState && ipbKeyboardEmpty(e.keyboardState));
}

// Caller serializes these operations. Capacity excludes the one job owned
// by the worker, but its clipboard bytes count against the same budget.
enum { PendingLimit=64 };
typedef struct { Event event; NSData *text; } InputJob;
typedef struct {
    InputJob items[PendingLimit];
    unsigned head,count;
    NSUInteger bytes,activeBytes;
    bool running;
} InputQueue;
typedef enum { InputAccepted, InputFull, InputTextFull } Admission;

// Under backpressure, prefer the last sample over a long trail of stale
// motion. Never cross a gesture, key, phase or contact boundary. Relative
// scroll samples are intentionally not summed into a jump on reconnection.
static inline bool inputReplacesMotion(Event old,Event next){
    if(old.generation!=next.generation || old.gesture!=next.gesture ||
       old.kind!=next.kind || old.mode!=next.mode) return false;
    if(next.kind==Move) return true;
    if(next.kind!=ScrollPrecise || old.scroll.starts || next.scroll.starts ||
       old.scroll.ends || next.scroll.ends) return false;
    return old.scroll.phase==next.scroll.phase && old.scroll.momentum==next.scroll.momentum &&
           (next.scroll.phase==2 || next.scroll.momentum==1);
}

static inline Admission inputPush(InputQueue *q,Event event,NSData *text,NSUInteger limit){
    if(q->count>=8 && !text){
        InputJob *last=&q->items[(q->head+q->count-1)%PendingLimit];
        if(!last->text && inputReplacesMotion(last->event,event)){
            last->event=event;
            return InputAccepted;
        }
    }
    if(q->count==PendingLimit) return InputFull;
    if(text.length>limit-q->bytes) return InputTextFull;
    unsigned tail=(q->head+q->count)%PendingLimit;
    q->items[tail]=(InputJob){event,text};
    q->bytes+=text.length;
    q->count++;
    return InputAccepted;
}

// The worker calls this only after the previous job (including any
// asynchronous clipboard transfer and final key-up) has completed.
static inline bool inputAdvance(InputQueue *q,InputJob *out){
    q->bytes-=q->activeBytes;
    q->activeBytes=0;
    if(!q->count){ q->running=false; return false; }
    *out=q->items[q->head];
    q->items[q->head]=(InputJob){0};
    q->head=(q->head+1)%PendingLimit;
    q->count--;
    q->activeBytes=out->text.length;
    return true;
}

// Replay waits for an idle worker before every event. If the worker has
// not taken ownership yet, withdraw that event without disturbing its
// dispatch reservation or any outstanding text. A queued UP must still run.
static inline bool inputWithdrawMacro(InputQueue *q){
    if(q->count!=1) return false;
    InputJob *job=&q->items[q->head];
    if(!job->event.fromMacro || job->text || isEnd(job->event)) return false;
    *job=(InputJob){0};
    q->count=0;
    return true;
}

// Cmd-V resolves the host clipboard only when it reaches the head.
static inline bool inputReservePaste(InputQueue *q,NSUInteger length,NSUInteger limit){
    if(!length || q->activeBytes || length>limit-q->bytes) return false;
    q->activeBytes=length;
    q->bytes+=length;
    return true;
}
