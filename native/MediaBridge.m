// Copyright (c) 2026 Dio465. MIT License.
//
// Now Playing bridge loaded by /usr/bin/perl (see bridge.pl). The constructor
// runs inside perl, dlopens MediaRemote, and writes one JSON object per line.
// Commands (environment):
//   DN_COMMAND=stream          poll and print updates until killed
//   DN_COMMAND=get             print one update and exit
//   DN_COMMAND=send            DN_COMMAND_ID = MRCommand (0 play, 1 pause, 2 toggle, 4 next, 5 previous)
//   DN_COMMAND=seek            DN_SEEK_SECONDS = timeline position in seconds

#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef void (^DNInfoBlock)(NSDictionary *information);
typedef void (^DNPlayingBlock)(Boolean playing);
typedef void (^DNPidBlock)(int pid);
typedef void (*DNGetInfo)(dispatch_queue_t queue, DNInfoBlock completion);
typedef void (*DNGetPlaying)(dispatch_queue_t queue, DNPlayingBlock completion);
typedef void (*DNGetPID)(dispatch_queue_t queue, DNPidBlock completion);
typedef bool (*DNSendCommand)(int command, id userInfo);
typedef void (*DNSetElapsed)(double seconds);
typedef void (*DNRegister)(dispatch_queue_t queue);

static void *gFramework = NULL;
static DNGetInfo gGetInfo = NULL;
static DNGetPlaying gGetPlaying = NULL;
static DNGetPID gGetPID = NULL;
static DNSendCommand gSend = NULL;
static DNSetElapsed gSeek = NULL;
static DNRegister gRegister = NULL;

static NSString *gTitleKey = nil;
static NSString *gArtistKey = nil;
static NSString *gAlbumKey = nil;
static NSString *gDurationKey = nil;
static NSString *gElapsedKey = nil;
static NSString *gRateKey = nil;
static NSString *gArtworkKey = nil;
static NSString *gTimestampKey = nil;

static pthread_mutex_t gPublishLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t gWriteLock = PTHREAD_MUTEX_INITIALIZER;
static NSString *gLastTrackKey = nil;
static NSUInteger gLastArtworkHash = 0;
static volatile int gStreaming = 0;

static void dn_fail(const char *message) {
    fprintf(stderr, "dynamic-notch: %s\n", message);
    fflush(stderr);
    _exit(1);
}

static void dn_emit(NSDictionary *payload) {
    if (![NSJSONSerialization isValidJSONObject:payload]) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (data == nil) return;
    NSMutableData *line = [data mutableCopy];
    [line appendBytes:"\n" length:1];
    pthread_mutex_lock(&gWriteLock);
    const char *bytes = line.bytes;
    size_t left = line.length;
    while (left > 0) {
        ssize_t wrote = write(STDOUT_FILENO, bytes, left);
        if (wrote < 0) {
            if (errno == EINTR) continue;
            break;
        }
        bytes += wrote;
        left -= (size_t)wrote;
    }
    pthread_mutex_unlock(&gWriteLock);
}

static NSString *dn_key(const char *symbol) {
    void *sym = dlsym(gFramework, symbol);
    if (sym != NULL) {
        NSString *value = *(NSString *__unsafe_unretained *)sym;
        if (value != nil) return value;
    }
    return [NSString stringWithUTF8String:symbol];
}

static id dn_value(NSDictionary *info, NSString *key, const char *symbol) {
    if (info == nil) return nil;
    id value = key != nil ? info[key] : nil;
    if (value != nil) return value;
    return info[[NSString stringWithUTF8String:symbol]];
}

static double dn_double(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value doubleValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value doubleValue];
    return 0;
}

