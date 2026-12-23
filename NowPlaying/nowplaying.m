// Follows and controls whatever plays on this Mac: a browser, a podcast app, or another device over AirPlay.
//
// macOS keeps a list of all that, but only tells its own programs. So Euphoria has one of those, perl, load this
// library (see App/MacNowPlaying.swift). It uses the private MediaRemote framework, looked up at runtime.
//
// It writes one line of JSON whenever something changes: every app that has a song, playing or paused. It reads one
// command a line: the app it is for, then toggle, next, previous, artwork, or seek and a number of seconds. The
// artwork comes back on a line of its own. It ends when its input does.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>

@interface NSObject (MediaRemote)
+ (id)localOrigin;
+ (id)localNowPlayingPlayerPath;
- (id)client;
- (NSString *)bundleIdentifier;
- (NSString *)parentApplicationBundleIdentifier;
- (NSString *)displayName;
- (id)initWithOrigin:(id)origin client:(id)client player:(id)player;
- (id)initWithPlayerPath:(id)path;
- (void)requestIsPlayingOnQueue:(dispatch_queue_t)queue completion:(void (^)(BOOL isPlaying, NSError *error))completion;
- (void)requestNowPlayingInfoOnQueue:(dispatch_queue_t)queue completion:(void (^)(id info, NSError *error))completion;
- (void)requestNowPlayingItemArtworkOnQueue:(dispatch_queue_t)queue completion:(void (^)(id artwork, NSError *error))completion;
- (void)sendCommand:(unsigned int)command options:(NSDictionary *)options queue:(dispatch_queue_t)queue completion:(void (^)(id result))completion;
- (NSData *)imageData;
@end

enum { toggle = 2, next = 4, previous = 5, changePosition = 24 }; // MediaRemote's own numbers

static Class request, playerPath;
static id origin;
static void (*getClients)(dispatch_queue_t, void (^)(NSArray *));
static NSString *positionOption;

/// An app that has something to play.
@interface Player : NSObject
@property id path;
@property NSString *app, *name, *song;
// Where the song was, and when. The times given can't be used as they are: over AirPlay a paused song is said to be
// moving, and a time given before a pause looks as if the pause had been played.
@property double place, rate, elapsed;
@property NSDate *since, *measured;
@end

@implementation Player
/// `rate` is 0 for a paused song, and above 1 for a podcast that is played faster.
- (double)moveTo:(double)elapsed measured:(NSDate *)measured rate:(double)rate duration:(double)duration isNew:(BOOL)isNew {
    NSDate *now = NSDate.date;
    double place = self.place;
    if (isNew || (measured && ![measured isEqual:self.measured])) place = elapsed + (measured ? rate * MAX(0, [now timeIntervalSinceDate:measured]) : 0);
    else if (elapsed != self.elapsed) place = elapsed;
    else place += self.rate * [now timeIntervalSinceDate:self.since];
    if (duration > 0) place = MIN(place, duration);
    self.since = now;
    self.measured = measured;
    self.elapsed = elapsed;
    self.rate = rate;
    return self.place = MAX(0, place);
}
@end

static NSMutableDictionary<NSString *, Player *> *players;
static BOOL isWaiting;

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), block);
}

static void tell(NSDictionary *message) {
    NSMutableData *line = [[NSJSONSerialization dataWithJSONObject:message options:0 error:nil] mutableCopy];
    [line appendBytes:"\n" length:1];
    if (write(STDOUT_FILENO, line.bytes, line.length) < 0) exit(0); // Euphoria has gone
}

/// A web page's sound comes from a part of the browser, which knows the browser it is in.
static NSString *appOf(id client) {
    NSString *whole = [client respondsToSelector:@selector(parentApplicationBundleIdentifier)] ? [client parentApplicationBundleIdentifier] : nil;
    return whole.length ? whole : [client bundleIdentifier];
}

/// What an app says about its song, or nil if it has none.
static NSDictionary *describe(Player *player, NSDictionary *info, BOOL isPlaying) {
    id (^value)(NSString *, Class) = ^id(NSString *name, Class kind) {
        id found = info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]];
        return [found isKindOfClass:kind] ? found : nil;
    };
    NSString *title = value(@"Title", NSString.class);
    if (!title.length) return nil;
    NSString *artist = value(@"Artist", NSString.class) ?: @"", *album = value(@"Album", NSString.class) ?: @"";
    double duration = [value(@"Duration", NSNumber.class) doubleValue], elapsed = [value(@"ElapsedTime", NSNumber.class) doubleValue];
    if (!isfinite(duration)) duration = 0; // a live stream has no end
    if (!isfinite(elapsed)) elapsed = 0;
    double rate = isPlaying ? [value(@"PlaybackRate", NSNumber.class) doubleValue] : 0;
    if (isPlaying && !(rate > 0)) rate = 1;

    NSString *song = [@[player.app, title, artist, album] componentsJoinedByString:@"\n"];
    double position = [player moveTo:elapsed measured:value(@"Timestamp", NSDate.class) rate:rate duration:duration isNew:![song isEqual:player.song]];
    player.song = song;
    return @{@"app": player.app, @"name": player.name, @"title": title, @"artist": artist, @"album": album,
             @"isPlaying": isPlaying ? @YES : @NO, @"duration": @(duration), @"position": @(position)};
}

