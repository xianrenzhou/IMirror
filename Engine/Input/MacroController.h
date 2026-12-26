#pragma once
#import <AppKit/AppKit.h>
#import "ActionMacro.h"
#import "MacroShortcut.h"

@protocol IMMacroHost;

// All methods run on the main thread of one mirror window. The HID worker
// never needs to access AppKit or retain a macro.
@interface IMMacroController : NSObject <NSMenuItemValidation>
@property(nonatomic,readonly) IMActionMacro *recording;
@property(nonatomic,readonly) IMActionMacro *playing;
@property(nonatomic,readonly) NSMenu *menu;
- (instancetype)initWithStore:(IMMacroStore *)store host:(id<IMMacroHost>)host;
- (void)installIn:(NSMenu *)main controls:(NSMenuItem *)alias;
- (void)startRecording:(BOOL)includeKeys;
- (void)play:(IMActionMacro *)macro times:(NSInteger)times;
- (void)playOnce:(NSMenuItem *)sender;
- (void)stop:(id)sender;
- (void)discard:(id)sender;
- (void)editActions:(NSMenuItem *)sender;
- (BOOL)usedShortcut:(NSInteger)shortcut except:(IMActionMacro *)current;
- (BOOL)handleKey:(NSEvent *)event;
- (BOOL)handleFlags:(NSEvent *)event;
- (void)cancelModifierTap;
- (void)captureAcceptedEvent:(Event)event;
- (void)interrupt;
- (void)tickAt:(double)now;
- (void)placeBadge:(NSRect)content;
@end

@interface IMMacroController (Session)
- (instancetype)initWithStore:(IMMacroStore *)store;
@end
