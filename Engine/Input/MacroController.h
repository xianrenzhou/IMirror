#pragma once
#import <AppKit/AppKit.h>
#import "ActionMacro.h"
#import "MacroShortcut.h"

// All methods run on the main thread of one mirror window. The HID worker
// never needs to access AppKit or retain a macro.
@interface IMMacroController : NSObject <NSMenuItemValidation>
@property(nonatomic,readonly) IMActionMacro *recording;
@property(nonatomic,readonly) IMActionMacro *playing;
@property(nonatomic,readonly) NSMenu *menu;
- (instancetype)initWithStore:(IMMacroStore *)store;
- (BOOL)handleKey:(NSEvent *)event;
- (BOOL)handleFlags:(NSEvent *)event;
- (void)cancelModifierTap;
- (void)interrupt;
- (void)tickAt:(double)now;
- (void)placeBadge:(NSRect)content;
@end
