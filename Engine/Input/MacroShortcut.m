#import "MacroShortcut.h"
#import "../Localization.h"
#import <Carbon/Carbon.h>

static const unsigned short functionKeys[]={
    122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90
};
static unsigned functionNumber(unsigned short code){
    for(unsigned i=0;i<sizeof functionKeys/sizeof *functionKeys;i++) if(functionKeys[i]==code) return i+1;
    return 0;
}
NSEventModifierFlags IMModifierForKey(unsigned short code){
    switch(code){
        case 54: case 55: return NSEventModifierFlagCommand;
        case 56: case 60: return NSEventModifierFlagShift;
        case 58: case 61: return NSEventModifierFlagOption;
        case 59: case 62: return NSEventModifierFlagControl;
        case 63: return NSEventModifierFlagFunction;
        default: return 0;
    }
}
NSInteger IMShortcut(unsigned short code,NSEventModifierFlags flags){
    flags &= IMShortcutFlags & ~IMModifierForKey(code);
    // AppKit sets Fn for arrows, navigation keys and function keys even on
    // keyboards with no physical Fn key. Keep F1–F12 from v1 working.
    if(functionNumber(code) || (code>=114 && code<=117) || code==119 ||
       code==121 || (code>=123 && code<=126)) flags &= ~NSEventModifierFlagFunction;
    return 1+(NSInteger)(flags|code);
}
NSEventModifierFlags IMShortcutModifiers(NSInteger shortcut){
    return shortcut?(shortcut-1)&IMShortcutFlags:0;
}
BOOL IMShortcutValid(NSInteger shortcut){
    return shortcut==0 || (shortcut>0 && shortcut==IMShortcut((unsigned short)(shortcut-1),IMShortcutModifiers(shortcut)));
}
NSInteger IMShortcutFromPreset(NSInteger preset){
    if(preset>=1 && preset<=12) return IMShortcut(functionKeys[preset-1],0);
    static const unsigned short digits[]={18,19,20,21,23,22,26,28,25};
    if(preset>=13 && preset<=21)
        return IMShortcut(digits[preset-13],NSEventModifierFlagOption|NSEventModifierFlagCommand);
    return 0;
}
NSInteger IMTrackModifier(IMModifierTracker *tracker,NSEvent *event){
    NSEventModifierFlags flags=event.modifierFlags & IMShortcutFlags;
    if(event.keyCode==57){ // Caps Lock changes once per toggle.
        *tracker=(IMModifierTracker){0};
        return IMShortcut(event.keyCode,flags);
    }
    NSEventModifierFlags own=IMModifierForKey(event.keyCode);
    if(!own) return 0;
    if(flags&own){
        if(!tracker->chord) tracker->candidate=IMShortcut(event.keyCode,flags);
        return 0;
    }
    NSInteger candidate=tracker->candidate;
    *tracker=(IMModifierTracker){.chord=flags!=0};
    return candidate;
}

static NSString *keyName(unsigned short code){
    unsigned fn=functionNumber(code);
    if(fn) return [NSString stringWithFormat:@"F%u",fn];
    NSEventModifierFlags modifier=IMModifierForKey(code);
    if(modifier && code!=63){
        BOOL left=code==55 || code==56 || code==58 || code==59;
        NSString *symbol=modifier==NSEventModifierFlagCommand?@"⌘":modifier==NSEventModifierFlagControl?@"⌃":
            modifier==NSEventModifierFlagShift?@"⇧":@"⌥";
        return [NSString stringWithFormat:left?MirrorText(@"Left %@"):MirrorText(@"Right %@"),symbol];
    }
    switch(code){
        case 36:return @"↩"; case 48:return @"⇥"; case 49:return MirrorText(@"Space");
        case 51:return @"⌫"; case 53:return @"Esc"; case 57:return @"⇪"; case 63:return @"fn";
        case 71:return @"⌧"; case 76:return @"⌤"; case 114:return @"Help"; case 115:return @"↖";
        case 116:return @"⇞"; case 117:return @"⌦"; case 119:return @"↘"; case 121:return @"⇟";
        case 123:return @"←"; case 124:return @"→"; case 125:return @"↓"; case 126:return @"↑";
    }
    // Use the current Mac layout for printable keys, including punctuation.
    TISInputSourceRef source=TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    CFDataRef layout=source?TISGetInputSourceProperty(source,kTISPropertyUnicodeKeyLayoutData):NULL;
    NSString *name=nil;
    if(layout && code<128){
        UniChar chars[8]; UniCharCount count=0; UInt32 dead=0;
        OSStatus status=UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(layout),
            code,kUCKeyActionDisplay,0,LMGetKbdType(),kUCKeyTranslateNoDeadKeysMask,&dead,8,&count,chars);
        if(!status && count && chars[0]>=32 && chars[0]!=127)
            name=[NSString stringWithCharacters:chars length:count].uppercaseString;
    }
    if(source) CFRelease(source);
    if(!name.length) return [NSString stringWithFormat:MirrorText(@"Key %u"),(unsigned)code];
    if((code>=65 && code<=92 && code!=72 && code!=73 && code!=74) || code==95)
        return [NSString stringWithFormat:MirrorText(@"Keypad %@"),name];
    return name;
}
NSString *IMShortcutName(NSInteger shortcut){
    if(!shortcut) return MirrorText(@"None");
    NSEventModifierFlags flags=IMShortcutModifiers(shortcut);
    return [NSString stringWithFormat:@"%@%@%@%@%@%@",
        flags&NSEventModifierFlagFunction?@"fn ":@"", flags&NSEventModifierFlagControl?@"⌃":@"",
        flags&NSEventModifierFlagOption?@"⌥":@"",flags&NSEventModifierFlagShift?@"⇧":@"",
        flags&NSEventModifierFlagCommand?@"⌘":@"",keyName((unsigned short)(shortcut-1))];
}
