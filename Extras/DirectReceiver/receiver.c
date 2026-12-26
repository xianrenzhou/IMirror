// SPDX-License-Identifier: GPL-3.0-only
// One PIN-protected UxPlay receiver. Binary stdout, EOF on stdin
// terminates the session. Never write protocol logs, media or keys to files.
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <errno.h>
#include "raop.h"

static pthread_mutex_t lock=PTHREAD_MUTEX_INITIALIZER;
static int channel;
static atomic_bool connected,admitted;
static const char *family;
static struct in6_addr source;
static bool haveSource;

static void output(const void *bytes,size_t len) {
    while (len) {
        ssize_t n=write(channel,bytes,len);
        if(n<=0) _exit(1);
        bytes=(const char *)bytes+n; len-=n;
    }
}
static void packet(unsigned char type,unsigned char value,const void *data,int len) {
    if(len<0 || len>16*1024*1024) _exit(2);
    uint32_t size=htonl((uint32_t)len);
    unsigned char header[8]={type,value,0,0};
    memcpy(header+4,&size,4);
    pthread_mutex_lock(&lock);
    output(header,sizeof header);
    if(len) output(data,len);
    pthread_mutex_unlock(&lock);
}
static void stopWith(unsigned code) { packet('E',code,NULL,0); _exit(0); }

