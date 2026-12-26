#import "AudioPlayer.h"
#include "../Session/Clock.h"
#include <stdatomic.h>
#include <arpa/inet.h>
#include <unistd.h>
#import <CoreAudio/CoreAudio.h>
#import <AudioToolbox/AudioToolbox.h>
#include "AudioReports.h"
#include "AudioPolicy.h"
#include "AudioContinuity.h"

// Decode on one bounded serial queue. The output thread only returns ownership
// of a slot. No microphone, disk capture or changes to system output volume.
typedef struct {
    AudioQueueBufferRef buffer;
    atomic_bool busy;
    atomic_bool audible;
} PlaybackSlot;
typedef struct {
    uint8_t *data;
    UInt32 length,frames;
    AudioStreamPacketDescription packet;
} DecoderInput;

static struct {
    dispatch_source_t reader;
    dispatch_queue_t worker;
    AudioConverterRef decoder;
    AudioQueueRef output;
    PlaybackSlot slots[AudioSlotCount];
    AudioContinuity plan;
    uint64_t missing,decodeErrors,empty,resumed;
    unsigned peakDepth;
    double maxWait;
    struct in6_addr peer;
    int fd;
    uint16_t sourcePort;
    uint32_t source, sequence, receiver, lastSR;
    uint64_t submitted;
    atomic_uint_fast64_t played,decoded,dropped,signalPlayed;
    atomic_bool failed;
    _Atomic double lastDecoded,lastDecodedSignal,lastPlayedSignal;
    double lastReport, srTime;
    BOOL started, signal;
    UInt32 directFormat,partialFrames;
    int16_t partial[FramesPerPacket*2];
} audio={.fd=-1};

AudioSnapshot mirrorAudioSnapshot(void){
    return (AudioSnapshot){
        .decoded=atomic_load(&audio.decoded),.played=atomic_load(&audio.played),
        .dropped=atomic_load(&audio.dropped),.signalPlayed=atomic_load(&audio.signalPlayed),
        .lastDecoded=atomic_load(&audio.lastDecoded),.lastDecodedSignal=atomic_load(&audio.lastDecodedSignal),
        .lastPlayedSignal=atomic_load(&audio.lastPlayedSignal),.failed=atomic_load(&audio.failed)
    };
}

bool mirrorAudioAvailable(void){ return audio.output && !atomic_load(&audio.failed); }

bool mirrorAudioSetVolume(int percent){
    return percent>=0 && percent<=100 && audio.output &&
        AudioQueueSetParameter(audio.output,kAudioQueueParam_Volume,percent/100.f)==noErr;
}

static OSStatus decoderInput(AudioConverterRef ref,UInt32 *count,AudioBufferList *data,
                              AudioStreamPacketDescription **description,void *context) {
    DecoderInput *input=context;
    if(!input->length){ *count=0; return kAudioConverterErr_InvalidInputSize; }
    *count=1;
    data->mNumberBuffers=1;
    data->mBuffers[0]=(AudioBuffer){2,input->length,input->data};
    input->packet=(AudioStreamPacketDescription){0,input->frames?:FramesPerPacket,input->length};
    if(description) *description=&input->packet;
    input->length=0;
    return noErr;
}

static void completedAudio(void *context,AudioQueueRef output,AudioQueueBufferRef buffer) {
    PlaybackSlot *slot=buffer->mUserData;
    if(slot){
        if(atomic_load(&slot->audible)){
            atomic_store(&audio.lastPlayedSignal,nowSec());
            atomic_fetch_add_explicit(&audio.signalPlayed,1,memory_order_relaxed);
        }
        atomic_fetch_add(&audio.played,1);
        atomic_store(&slot->busy,false);
    }
}

static AudioStreamBasicDescription outputFormat(double rate){
    return (AudioStreamBasicDescription){.mFormatID=kAudioFormatLinearPCM,.mSampleRate=rate,
        .mChannelsPerFrame=2,.mFormatFlags=kLinearPCMFormatFlagIsSignedInteger|kAudioFormatFlagIsPacked,
        .mBitsPerChannel=16,.mBytesPerFrame=4,.mBytesPerPacket=4,.mFramesPerPacket=1};
}

static bool prepareOutput(AudioStreamBasicDescription pcm,bool wireless,int percent);

