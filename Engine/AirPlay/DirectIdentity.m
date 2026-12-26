#import "DirectIdentity.h"
#include <sys/stat.h>
#include <unistd.h>

@implementation IMDirectIdentity
+ (instancetype)forDevice:(NSString *)identifier {
    NSURL *support=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [[self alloc] initWithIdentifier:identifier root:[support URLByAppendingPathComponent:@"IMirror/AirPlay" isDirectory:YES]];
}
- (instancetype)initWithIdentifier:(NSString *)identifier root:(NSURL *)root {
    NSString *uuid=identifier.length?[[NSUUID alloc] initWithUUIDString:identifier].UUIDString:nil;
    if(!uuid || !root.isFileURL) return nil;
    if((self=[super init])){
        _directory=[root URLByAppendingPathComponent:uuid isDirectory:YES];
        NSString *pref=[@"MirrorAirPlayLabel." stringByAppendingString:uuid];
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        NSString *label=[prefs stringForKey:pref];
        if(!label || [label rangeOfString:@"^IMirror [0-9]{4}$" options:NSRegularExpressionSearch].location==NSNotFound){
            NSMutableSet *used=[NSMutableSet set];
            [prefs.dictionaryRepresentation enumerateKeysAndObjectsUsingBlock:^(NSString *name,id value,BOOL *stop){
                if([name hasPrefix:@"MirrorAirPlayLabel."]) [used addObject:value];
            }];
            for(int i=0;i<64;i++){
                label=[NSString stringWithFormat:@"IMirror %04u",arc4random_uniform(10000)];
                if(![used containsObject:label]) break;
            }
            [prefs setObject:label forKey:pref];
        }
        _label=label;
    }
    return self;
}
- (BOOL)privateDirectory {
    struct stat st;
    return !lstat(_directory.fileSystemRepresentation,&st) && S_ISDIR(st.st_mode) &&
        st.st_uid==getuid() && !(st.st_mode&077);
}
- (BOOL)prepare {
    if(![NSFileManager.defaultManager createDirectoryAtURL:_directory withIntermediateDirectories:YES
            attributes:@{NSFilePosixPermissions:@0700} error:nil] || !self.privateDirectory) return NO;
    [_directory setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    return YES;
}
- (BOOL)rememberClient:(NSData *)key {
    if(!self.privateDirectory || key.length<1 || key.length>128 || memchr(key.bytes,0,key.length)) return NO;
    NSURL *file=[_directory URLByAppendingPathComponent:@"client.pub"];
    NSURL *temp=[_directory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if(![NSFileManager.defaultManager createFileAtPath:temp.path contents:key attributes:@{NSFilePosixPermissions:@0600}]) return NO;
    if(rename(temp.fileSystemRepresentation,file.fileSystemRepresentation)==0) return YES;
    unlink(temp.fileSystemRepresentation);
    return NO;
}
- (BOOL)hasPairing {
    if(!self.privateDirectory) return NO;
    return [NSFileManager.defaultManager fileExistsAtPath:[_directory URLByAppendingPathComponent:@"receiver.pem"].path] ||
           [NSFileManager.defaultManager fileExistsAtPath:[_directory URLByAppendingPathComponent:@"client.pub"].path];
}
- (BOOL)forget {
    if(!self.privateDirectory) return NO;
    BOOL ok=YES;
    for(NSString *name in @[@"client.pub",@"receiver.pem",@"receiver.id"]){
        if(unlink([_directory URLByAppendingPathComponent:name].fileSystemRepresentation) && errno!=ENOENT) ok=NO;
    }
    return ok;
}
@end
