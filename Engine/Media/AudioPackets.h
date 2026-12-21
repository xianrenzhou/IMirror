#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>
#include <arpa/inet.h>

// The negotiated iPad system output is one 10 ms AAC-ELD access unit per RTP
// packet. RTP and RTCP share a port. Never treat control packets as AAC.
typedef struct {
    uint8_t *payload;
    size_t length;
    uint16_t sequence;
    uint32_t source;
} AudioPacket;

static inline uint16_t networkShort(const uint8_t *bytes) {
    uint16_t u;
    memcpy(&u,bytes,sizeof u);
    return ntohs(u);
}

static inline bool parseAudioPacket(uint8_t *p,size_t length,AudioPacket *packet) {
    if(length<12 || p[0]>>6!=2 || (p[1]&127)!=101) return false;
    size_t offset=12+4*(p[0]&15);
    if(length<offset) return false;
    if(p[0]&16){
        if(length-offset<4) return false;
        offset+=4+4*networkShort(p+offset+2);
        if(length<offset) return false;
    }
    if(p[0]&32){
        size_t padding=p[length-1];
        if(!padding || padding>length-offset) return false;
        length-=padding;
    }
    if(length==offset) return false;
    *packet=(AudioPacket){.payload=p+offset,.length=length-offset,.sequence=networkShort(p+2)};
    memcpy(&packet->source,p+8,sizeof packet->source); // keep SSRC in network order
    return true;
}
