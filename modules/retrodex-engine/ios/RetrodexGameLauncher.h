// Starts the mkxp-z engine (SDL_main) on top of the React Native app.
#import <Foundation/Foundation.h>

@class UIWindow;

NS_ASSUME_NONNULL_BEGIN

@interface RetrodexGameLauncher : NSObject

/// True while a game is running.
@property (class, readonly) BOOL isRunning;

/// The player chose, in the Settings, to play with the phone upright: RPG Maker
/// and GBA games open that way (DS games turn with the phone as always). Set
/// before each start; read by whatever shows a game.
@property (class) BOOL upright;

/// The app's window stands again after a game played sideways. Asked until the
/// screen has turned: an iPad may let one request go by while it is still busy
/// with the game's window, and the Library stayed small in the middle.
+ (void)standUp:(nullable UIWindow *)window;

/// Sets an environment variable read by the engine (RETRODEX_*).
+ (void)setEngineEnv:(NSString *)name value:(nullable NSString *)value;

/// The player's picture filter (RetrodexEmulator.filter), in the game that runs or the next.
+ (void)useFilter;

/// Runs the game in `path` (the folder with Game.ini). Returns at once; the
/// engine then runs on the main thread until the game ends, and `completion`
/// gets the engine's exit code.
+ (BOOL)launchGameAtPath:(NSString *)path completion:(void (^_Nullable)(int code))completion;

@end

NS_ASSUME_NONNULL_END
