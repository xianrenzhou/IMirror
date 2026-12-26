#pragma once
#import "InputSender.h"

void mirrorSubmitEvent(MirrorInputState *input,Event event,NSData *text);
void mirrorSubmit(MirrorInputState *input,Kind kind,uint64_t gesture,uint64_t generation,double x,double y,double submitted);
void mirrorReleaseScroll(MirrorInputState *input,double submitted);
void mirrorReleaseMouse(MirrorInputState *input,double submitted);
void mirrorReleaseKeyboard(MirrorInputState *input,BOOL invalidate);
void mirrorReleaseAll(MirrorInputState *input);
void mirrorReleaseTransitionGestures(MirrorInputState *input);