bool mirrorAudioPrepare(int fd,const char *peer,bool wireless,int percent){
    audio.fd=fd;
    if(fd<0 || inet_pton(AF_INET6,peer,&audio.peer)!=1) return false;
    AudioStreamBasicDescription encoded={.mFormatID=kAudioFormatMPEG4AAC_ELD,.mSampleRate=48000,
        .mChannelsPerFrame=2,.mFramesPerPacket=FramesPerPacket};
    AudioStreamBasicDescription pcm=outputFormat(48000);
    if(AudioConverterNew(&encoded,&pcm,&audio.decoder)) return false;
    return prepareOutput(pcm,wireless,percent);
}

bool mirrorAudioPrepareDirect(int percent){
    return prepareOutput(outputFormat(44100),false,percent);
}

static bool prepareOutput(AudioStreamBasicDescription pcm,bool wireless,int percent){
    if(AudioQueueNewOutput(&pcm,completedAudio,NULL,NULL,NULL,0,&audio.output)) return NO;
    audio.plan=mirrorAudioPlan(wireless);
    // A live cable handoff can expand the queue without replacing its output.
    for(unsigned i=0;i<AudioSlotCount;i++){
        PlaybackSlot *slot=&audio.slots[i];
        if(AudioQueueAllocateBuffer(audio.output,PCMBytes,&slot->buffer)) return NO;
        slot->buffer->mUserData=slot;
    }
    return mirrorAudioSetVolume(percent);
}

void mirrorAudioChangeRoute(bool wireless){
    if(!audio.worker || !mirrorAudioAvailable()) return;
    dispatch_async(audio.worker,^{ mirrorRetuneAudio(&audio.plan,wireless); });
}

static void queueAudio(const int16_t *samples,bool audible){
    // An empty running AudioQueue can consume every new packet immediately.
    // Stop only after all slots have returned. Pause retains the old
    // playback timeline and can drain a fresh prefill immediately.
    unsigned pending=(unsigned)(audio.submitted-atomic_load(&audio.played));
    if(!pending && audio.started){
        audio.empty++;
        OSStatus status=AudioQueueStop(audio.output,true);
        if(status){
            atomic_store(&audio.failed,true);
            NSLog(@"Mirror audio stop error %d",(int)status);
            return;
        }
        audio.started=NO;
    }
    PlaybackSlot *slot=NULL;
    for(unsigned i=0;i<audio.plan.capacity;i++){
        if(!atomic_exchange(&audio.slots[i].busy,true)){
            slot=&audio.slots[i];
            break;
        }
    }
    if(!slot){ audio.dropped++; audio.plan.discontinuity=true; return; }
    if(pending>audio.peakDepth) audio.peakDepth=pending;
    unsigned frames=mirrorWritePCM(&audio.plan,slot->buffer->mAudioData,samples,pending);
    atomic_store(&slot->audible,audible);
    slot->buffer->mAudioDataByteSize=frames*4;
    OSStatus err=AudioQueueEnqueueBuffer(audio.output,slot->buffer,0,NULL);
    if(err) atomic_store(&slot->busy,false);
    else audio.submitted++;
    // Refill from the current depth, not the lifetime submission count.
    if(!err && !audio.started && pending+1>=audio.plan.prefill){
        err=AudioQueueStart(audio.output,NULL);
        audio.started=!err;
        if(!err && audio.empty){
            audio.resumed++;
            if(audio.resumed<=3 || audio.resumed%50==0)
                NSLog(@"Mirror audio resumed=%llu prefill=%u decoded=%llu",
                      audio.resumed,pending+1,atomic_load(&audio.decoded));
        }
    }
    if(err){
        atomic_store(&audio.failed,true);
        NSLog(@"Mirror audio output error %d",(int)err);
    }
}

static void playDecoded(const int16_t *samples,double now){
    double previous=atomic_exchange(&audio.lastDecoded,now);
    if(previous && now-previous>audio.maxWait) audio.maxWait=now-previous;
    ++audio.decoded;
    bool audible=mirrorAudioHasSignal(samples,FramesPerPacket*2);
    if(audible) atomic_store(&audio.lastDecodedSignal,now);
    if(audible && !audio.signal){
        audio.signal=YES;
        NSLog(@"Mirror audio non-silent PCM received");
    }
    queueAudio(samples,audible);
    if(audio.decoded==100 || audio.decoded==2000 || audio.decoded%6000==0)
        NSLog(@"Mirror audio decoded=%llu played=%llu dropped=%llu missing=%llu errors=%llu empty=%llu resumed=%llu peak=%u maxWaitMs=%.1f",
            atomic_load(&audio.decoded),atomic_load(&audio.played),atomic_load(&audio.dropped),
            audio.missing,audio.decodeErrors,audio.empty,audio.resumed,audio.peakDepth,1000*audio.maxWait);
}

