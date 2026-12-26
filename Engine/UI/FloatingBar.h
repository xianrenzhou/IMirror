#pragma once
#import <AppKit/AppKit.h>

@protocol MirrorBarActions <NSObject>
- (void)showMore:(NSButton *)sender;
- (void)showMacros:(NSButton *)sender;
- (void)performControl:(id)sender;
@end

@interface MirrorBarPanel : NSPanel @end

@interface MirrorBar : NSView
@property(nonatomic,readonly) BOOL dragging;
@property(nonatomic) BOOL suspended;
@property(nonatomic,readonly) NSButton *speaker,*rotate,*home,*switcher;
@property(nonatomic,readonly) NSTextField *route;
- (instancetype)initWithTarget:(NSView<MirrorBarActions> *)target name:(NSString *)name closing:(BOOL (^)(void))closing;
- (BOOL)availableForWindow:(NSWindow *)parent;
- (BOOL)showForWindow:(NSWindow *)parent;
- (void)reposition;
- (void)hide;
- (void)deferHide:(NSTimeInterval)delay;
- (void)keepVisible;
- (void)beginDragAtScreenPoint:(NSPoint)cursor;
- (void)dragToScreenPoint:(NSPoint)cursor;
- (void)endDrag;
@end
