// Read-only probe for one explicitly selected, already-paired USB device.
// Input is a UDID on stdin. Never enumerate identifiers to stdout, change
// the configuration, request pairing or open an audio input.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <unistd.h>
// Private MobileDevice ABI on macOS 27. Keep these declarations out of the app.
typedef void *Dev;
typedef struct {Dev device; uint32_t message;} Info;
typedef int32_t Res;
static Res (*AMDeviceNotificationSubscribe)(void(*)(Info *,void*),uint32_t,uint32_t,void*,void**);
static uint32_t (*AMDeviceGetInterfaceType)(Dev);
static CFStringRef (*AMDeviceCopyDeviceIdentifier)(Dev);
static Res (*AMDeviceConnect)(Dev),(*AMDeviceDisconnect)(Dev),(*AMDeviceIsPaired)(Dev),(*AMDeviceStartSession)(Dev),(*AMDeviceStopSession)(Dev);
static Res (*AMDeviceSecureStartService)(Dev,CFStringRef,CFDictionaryRef,void**);
static Res (*AMDServiceConnectionSendMessage)(void*,CFPropertyListRef,CFPropertyListFormat);
static Res (*AMDServiceConnectionReceiveMessage)(void*,CFPropertyListRef*,CFPropertyListFormat*);
static void (*AMDServiceConnectionInvalidate)(void*);
static NSString *target;
static int result=3;
static BOOL found;

// Only the selected device's USB attachment can start a session.
static void check(Info *entry,void *context){
    (void)context;
    Dev dev=entry->device;
    if(found||entry->message!=1||!dev||AMDeviceGetInterfaceType(dev)!=1) return;
    NSString *uid=CFBridgingRelease(AMDeviceCopyDeviceIdentifier(dev));
    if(!uid||[uid caseInsensitiveCompare:target]!=NSOrderedSame) return;
    found=YES;
    Res code=AMDeviceConnect(dev);
    if(code){printf("connect failed %d\n",code); return;}
    @try{
        if(AMDeviceIsPaired(dev)!=1){puts("device is unpaired");return;}
        if((code=AMDeviceStartSession(dev))){printf("session failed %d\n",code);return;}
        void *service=NULL;
        @try{
          code=AMDeviceSecureStartService(dev,CFSTR("com.apple.idamd"),NULL,&service);
          if(code||!service){printf("service failed %d\n",code);return;}
          code=AMDServiceConnectionSendMessage(service,(__bridge CFDictionaryRef)@{@"Configuration Inquiry":@YES},kCFPropertyListXMLFormat_v1_0);
          if(code){printf("inquiry failed %d\n",code);return;}
          CFPropertyListRef response=NULL;
          code=AMDServiceConnectionReceiveMessage(service,&response,NULL);
          id reply=CFBridgingRelease(response);
          if(code||![reply isKindOfClass:NSDictionary.class]){printf("reply failed %d\n",code);return;}
          id active=reply[@"IDAM Configuration Active"];
          if(!active || CFGetTypeID((__bridge CFTypeRef)active)!=CFBooleanGetTypeID()){puts("unknown status");return;}
          printf("paired USB device  IDAM active=%s\n",[active boolValue]?"yes":"no");
          result=0;
        }@finally{
          if(service)AMDServiceConnectionInvalidate(service);
          AMDeviceStopSession(dev);
        }
    }@finally{AMDeviceDisconnect(dev);}
}
int main(void){@autoreleasepool{
    char buf[128];
    if(isatty(STDIN_FILENO)){fputs("Pipe a single paired USB UDID on stdin.\n",stderr);return 1;}
    if(!fgets(buf,sizeof buf,stdin))return 1;
    if(getchar()!=EOF) {fputs("Select exactly one USB device.\n",stderr);return 1;}
    target=[[NSString stringWithUTF8String:buf] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF-"];
    if(target.length<10 || [target rangeOfCharacterFromSet:allowed.invertedSet].location!=NSNotFound) {
        fputs("Expected a single paired device UDID on stdin.\n",stderr);
        return 1;
    }
    void *fw=dlopen("/Library/Apple/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice",RTLD_NOW);
    if(!fw){fputs("MobileDevice unavailable.\n",stderr);return 2;}
#define GET(x) if(!(x=dlsym(fw,#x))) {puts(#x " missing");return 2;}
    GET(AMDeviceNotificationSubscribe) GET(AMDeviceGetInterfaceType) GET(AMDeviceCopyDeviceIdentifier)
    GET(AMDeviceConnect) GET(AMDeviceDisconnect) GET(AMDeviceIsPaired) GET(AMDeviceStartSession)
    GET(AMDeviceStopSession) GET(AMDeviceSecureStartService) GET(AMDServiceConnectionSendMessage)
    GET(AMDServiceConnectionReceiveMessage) GET(AMDServiceConnectionInvalidate)
    // Bound blocking service calls in this standalone process.
    alarm(10);
    void *sub=NULL;
    if(AMDeviceNotificationSubscribe(check,0,0,NULL,&sub))return 2;
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
    while(!found && deadline.timeIntervalSinceNow>0)CFRunLoopRunInMode(kCFRunLoopDefaultMode,.1,true);
    if(!found)puts("no matching USB device");
    return result;
}}