// AirPlay screen mirroring uses 44.1 kHz. A single reader owns this
// converter and feeds the same bounded PCM queue as the ordinary route.
static bool prepareDirectCodec(unsigned type){
    if(audio.decoder){AudioConverterDispose(audio.decoder); audio.decoder=NULL;}
    audio.directFormat=0;
    audio.partialFrames=0;
    audio.plan.discontinuity=true;
    if(type!=8 && type!=2 && type!=1) return false;
    if(type!=1){
        AudioStreamBasicDescription encoded={.mFormatID=type==8?kAudioFormatMPEG4AAC_ELD:kAudioFormatAppleLossless,
            .mSampleRate=44100,.mChannelsPerFrame=2,.mFramesPerPacket=type==8?480:352};
        AudioStreamBasicDescription pcm=outputFormat(44100);
        if(AudioConverterNew(&encoded,&pcm,&audio.decoder)) return false;
        if(type==2){
            const uint8_t cookie[]={0,0,1,96,0,16,40,10,14,2,0,255,0,0,0,0,0,0,0,0,0,0,172,68};
            if(AudioConverterSetProperty(audio.decoder,kAudioConverterDecompressionMagicCookie,sizeof cookie,cookie)) return false;
        }
    }
    audio.directFormat=type;
    NSLog(@"IMirror direct audio format=%u sampleRate=44100",type);
    return true;
}

void mirrorAudioDirectPacket(unsigned type,NSData *data){
    if(!mirrorAudioAvailable() || !data.length || data.length>65536) return;
    if(type!=audio.directFormat && !prepareDirectCodec(type)){
        NSLog(@"IMirror direct audio unavailable format=%u",type);
        atomic_store(&audio.failed,true);
        return;
    }
    const int16_t *source=data.bytes;
    int16_t samples[FramesPerPacket*2];
    UInt32 frames=(UInt32)(data.length/4);
    if(type!=1){
        frames=type==8?480:352;
        DecoderInput input={.data=(uint8_t *)data.bytes,.length=(UInt32)data.length,.frames=frames};
        AudioBufferList pcm={.mNumberBuffers=1,.mBuffers={{2,PCMBytes,samples}}};
        OSStatus result=AudioConverterFillComplexBuffer(audio.decoder,decoderInput,&input,&frames,&pcm,NULL);
        if(result || !frames || frames>FramesPerPacket || pcm.mBuffers[0].mDataByteSize!=frames*4){
            if(!audio.decodeErrors++) NSLog(@"IMirror direct audio decoder error %d",(int)result);
            audio.dropped++;audio.plan.discontinuity=true;
            AudioConverterReset(audio.decoder);
            return;
        }
        source=samples;
    }
    while(frames){
        unsigned take=MIN(frames,FramesPerPacket-audio.partialFrames);
        memcpy(audio.partial+2*audio.partialFrames,source,take*4);
        audio.partialFrames+=take;
        if(audio.partialFrames==FramesPerPacket){
            playDecoded(audio.partial,nowSec());
            audio.partialFrames=0;
        }
        source+=2*take;frames-=take;
    }
}