// Match the IPv6 peer's zone and an address actually assigned to awdl0.
// Discovery includes infrastructure Wi-Fi. It must never carry this video.
int direct_accept(int fd,int video) {
    struct sockaddr_in6 remote={0},local={0};
    socklen_t n=sizeof remote;
    unsigned index=if_nametoindex("awdl0");
    if(!index || getpeername(fd,(void*)&remote,&n) || remote.sin6_family!=AF_INET6 ||
       remote.sin6_scope_id!=index || !IN6_IS_ADDR_LINKLOCAL(&remote.sin6_addr)) return 0;
    n=sizeof local;
    if(getsockname(fd,(void*)&local,&n) || local.sin6_family!=AF_INET6) return 0;
    struct ifaddrs *addresses=NULL;
    if(getifaddrs(&addresses)) return 0;
    bool match=false;
    for(struct ifaddrs *q=addresses;q;q=q->ifa_next) {
        if(!q->ifa_addr || q->ifa_addr->sa_family!=AF_INET6 || strcmp(q->ifa_name,"awdl0")) continue;
        struct in6_addr a=((struct sockaddr_in6*)q->ifa_addr)->sin6_addr;
        if(IN6_IS_ADDR_LINKLOCAL(&a) && IN6_IS_ADDR_LINKLOCAL(&local.sin6_addr) &&
           !memcmp(&a.s6_addr[4],&local.sin6_addr.s6_addr[4],12)) { match=true; break; }
    }
    freeifaddrs(addresses);
    if(!match) return 0;
    pthread_mutex_lock(&lock);
    if(!haveSource && !video){source=remote.sin6_addr;haveSource=true;}
    match=haveSource && IN6_ARE_ADDR_EQUAL(&source,&remote.sin6_addr);
    pthread_mutex_unlock(&lock);
    if(!match || (video && !admitted)) return 0;
    if(video && !atomic_exchange(&connected,true)) packet('D',1,NULL,0);
    return 1;
}
static void client(void *ctx,char *device,char *model,char *name,bool *allow) {
    *allow=model && !strncmp(model,family,strlen(family)) && name && strlen(name)<=512;
    if(!*allow) stopWith(3);
    packet('N',0,name,(int)strlen(name));
    admitted=true;
}
static void showCode(void *ctx,char *code) {
    if(code && strlen(code)==4 && !connected) packet('P',0,code,4);
}
// The parent sets a private, per-device working directory. UxPlay manages
// the keyfile. No PIN, hardware identifier of the sender or media is stored.
static int privateFile(const char *path) {
    struct stat st;
    return !lstat(path,&st) && S_ISREG(st.st_mode) && st.st_uid==geteuid() &&
           st.st_nlink==1 && !(st.st_mode & 077);
}
static bool receiverIdentity(unsigned char hw[6]) {
    struct stat st;
    umask(077);
    if(stat(".",&st) || !S_ISDIR(st.st_mode) || st.st_uid!=geteuid() || (st.st_mode&077)) return false;
    if(!lstat("receiver.pem",&st)){
        if(!privateFile("receiver.pem")) return false;
    }else if(errno!=ENOENT) return false;
    int fd=open("receiver.id",O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if(fd>=0){
        bool ok=privateFile("receiver.id") && !fstat(fd,&st) && st.st_size==6 && read(fd,hw,6)==6;
        close(fd);
        return ok;
    }
    if(errno!=ENOENT) return false;
    arc4random_buf(hw,6);hw[0]=(hw[0]&252)|2;
    fd=open("receiver.id",O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);
    if(fd<0) return false;
    bool ok=write(fd,hw,6)==6;
    close(fd);
    if(!ok) unlink("receiver.id");
    return ok;
}
static bool registered(void *ctx,const char *key) {
    if(!key || !*key || strlen(key)>128 || !privateFile("client.pub")) return false;
    int fd=open("client.pub",O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0) return false;
    char saved[129];
    ssize_t n=read(fd,saved,sizeof saved);
    close(fd);
    return n==(ssize_t)strlen(key) && !memcmp(saved,key,(size_t)n);
}
static void registration(void *ctx,const char *device,const char *key,const char *name) {
    if(admitted && key && *key && strlen(key)<=128) packet('K',0,key,(int)strlen(key));
}
static void nop(void *p){}
static void disconnect(void *p){if(connected) stopWith(1);}
static void reset(void *p,int reason){if(connected) stopWith(2);}
static void endVideo(void *p,reset_type_t reason){if(connected) stopWith(2);}
static void ignoreLog(void *p,int level,const char *line){}
static double volume(void *p){return -10.0;}
static void setVolume(void *p,float v){}
static void format(void *p,unsigned char *ct,unsigned short *spf,bool *screen,bool *media,uint64_t *fmt){}
static void active(void *p,bool running){}
static int size(void *p,video_codec_t codec,unsigned short w,unsigned short h,unsigned short x,
                unsigned short y,unsigned short width,unsigned short height){
    return (codec==VIDEO_CODEC_H264 || codec==VIDEO_CODEC_H265)?0:-1;
}
static void videoFrame(void *p,raop_ntp_t *ntp,video_decode_struct *d) {
    if(connected && d->data_len>0) packet('V',d->is_h265?2:1,d->data,d->data_len);
}
static void audioFrame(void *p,raop_ntp_t *ntp,audio_decode_struct *d) {
    if(connected && d->data_len>0 && d->data_len<=65536) packet('A',d->ct,d->data,d->data_len);
}
int main(int argc,char **argv) {
    struct rlimit noCore={0,0};setrlimit(RLIMIT_CORE,&noCore);
    if(argc!=3 || (strcmp(argv[2],"iPad") && strcmp(argv[2],"iPhone")) || strlen(argv[1])>60) return 1;
    family=argv[2];
    channel=dup(STDOUT_FILENO);
    if(channel<0 || !freopen("/dev/null","w",stdout) || !freopen("/dev/null","w",stderr)) return 1;
    signal(SIGPIPE,SIG_DFL);signal(SIGTERM,SIG_DFL);
    if(!if_nametoindex("awdl0")) stopWith(4);
    unsigned char hw[6];if(!receiverIdentity(hw)) stopWith(4);
    char mac[18];snprintf(mac,18,"%02X:%02X:%02X:%02X:%02X:%02X",hw[0],hw[1],hw[2],hw[3],hw[4],hw[5]);
    ntp_global_init();
    int err=0;
    dnssd_t *dns=dnssd_init(argv[1],(int)strlen(argv[1]),(char*)hw,6,1,&err);
    if(err || !dns) stopWith(4);
    dnssd_set_peer_to_peer(dns,1);
    dnssd_set_airplay_features(dns,0,0);
    dnssd_set_airplay_features(dns,4,0);
    dnssd_set_airplay_features(dns,42,1);
    dnssd_set_airplay_features(dns,27,1);
    raop_callbacks_t cb={.audio_process=audioFrame,.video_process=videoFrame,.video_pause=nop,
        .video_resume=nop,.conn_feedback=nop,.conn_reset=reset,.video_reset=endVideo,
        .video_set_codec_and_size=size,.conn_init=nop,.conn_destroy=disconnect,.audio_flush=nop,
        .video_flush=nop,.audio_set_volume=setVolume,.audio_set_client_volume=volume,
        .audio_get_format=format,.mirror_video_running=active,.report_client_request=client,
        .display_pin=showCode,.check_register=registered,.register_client=registration};
    raop_t *r=raop_init(&cb);
    if(!r) stopWith(4);
    raop_set_log_callback(r,ignoreLog,NULL);
    if(raop_init2(r,0,mac,"receiver.pem") || !privateFile("receiver.pem")) stopWith(4);
    // Advertise a widescreen external display. A tablet-shaped sink can
    // cause players to clip the bottom of the video before encoding it.
    // The sender still chooses the actual frame size for screen mirroring.
    raop_set_plist(r,"width",2560);raop_set_plist(r,"height",1440);
    raop_set_plist(r,"refreshRate",60);raop_set_plist(r,"maxFPS",60);
    raop_set_plist(r,"pin",0);
    unsigned short tcp[3]={},udp[3]={};
    raop_set_tcp_ports(r,tcp);raop_set_udp_ports(r,udp);
    unsigned short port=raop_get_port(r);
    raop_start_httpd(r,&port);raop_set_port(r,port);raop_set_dnssd(r,dns);
    if(!port || dnssd_register_raop(dns,port) || dnssd_register_airplay(dns,port)) stopWith(4);
    packet('R',1,NULL,0);
    for(;;){
        struct pollfd fds[3]={{STDIN_FILENO,POLLIN,0},{dnssd_get_service_fd(dns,0),POLLIN,0},
                              {dnssd_get_service_fd(dns,1),POLLIN,0}};
        if(poll(fds,3,-1)<0 || fds[0].revents) return 0;
        for(int i=0;i<2;i++) if(fds[i+1].revents && dnssd_process_service(dns,i)) stopWith(4);
    }
}
