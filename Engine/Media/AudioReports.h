#pragma once
#import <Foundation/Foundation.h>
#include <zlib.h>
#include "AudioPackets.h"

// Read the receiver SSRC we advertised in our own AVConference audio offer.
// Its media blob is a compressed protobuf. Only accept the v1 audio prefix
// (message 3, scalar 1). Avoid unbounded decompression on format changes.
static inline bool localAudioSource(NSData *offer,uint32_t *receiver){
    id plist=[NSPropertyListSerialization propertyListWithData:offer options:NSPropertyListImmutable format:nil error:nil];
    if(![plist isKindOfClass:NSDictionary.class]) return false;
    NSData *blob=plist[@"avcMediaStreamNegotiatorMediaBlob"];
    if(![blob isKindOfClass:NSData.class]) return false;
    uint8_t data[4096];
    uLongf length=sizeof data;
    if(uncompress(data,&length,blob.bytes,blob.length)!=Z_OK || length<8 ||
       memcmp(data,"\x08\x01\x10\x01\x1a",5) || data[5]>length-6 || data[6]!=8) return false;
    uint32_t value=0;
    for(unsigned i=0;i<5 && i+1<data[5];i++){
        uint8_t byte=data[7+i];
        if(i==4 && byte>15) return false;
        value|=(uint32_t)(byte&127)<<(7*i);
        if(!(byte&128)){ *receiver=htonl(value); return true; }
    }
    return false;
}

// Compound RFC 3550 RR + SDES. Both SSRCs and LSR are in network order.
// The non-identifying CNAME remains local to this two-party tunnel.
static inline void makeAudioReport(uint32_t report[13],uint32_t receiver,uint32_t source,
                                   uint32_t sequence,uint32_t lastSR,uint32_t delay){
    uint32_t fields[13]={htonl(0x81c90007),receiver,source,0,htonl(sequence),0,lastSR,htonl(delay),
                         htonl(0x81ca0004),receiver,0,0,0};
    memcpy(report,fields,sizeof fields);
    memcpy((uint8_t*)report+40,"\x01\x06mirror",8);
}
