#pragma once
#import <Foundation/Foundation.h>

// One playback pipeline per process. Prepare takes ownership of fd, even
// on failure. The session always calls stop after a preparation attempt.
bool mirrorAudioPrepare(int fd,const char *peer,bool wireless,int percent);
bool mirrorAudioPrepareDirect(int percent);
void mirrorAudioDirectPacket(unsigned type,NSData *data);
bool mirrorAudioStart(NSData *offer);
void mirrorAudioStop(void);
bool mirrorAudioAvailable(void);
bool mirrorAudioSetVolume(int percent);
void mirrorAudioChangeRoute(bool wireless);
bool mirrorOutputReady(void);
bool mirrorSystemAudible(void);

// Safe for any queue. No audio buffers leave the player.
typedef struct {
    uint64_t decoded,played,dropped,signalPlayed;
    double lastDecoded,lastDecodedSignal,lastPlayedSignal;
    bool failed;
} AudioSnapshot;
AudioSnapshot mirrorAudioSnapshot(void);