// Receiver reports are sent only to the endpoint that sent RTP from the
// selected device, never to a host supplied by an incoming control packet.
static void receiveAudio(void) {
    for(int i=0;i<32;i++){
        uint8_t bytes[4096];
        struct sockaddr_in6 remote={0};
        socklen_t length=sizeof remote;
        ssize_t size=recvfrom(audio.fd,bytes,sizeof bytes,MSG_DONTWAIT,(struct sockaddr*)&remote,&length);
        if(size<0) return;
        AudioPacket packet;
        if(size==sizeof bytes || remote.sin6_family!=AF_INET6 || !remote.sin6_port ||
           !IN6_ARE_ADDR_EQUAL(&remote.sin6_addr,&audio.peer) ||
           size<12 || atomic_load(&audio.failed)) continue;
        double now=nowSec();
        if(!parseAudioPacket(bytes,size,&packet)){
            if(size>=28 && bytes[0]>>6==2 && bytes[1]==200 && remote.sin6_port==audio.sourcePort &&
               !memcmp(bytes+4,&audio.source,sizeof audio.source)){
                memcpy(&audio.lastSR,bytes+10,4);
                audio.srTime=now;
            }
            continue;
        }
        if(!audio.sourcePort){
            audio.sourcePort=remote.sin6_port;
            audio.source=packet.source;
            audio.sequence=packet.sequence;
        }else{
            if(remote.sin6_port!=audio.sourcePort || audio.source!=packet.source) continue;
            int16_t delta=(int16_t)(packet.sequence-(uint16_t)audio.sequence);
            if(delta<=0) continue;
            if(delta>1){
                audio.missing+=delta-1;
                audio.plan.discontinuity=true;
                AudioConverterReset(audio.decoder);
            }
            audio.sequence+=delta;
        }
        if(now-audio.lastReport>=.5){
            uint32_t report[13];
            makeAudioReport(report,audio.receiver,audio.source,audio.sequence,audio.lastSR,
                            audio.srTime?(uint32_t)((now-audio.srTime)*65536):0);
            sendto(audio.fd,report,sizeof report,MSG_DONTWAIT,(struct sockaddr*)&remote,sizeof remote);
            audio.lastReport=now;
        }
        int16_t samples[FramesPerPacket*2];
        DecoderInput input={.data=packet.payload,.length=(UInt32)packet.length};
        AudioBufferList pcm={.mNumberBuffers=1,.mBuffers={{2,PCMBytes,samples}}};
        UInt32 frames=FramesPerPacket;
        OSStatus result=AudioConverterFillComplexBuffer(audio.decoder,decoderInput,&input,&frames,&pcm,NULL);
        if(result || frames!=FramesPerPacket || pcm.mBuffers[0].mDataByteSize!=PCMBytes){
            if(!audio.decodeErrors++) NSLog(@"Mirror audio decode error %d",(int)result);
            audio.dropped++;
            audio.plan.discontinuity=true;
            AudioConverterReset(audio.decoder);
            continue;
        }
        playDecoded(samples,now);
    }
}

void mirrorAudioStop(void){
    if(audio.reader){
        dispatch_source_cancel(audio.reader);
        dispatch_sync(audio.worker,^{});
        audio.reader=nil;
    } else if(audio.fd>=0) close(audio.fd);
    audio.fd=-1;
    if(audio.output){
        AudioQueueStop(audio.output,true);
        AudioQueueDispose(audio.output,true);
        audio.output=NULL;
    }
    if(audio.decoder){ AudioConverterDispose(audio.decoder); audio.decoder=NULL; }
    audio.worker=nil;
}

bool mirrorAudioStart(NSData *offer){
    if(!localAudioSource(offer,&audio.receiver)) audio.receiver=arc4random();
    int fd=audio.fd;
    audio.worker=dispatch_queue_create("local.mirror.audio",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INTERACTIVE,0));
    audio.reader=dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,fd,0,audio.worker);
    if(!audio.reader) return NO;
    dispatch_source_set_event_handler(audio.reader,^{ @autoreleasepool { receiveAudio(); } });
    dispatch_source_set_cancel_handler(audio.reader,^{ close(fd); });
    dispatch_resume(audio.reader);
    return YES;
}

bool mirrorSystemAudible(void){
    UInt32 size;
    Float32 level;
    AudioDeviceID device=kAudioObjectUnknown;
    AudioObjectPropertyAddress a={kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,
                                  kAudioObjectPropertyElementMain};
    size=sizeof device;
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,0,NULL,&size,&device) || !device) return false;
    // Some external outputs have no software mute or volume control.
    a.mScope=kAudioObjectPropertyScopeOutput;
    a.mSelector=kAudioDevicePropertyMute;
    UInt32 muted=0;
    size=sizeof muted;
    if(AudioObjectHasProperty(device,&a) &&
       (AudioObjectGetPropertyData(device,&a,0,NULL,&size,&muted) || muted)) return false;
    a.mSelector=kAudioDevicePropertyVolumeScalar;
    size=sizeof level;
    return !AudioObjectHasProperty(device,&a) ||
        (!AudioObjectGetPropertyData(device,&a,0,NULL,&size,&level) && level>0);
}

bool mirrorOutputReady(void){
    UInt32 running=0,size=sizeof running;
    if(!audio.output || AudioQueueGetProperty(audio.output,kAudioQueueProperty_IsRunning,&running,&size)
       || !running) return false;
    Float32 level=0;
    if(AudioQueueGetParameter(audio.output,kAudioQueueParam_Volume,&level) || level<=0) return false;
    return mirrorSystemAudible();
}
