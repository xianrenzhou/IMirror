// Optional three-minute timing trace. Only aggregate counts and elapsed times.
#include <os/log.h>
static void measure(Timing *h,double seconds){
    if(!isfinite(seconds) || seconds<0) return;
    unsigned ms=(unsigned)llround(fmin(seconds,60)*1000);
    h->bins[MIN(ms,200)]++;
    h->count++;
    h->peak=MAX(h->peak,ms);
}
static unsigned percentile(Timing *h,unsigned pct){
    if(!h->count) return 0;
    unsigned rank=(h->count*pct+99)/100;
    for(unsigned i=0;i<=200;i++){
        if(rank<=h->bins[i]) return i;
        rank-=h->bins[i];
    }
    return 200;
}
// Only called while opt-in timing is active. Read counters, never audio data.
static void reportPlaybackCounters(void){
    AudioSnapshot snapshot=mirrorAudioSnapshot();
    os_log(OS_LOG_DEFAULT, "Mirror playback decoded=%{public}llu played=%{public}llu dropped=%{public}llu signal=%{public}llu muted=%{public}d quarter=%{public}d width=%{public}d height=%{public}d",
           snapshot.decoded,snapshot.played,snapshot.dropped,
           snapshot.signalPlayed,mirror.sound.muted,ipbInterfaceQuarter(mirror.display.info,mirror.device.capabilities.interfaceRotation),
           (int)mirror.display.videoSize.width,(int)mirror.display.videoSize.height);
}
static void timingReport(void){
    if(!atomic_load(&mirror.trace.enabled)) return;
    double t=nowSec();
    if(mirror.trace.tick) measure(&mirror.trace.samples.tick,t-mirror.trace.tick); // main thread only
    mirror.trace.tick=t;
    if(t-mirror.trace.last<1.95) return;
    pthread_mutex_lock(&mirror.input.lock);
    pthread_mutex_lock(&mirror.frames.lock);
    __typeof__(mirror.trace.samples) s=mirror.trace.samples;
    memset(&mirror.trace.samples,0,sizeof mirror.trace.samples);
    uint64_t f=mirror.frames.received,n=mirror.frames.displayed,r=mirror.frames.replaced,d=mirror.frames.rejected;
    pthread_mutex_unlock(&mirror.frames.lock);
    pthread_mutex_unlock(&mirror.input.lock);
    char line[600];
    // All triplets are median / p95 / maximum in ms. P95 saturates at 200 ms.
#define TIMING_VALUES(h) percentile(&(h),50),percentile(&(h),95),(h).peak
    snprintf(line,sizeof line,
        "dt=%.2f frames=%llu/%llu skip=%llu/%llu busy=%u pts=%u/%u/%u rx=%u/%u/%u wait=%u/%u/%u submit=%u/%u/%u render=%u/%u/%u tick=%u/%u/%u inputs=%u queue=%u/%u/%u send=%u/%u/%u flush=%u/%u/%u",
        t-mirror.trace.last,f-mirror.trace.frames,n-mirror.trace.submitted,r-mirror.trace.replaced,d-mirror.trace.rejected,s.busy,
        TIMING_VALUES(s.pts),TIMING_VALUES(s.decoded),TIMING_VALUES(s.wait),TIMING_VALUES(s.shown),
        TIMING_VALUES(s.render),TIMING_VALUES(s.tick),s.send.count,TIMING_VALUES(s.queued),
        TIMING_VALUES(s.send),TIMING_VALUES(s.barrier));
#undef TIMING_VALUES
    os_log(OS_LOG_DEFAULT,"Mirror timing %{public}s",line);
    reportPlaybackCounters();
    mirror.trace.frames=f; mirror.trace.submitted=n; mirror.trace.replaced=r; mirror.trace.rejected=d; mirror.trace.last=t;
    if(@available(macOS 14.4,*)){
        [mirror.display.layer.sampleBufferRenderer loadVideoPerformanceMetricsWithCompletionHandler:^(AVVideoPerformanceMetrics *m){
            if(m) os_log(OS_LOG_DEFAULT,"Mirror renderer frames=%{public}ld dropped=%{public}ld corrupt=%{public}ld",
                (long)m.totalNumberOfFrames,(long)m.numberOfDroppedFrames,(long)m.numberOfCorruptedFrames);
        }];
    }
    if(t-mirror.trace.start>=180) atomic_store(&mirror.trace.enabled,false);
}
