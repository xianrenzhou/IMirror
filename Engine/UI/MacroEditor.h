#pragma once
#import <AppKit/AppKit.h>
#import "../Input/MacroStep.h"

// A preview is requested only after explicitly enabling the editor checkbox.
// No queue, device, transport or media state is exposed to the editor.
@protocol IMMacroEditorSource <NSObject>
- (CGSize)editorSizeForQuarter:(NSInteger)quarter;
- (NSImage *)referenceForQuarter:(NSInteger)quarter size:(CGSize)size;
- (void)showSymbol:(NSString *)symbol message:(NSString *)message;
@end

typedef NS_ENUM(NSInteger, IMStepField) { IMWait, IMHold, IMStartX, IMStartY, IMEndX, IMEndY, IMScale };

@interface IMMacroCanvas : NSView
@property(nonatomic) CGSize screenSize; // device points, in display orientation
@property(nonatomic) CGFloat jitterRadius;
@property(nonatomic,strong) NSImage *backgroundImage;
@property(nonatomic,copy) NSArray<IMMacroStep *> *steps;
@property(nonatomic) NSInteger selectedIndex;
@property(nonatomic) BOOL enabled;
@property(nonatomic,copy) void (^onSelect)(NSInteger index);
@property(nonatomic,copy) void (^onEdit)(NSInteger index, CGPoint start, CGPoint end);
@property(nonatomic,copy) void (^onInsert)(CGPoint start, CGPoint end, BOOL drag);
@end

@interface IMMacroShortcutField : NSStackView
@property(nonatomic,readonly) NSInteger shortcut;
@property(nonatomic,copy) void (^onChange)(NSInteger);
@property(nonatomic,copy) NSString *invalidTitle,*emptyTitle;
@property(nonatomic) NSInteger resetValue;
@property(nonatomic,weak) NSButton *saveButton;
@property(nonatomic,copy) BOOL (^isTaken)(NSInteger);
- (instancetype)initWithShortcut:(NSInteger)value;
- (void)finishCapture;
- (void)captureEvent:(NSEvent *)event;
- (void)toggleCapture:(id)sender;
- (void)clear:(id)sender;
@end

@interface IMMacroRadiusControl : NSStackView
@property(nonatomic) double radius;
@property(nonatomic,copy) void (^onChange)(double);
- (instancetype)initWithRadius:(double)radius;
@end

@interface IMMacroStepEditor : NSWindowController <NSTableViewDataSource,NSTableViewDelegate,NSTextFieldDelegate>
- (instancetype)initWithMacro:(IMActionMacro *)macro;
- (void)presentIn:(NSWindow *)parent save:(BOOL (^)(IMActionMacro *))save;
- (instancetype)initWithMacro:(IMActionMacro *)macro source:(id<IMMacroEditorSource>)source;
- (void)moveDown:(id)sender;
- (void)moveUp:(id)sender;
- (void)duplicate:(id)sender;
- (void)insertTap:(id)sender;
- (void)deleteStep:(id)sender;
- (void)reset:(id)sender;
- (void)select:(NSInteger)index;
- (void)save:(id)sender;
- (void)backgroundChanged:(NSButton *)sender;
@end
