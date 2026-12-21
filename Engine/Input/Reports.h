// UniversalHID report layouts adapted from ipb 0.6.0 (LICENSE-ipb).
// Bytes are in little-endian order on the supported arm64 host. Keep payloads
// inline so a delayed send never borrows memory from a caller's stack.
#include <mach/mach_time.h>
#include "InputProtocol.h"
typedef struct { uint8_t data[MirrorMaxReportBytes]; } MirrorInputReport;
extern int MirrorSendReport(const void *,const uint8_t *,uint32_t);
extern int MirrorBarrier(const void *);
extern int MirrorTapButton(const void *,NSInteger,NSInteger);

static void reportBit(MirrorInputReport *r,unsigned bit) { r->data[bit/8] |= 1u << (bit%8); }
static MirrorInputReport keyboardReport(const uint32_t *usages,unsigned count) {
    MirrorInputReport r={{MirrorKeyboardReport}};
    for(unsigned i=0;i<count;i++) if(usages[i] && usages[i]<=0xe7) reportBit(&r,8+usages[i]);
    return r;
}
static void reportTime(uint8_t *dest) {
    uint64_t t=mach_absolute_time(); memcpy(dest,&t,sizeof t);
}
static double unit(double v) { return fmin(1,fmax(0,v)); }
static MirrorInputReport touchReport(double x,double y,bool down,int edge) {
    MirrorInputReport r={{MirrorTouchReport,1,1,down?0xc0:0}};
    uint16_t point[2]={(uint16_t)lround(unit(x)*65535),(uint16_t)lround(unit(y)*65535)};
    memcpy(r.data+4,point,sizeof point);
    if(edge>=0 && edge<4) {
        const unsigned directions[]={434,444,439,449};
        r.data[2]=5; r.data[3]|=2; r.data[40]=2;
        reportTime(r.data+45); reportBit(&r,429); reportBit(&r,directions[edge]);
    }
    return r;
}
static MirrorInputReport pointerReport(double x,double y) {
    MirrorInputReport r={{MirrorPointerReport}};
    int32_t point[2]={(int32_t)lround(unit(x)*65536),(int32_t)lround(unit(y)*65536)};
    memcpy(r.data+1,point,sizeof point); reportTime(r.data+11);
    return r;
}
static MirrorInputReport scrollReport(int x,int y,unsigned phase,unsigned momentum,double ax,double ay) {
    MirrorInputReport r={{MirrorScrollReport,phase,momentum,(uint8_t)x,(uint8_t)y}};
    int32_t accel[2]={(int32_t)fmax(INT32_MIN,fmin(INT32_MAX,round(ax*65536))),
                      (int32_t)fmax(INT32_MIN,fmin(INT32_MAX,round(ay*65536)))};
    memcpy(r.data+5,accel,sizeof accel); reportTime(r.data+13);
    return r;
}
