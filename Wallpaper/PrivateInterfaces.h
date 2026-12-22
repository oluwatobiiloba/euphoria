// Declarations for the private macOS interfaces the wallpaper needs. The classes themselves are looked up
// at runtime. Adapted from LiveWall (MIT); checked against macOS 27.4 (26D5036g).

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <bsm/libbsm.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSXPCConnection (CallerIdentity)
@property (nonatomic, readonly) audit_token_t auditToken;
@end

/// A layer tree that another process can show.
@interface CAContext : NSObject
@property (readonly) unsigned int contextId;
@property (retain, nullable) CALayer *layer;
+ (nullable CAContext *)remoteContext;
- (void)invalidate;
@end

typedef void (^ErrorReply)(NSError *_Nullable);
typedef void (^ObjectReply)(id _Nullable, NSError *_Nullable);

/// What the wallpaper can ask of macOS.
@protocol WallpaperExtensionProxyXPCProtocol <NSObject>
- (void)pingWithId:(nullable id)wallpaper;
- (void)updateSettingsViewModels:(nullable id)models reply:(ErrorReply)reply;
- (void)requestReadOnlyAccessTo:(nullable id)url reply:(void (^)(id _Nullable))reply;
- (void)invalidateSnapshotsWithReply:(ErrorReply)reply;
@end

/// What macOS asks of the wallpaper.
@protocol WallpaperExtensionXPCProtocol <NSObject>
- (void)acquireWithId:(nullable id)wallpaper request:(nullable id)request reply:(ObjectReply)reply;
- (void)updateWithId:(nullable id)wallpaper request:(nullable id)request reply:(ErrorReply)reply;
- (void)invalidateWithId:(nullable id)wallpaper reply:(ErrorReply)reply;
- (void)snapshotWithId:(nullable id)wallpaper reply:(ObjectReply)reply;
- (void)provideSettingsViewModelsWithContentTypes:(nullable id)types reply:(ObjectReply)reply;
- (void)addChoiceRequestWithChoiceRequest:(nullable id)request onBehalfOfProcess:(nullable id)process reply:(ObjectReply)reply;
- (void)removeChoiceRequestWithChoiceRequest:(nullable id)request reply:(ErrorReply)reply;
- (void)selectedChoicesDidChangeFor:(nullable id)choices reply:(ErrorReply)reply;
- (void)restoreSelectedChoicesFor:(nullable id)choices reply:(ErrorReply)reply; // new in macOS 27.4
- (void)invokeContextMenuActionWithMenuItemID:(nullable id)item groupItemID:(nullable id)group reply:(ErrorReply)reply;
- (void)isChoiceDownloadedWith:(nullable id)choice reply:(void (^)(BOOL, NSError *_Nullable))reply;
- (nullable id)downloadWithChoiceID:(nullable id)choice reply:(ErrorReply)reply;
- (void)pauseDownloadFor:(nullable id)choice reply:(ErrorReply)reply;
- (void)cancelDownloadFor:(nullable id)choice reply:(ErrorReply)reply;
- (void)resumeDownloadFor:(nullable id)choice reply:(ErrorReply)reply;
- (void)removeDownloadFor:(nullable id)choice reply:(ErrorReply)reply;
- (void)migrateSelectedChoiceFor:(nullable id)choice reply:(ObjectReply)reply;
- (void)migrateFrom:(nullable id)from to:(nullable id)to reply:(ErrorReply)reply;
- (void)skipShuffledContentWithId:(nullable id)wallpaper reply:(ErrorReply)reply;
- (void)canSkipShuffledContentWithId:(nullable id)wallpaper reply:(void (^)(BOOL, NSError *_Nullable))reply;
- (void)handleDebugRequestFor:(nullable id)request reply:(ObjectReply)reply;
- (void)handleNotificationWithNamed:(nullable id)name reply:(ErrorReply)reply;
@end

NS_ASSUME_NONNULL_END
