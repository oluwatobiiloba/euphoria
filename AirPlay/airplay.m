// Follows and controls music that another device is playing on this Mac over AirPlay.
//
// Only macOS knows about that music, and it only tells its own programs. So Euphoria has one of those, perl,
// load this library (see App/AirPlay.swift). It uses the private MediaRemote framework, looked up at runtime.
//
// It writes one line of JSON whenever something changes: the song, {} when there is none, or the song's artwork.
// It reads one command a line: toggle, next, previous, or seek and a number of seconds. It ends when its input does.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>

@interface NSObject (MediaRemote)
+ (id)localNowPlayingPlayerPath;
+ (id)localNowPlayingItem;
+ (BOOL)localIsPlaying;
- (id)client;
- (NSString *)bundleIdentifier;
- (NSDictionary *)nowPlayingInfo;
- (id)initWithPlayerPath:(id)path;
- (void)requestNowPlayingItemArtworkOnQueue:(dispatch_queue_t)queue completion:(void (^)(id artwork, NSError *error))completion;
- (NSData *)imageData;
@end

enum { toggle = 2, next = 4, previous = 5 }; // MediaRemote's own numbers

static Class request;
static BOOL (*sendCommand)(int command, NSDictionary *options);
static void (*setElapsedTime)(double seconds);
static NSString *item; // the song whose artwork has been asked for
static BOOL isWaiting;

// Where the song was, and when. The sender's own times can't be used as they are: it says a paused song is moving,
// and a time it gave before a pause looks as if the pause had been played.
static double place;
static NSDate *since, *lastMeasured;
static double lastElapsed;
static BOOL wasPlaying;

static double follow(BOOL isNew, BOOL isPlaying, double elapsed, NSDate *measured, double duration) {
    NSDate *now = NSDate.date;
    BOOL isMeasured = isNew || (measured && ![measured isEqual:lastMeasured]);
    if (isMeasured) place = elapsed + (isPlaying && measured ? MAX(0, [now timeIntervalSinceDate:measured]) : 0);
    else if (elapsed != lastElapsed) place = elapsed;
    else if (wasPlaying) place += [now timeIntervalSinceDate:since];
    since = now;
    lastMeasured = measured;
    lastElapsed = elapsed;
    wasPlaying = isPlaying;
    if (duration > 0) place = MIN(place, duration);
    return place = MAX(0, place);
}

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), block);
}

static void tell(NSDictionary *message) {
    NSMutableData *line = [[NSJSONSerialization dataWithJSONObject:message options:0 error:nil] mutableCopy];
    [line appendBytes:"\n" length:1];
    if (write(STDOUT_FILENO, line.bytes, line.length) < 0) exit(0); // Euphoria has gone
}

static BOOL isAirPlay(id path) {
    return [[[path client] bundleIdentifier] isEqual:@"com.apple.airplay.receiver"];
}

/// Artwork travels separately from the song, and can arrive a little later.
static void findArtwork(NSString *song, int tries) {
    id path = [request localNowPlayingPlayerPath];
    if (![song isEqual:item] || !isAirPlay(path)) return;
    [[[request alloc] initWithPlayerPath:path] requestNowPlayingItemArtworkOnQueue:dispatch_get_main_queue() completion:^(id artwork, NSError *error) {
        NSData *picture = [artwork respondsToSelector:@selector(imageData)] ? [artwork imageData] : nil;
        if (picture.length && [song isEqual:item]) tell(@{@"item": song, @"artwork": [picture base64EncodedStringWithOptions:0]});
        else if (tries > 1) after(0.5, ^{ findArtwork(song, tries - 1); });
    }];
}

static void report(void) {
    NSDictionary *info = isAirPlay([request localNowPlayingPlayerPath]) ? [[request localNowPlayingItem] nowPlayingInfo] : nil;
    id (^value)(NSString *, Class) = ^id(NSString *name, Class kind) {
        id found = info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]];
        return [found isKindOfClass:kind] ? found : nil;
    };
    NSString *title = value(@"Title", NSString.class);
    if (!title.length) {
        item = nil;
        return tell(@{});
    }
    NSString *artist = value(@"Artist", NSString.class) ?: @"", *album = value(@"Album", NSString.class) ?: @"";
    double duration = [value(@"Duration", NSNumber.class) doubleValue], elapsed = [value(@"ElapsedTime", NSNumber.class) doubleValue];
    if (!isfinite(duration)) duration = 0; // a live stream has no end
    if (!isfinite(elapsed)) elapsed = 0;
    BOOL isPlaying = [request localIsPlaying];

    NSString *song = [@[title, artist, album] componentsJoinedByString:@"\n"];
    double position = follow(![song isEqual:item], isPlaying, elapsed, value(@"Timestamp", NSDate.class), duration);
    tell(@{@"item": song, @"title": title, @"artist": artist, @"album": album, @"isPlaying": isPlaying ? @YES : @NO, @"duration": @(duration), @"position": @(position)});
    if (![song isEqual:item]) {
        item = song;
        findArtwork(song, 20);
    }
}

static void changed(void) {
    if (isWaiting) return; // several arrive together
    isWaiting = YES;
    after(0.1, ^{ isWaiting = NO; report(); });
}

static void obey(NSString *line) {
    if (!isAirPlay([request localNowPlayingPlayerPath])) return; // never press another app's buttons
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    if ([words[0] isEqual:@"toggle"]) sendCommand(toggle, nil);
    else if ([words[0] isEqual:@"next"]) sendCommand(next, nil);
    else if ([words[0] isEqual:@"previous"]) sendCommand(previous, nil);
    else if ([words[0] isEqual:@"seek"] && words.count == 2) setElapsedTime(words[1].doubleValue);
    changed();
}

__attribute__((visibility("default"))) void euphoria_airplay(void) { @autoreleasepool {
    void *library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    request = NSClassFromString(@"MRNowPlayingRequest");
    void (*listen)(dispatch_queue_t) = library ? dlsym(library, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    sendCommand = library ? dlsym(library, "MRMediaRemoteSendCommand") : NULL;
    setElapsedTime = library ? dlsym(library, "MRMediaRemoteSetElapsedTime") : NULL;
    if (!request || !listen || !sendCommand || !setElapsedTime) {
        fprintf(stderr, "MediaRemote has changed in this macOS\n");
        exit(2);
    }
    listen(dispatch_get_main_queue());
    for (NSString *name in @[@"InfoDidChange", @"ApplicationIsPlayingDidChange", @"ApplicationDidChange"]) {
        [NSNotificationCenter.defaultCenter addObserverForName:[NSString stringWithFormat:@"kMRMediaRemoteNowPlaying%@Notification", name]
                                                        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { changed(); }];
    }

    NSMutableData *input = [NSMutableData new];
    dispatch_source_t commands = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(commands, ^{
        char bytes[512];
        ssize_t count = read(STDIN_FILENO, bytes, sizeof bytes);
        if (count <= 0) exit(0); // Euphoria has gone
        [input appendBytes:bytes length:count];
        for (;;) {
            NSRange end = [input rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, input.length)];
            if (end.location == NSNotFound) break;
            NSString *line = [[NSString alloc] initWithData:[input subdataWithRange:NSMakeRange(0, end.location)] encoding:NSUTF8StringEncoding];
            [input replaceBytesInRange:NSMakeRange(0, NSMaxRange(end)) withBytes:NULL length:0];
            if (line.length) obey(line);
        }
    });
    dispatch_resume(commands);

    // Catches what no notification announces.
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC, NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, ^{ report(); });
    dispatch_resume(timer);
    CFRunLoopRun();
} }