static void report(void) {
    getClients(dispatch_get_main_queue(), ^(NSArray *clients) {
        NSMutableDictionary *found = [NSMutableDictionary new];
        NSMutableArray *songs = [NSMutableArray new];
        dispatch_group_t answers = dispatch_group_create();
        for (id client in clients) {
            NSString *app = appOf(client);
            if (!app.length || found[app]) continue;
            Player *player = players[app] ?: [Player new];
            player.app = app;
            player.name = [client displayName] ?: @"";
            player.path = [[playerPath alloc] initWithOrigin:origin client:client player:nil];
            found[app] = player;
            id ask = [[request alloc] initWithPlayerPath:player.path];
            dispatch_group_enter(answers);
            [ask requestIsPlayingOnQueue:dispatch_get_main_queue() completion:^(BOOL isPlaying, NSError *error) {
                [ask requestNowPlayingInfoOnQueue:dispatch_get_main_queue() completion:^(id info, NSError *error) {
                    NSDictionary *song = [info isKindOfClass:NSDictionary.class] ? describe(player, info, isPlaying) : nil;
                    if (song) [songs addObject:song];
                    dispatch_group_leave(answers);
                }];
            }];
        }
        players = found;
        dispatch_group_notify(answers, dispatch_get_main_queue(), ^{
            // The one macOS shows itself, for when several play at once.
            NSString *shown = appOf([[request localNowPlayingPlayerPath] client]) ?: @"";
            tell(@{@"songs": songs, @"shown": shown});
        });
    });
}

/// Artwork travels separately from the song, and can arrive a little later.
static void findArtwork(Player *player, NSString *song, int tries) {
    if (![song isEqual:player.song]) return;
    [[[request alloc] initWithPlayerPath:player.path] requestNowPlayingItemArtworkOnQueue:dispatch_get_main_queue() completion:^(id artwork, NSError *error) {
        NSData *picture = [artwork respondsToSelector:@selector(imageData)] ? [artwork imageData] : nil;
        if (picture.length && [song isEqual:player.song]) tell(@{@"song": song, @"artwork": [picture base64EncodedStringWithOptions:0]});
        else if (tries > 1) after(0.5, ^{ findArtwork(player, song, tries - 1); });
    }];
}

static void changed(void) {
    if (isWaiting) return; // several arrive together
    isWaiting = YES;
    after(0.1, ^{ isWaiting = NO; report(); });
}

static void obey(NSString *line) {
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    Player *player = players[words[0]];
    if (!player || words.count < 2) return;
    if ([words[1] isEqual:@"artwork"]) return findArtwork(player, player.song, 20);
    void (^press)(unsigned int, NSDictionary *) = ^(unsigned int command, NSDictionary *options) {
        [[[request alloc] initWithPlayerPath:player.path] sendCommand:command options:options queue:dispatch_get_main_queue() completion:^(id result) { changed(); }];
    };
    if ([words[1] isEqual:@"toggle"]) press(toggle, nil);
    else if ([words[1] isEqual:@"next"]) press(next, nil);
    else if ([words[1] isEqual:@"previous"]) press(previous, nil);
    else if ([words[1] isEqual:@"seek"] && words.count == 3) press(changePosition, @{positionOption: @(words[2].doubleValue)});
}

__attribute__((visibility("default"))) void euphoria_now_playing(void) { @autoreleasepool {
    void *library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    request = NSClassFromString(@"MRNowPlayingRequest");
    playerPath = NSClassFromString(@"MRPlayerPath");
    Class origins = NSClassFromString(@"MROrigin");
    void (*listen)(dispatch_queue_t) = library ? dlsym(library, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    getClients = library ? dlsym(library, "MRMediaRemoteGetNowPlayingClients") : NULL;
    CFStringRef *option = library ? dlsym(library, "kMRMediaRemoteOptionPlaybackPosition") : NULL;
    BOOL isComplete = listen && getClients && option && [origins respondsToSelector:@selector(localOrigin)]
        && [playerPath instancesRespondToSelector:@selector(initWithOrigin:client:player:)] && [request respondsToSelector:@selector(localNowPlayingPlayerPath)];
    for (NSString *name in @[@"initWithPlayerPath:", @"requestIsPlayingOnQueue:completion:", @"requestNowPlayingInfoOnQueue:completion:",
                             @"requestNowPlayingItemArtworkOnQueue:completion:", @"sendCommand:options:queue:completion:"]) {
        isComplete = isComplete && [request instancesRespondToSelector:NSSelectorFromString(name)];
    }
    if (!isComplete) {
        fprintf(stderr, "MediaRemote has changed in this macOS\n");
        exit(2);
    }
    origin = [origins localOrigin];
    positionOption = (__bridge NSString *)*option;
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
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC, NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, ^{ changed(); });
    dispatch_resume(timer);
    CFRunLoopRun();
} }
