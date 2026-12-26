#pragma once
#import "MacroExecution.h"
#import "../UI/MacroEditor.h"

// Session services consumed by the menu/controller. The scheduler only
// receives IMMacroOutput, and the editor only receives IMMacroEditorSource.
@protocol IMMacroHost <IMMacroOutput,IMMacroEditorSource>
@property(nonatomic,readonly) NSString *deviceIdentifier;
@property(nonatomic,readonly) NSWindow *window;
@property(nonatomic,readonly) BOOL closing, canControl, hasScreen;
@property(nonatomic,readonly) BOOL pointerActive, keysHeld;
@property(nonatomic,readonly) NSInteger inputQuarter;
@property(nonatomic,readonly) CGSize portraitPoints;
@property(nonatomic,readonly) double clock;
- (void)prepareMacroInput;
- (void)finishLiveInput;
@end