static void dn_publish(void) {
    pthread_mutex_lock(&gPublishLock);
    __block NSDictionary *info = nil;
    __block BOOL playing = NO;
    __block int pid = 0;
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    if (gGetInfo != NULL) {
        dispatch_group_enter(group);
        gGetInfo(queue, ^(NSDictionary *information) {
            info = information;
            dispatch_group_leave(group);
        });
    }
    if (gGetPlaying != NULL) {
        dispatch_group_enter(group);
        gGetPlaying(queue, ^(Boolean isPlaying) {
            playing = isPlaying ? YES : NO;
            dispatch_group_leave(group);
        });
    }
    if (gGetPID != NULL) {
        dispatch_group_enter(group);
        gGetPID(queue, ^(int value) {
            pid = value;
            dispatch_group_leave(group);
        });
    }
    dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));

    NSString *title = [dn_value(info, gTitleKey, "kMRMediaRemoteNowPlayingInfoTitle") description] ?: @"";
    if ([title isEqualToString:@"(null)"]) title = @"";
    NSString *artist = @"";
    NSString *album = @"";
    id artistValue = dn_value(info, gArtistKey, "kMRMediaRemoteNowPlayingInfoArtist");
    id albumValue = dn_value(info, gAlbumKey, "kMRMediaRemoteNowPlayingInfoAlbum");
    if ([artistValue isKindOfClass:[NSString class]]) artist = artistValue;
    if ([albumValue isKindOfClass:[NSString class]]) album = albumValue;

    double duration = dn_double(dn_value(info, gDurationKey, "kMRMediaRemoteNowPlayingInfoDuration"));
    double elapsed = dn_double(dn_value(info, gElapsedKey, "kMRMediaRemoteNowPlayingInfoElapsedTime"));
    double rate = dn_double(dn_value(info, gRateKey, "kMRMediaRemoteNowPlayingInfoPlaybackRate"));
    if (playing) {
        if (rate < 0.05) rate = 1;
    } else {
        rate = 0;
    }

    double timestamp = [NSDate date].timeIntervalSince1970;
    id stamp = dn_value(info, gTimestampKey, "kMRMediaRemoteNowPlayingInfoTimestamp");
    if ([stamp isKindOfClass:[NSDate class]]) {
        timestamp = [(NSDate *)stamp timeIntervalSince1970];
    }

    NSString *trackKey = [NSString stringWithFormat:@"%@|%@|%@", title, artist, album];
    BOOL trackChanged = gLastTrackKey == nil || ![gLastTrackKey isEqualToString:trackKey];
    NSData *artwork = nil;
    id artworkValue = dn_value(info, gArtworkKey, "kMRMediaRemoteNowPlayingInfoArtworkData");
    if ([artworkValue isKindOfClass:[NSData class]]) artwork = artworkValue;
    BOOL includeArtwork = trackChanged;
    if (!includeArtwork && artwork != nil && artwork.hash != gLastArtworkHash) includeArtwork = YES;

    NSMutableDictionary *payload = [NSMutableDictionary dictionary];
    payload[@"ok"] = @YES;
    payload[@"event"] = @"update";
    payload[@"title"] = title;
    payload[@"artist"] = artist;
    payload[@"album"] = album;
    payload[@"duration"] = @(duration);
    payload[@"elapsed"] = @(elapsed);
    payload[@"rate"] = @(rate);
    payload[@"playing"] = @(playing);
    payload[@"pid"] = @(pid);
    payload[@"timestamp"] = @(timestamp);
    if (includeArtwork) {
        if (artwork != nil && artwork.length > 0 && artwork.length <= 1500000) {
            payload[@"artwork"] = [artwork base64EncodedStringWithOptions:0];
            gLastArtworkHash = artwork.hash;
        } else {
            payload[@"artwork"] = @"";
            gLastArtworkHash = 0;
        }
    }
    gLastTrackKey = trackKey;
    dn_emit(payload);
    pthread_mutex_unlock(&gPublishLock);
}

static void dn_observe(NSString *name) {
    if (name.length == 0) return;
    [[NSNotificationCenter defaultCenter] addObserverForName:name
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(__unused NSNotification *note) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            dn_publish();
        });
    }];
}

static void dn_load(void) {
    gFramework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (gFramework == NULL) {
        const char *error = dlerror();
        fprintf(stderr, "dynamic-notch: MediaRemote unavailable: %s\n", error != NULL ? error : "dlopen failed");
        fflush(stderr);
        _exit(1);
    }
    gGetInfo = (DNGetInfo)dlsym(gFramework, "MRMediaRemoteGetNowPlayingInfo");
    gGetPlaying = (DNGetPlaying)dlsym(gFramework, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    gGetPID = (DNGetPID)dlsym(gFramework, "MRMediaRemoteGetNowPlayingApplicationPID");
    gSend = (DNSendCommand)dlsym(gFramework, "MRMediaRemoteSendCommand");
    gSeek = (DNSetElapsed)dlsym(gFramework, "MRMediaRemoteSetElapsedTime");
    gRegister = (DNRegister)dlsym(gFramework, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (gGetInfo == NULL || gSend == NULL || gSeek == NULL) {
        dn_fail("MediaRemote is missing the Now Playing symbols this bridge needs");
    }
    gTitleKey = dn_key("kMRMediaRemoteNowPlayingInfoTitle");
    gArtistKey = dn_key("kMRMediaRemoteNowPlayingInfoArtist");
    gAlbumKey = dn_key("kMRMediaRemoteNowPlayingInfoAlbum");
    gDurationKey = dn_key("kMRMediaRemoteNowPlayingInfoDuration");
    gElapsedKey = dn_key("kMRMediaRemoteNowPlayingInfoElapsedTime");
    gRateKey = dn_key("kMRMediaRemoteNowPlayingInfoPlaybackRate");
    gArtworkKey = dn_key("kMRMediaRemoteNowPlayingInfoArtworkData");
    gTimestampKey = dn_key("kMRMediaRemoteNowPlayingInfoTimestamp");
}

static void dn_stream(void) {
    gStreaming = 1;
    dn_emit(@{@"ok": @YES, @"event": @"ready"});
    if (gRegister != NULL) gRegister(dispatch_get_main_queue());
    void *infoName = dlsym(gFramework, "kMRMediaRemoteNowPlayingInfoDidChangeNotification");
    void *playName = dlsym(gFramework, "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification");
    if (infoName != NULL) dn_observe(*(NSString *__unsafe_unretained *)infoName);
    if (playName != NULL) dn_observe(*(NSString *__unsafe_unretained *)playName);

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        while (gStreaming) {
            dn_publish();
            usleep(800000);
        }
    });
    CFRunLoopRun();
}

static void dn_command(void) {
    const char *command = getenv("DN_COMMAND");
    if (command == NULL || command[0] == '\0') dn_fail("DN_COMMAND is not set");
    dn_load();

    if (strcmp(command, "stream") == 0) {
        dn_stream();
        return;
    }
    if (strcmp(command, "get") == 0) {
        dn_publish();
        _exit(0);
    }
    if (strcmp(command, "send") == 0) {
        const char *raw = getenv("DN_COMMAND_ID");
        if (raw == NULL) dn_fail("DN_COMMAND_ID is not set");
        int commandID = atoi(raw);
        gSend(commandID, nil);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, false);
        _exit(0);
    }
    if (strcmp(command, "seek") == 0) {
        const char *raw = getenv("DN_SEEK_SECONDS");
        if (raw == NULL) dn_fail("DN_SEEK_SECONDS is not set");
        double seconds = atof(raw);
        if (seconds < 0) seconds = 0;
        gSeek(seconds);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, false);
        _exit(0);
    }
    fprintf(stderr, "dynamic-notch: unknown DN_COMMAND '%s'\n", command);
    fflush(stderr);
    _exit(2);
}

__attribute__((constructor)) static void dn_bridge_main(void) {
    @autoreleasepool {
        dn_command();
    }
}
