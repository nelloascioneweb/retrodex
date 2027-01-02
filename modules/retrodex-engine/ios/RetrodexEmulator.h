// GBA / GB / GBC and DS games on iPhone: a small libretro frontend for the
// mGBA and melonDS DS cores (built by .github/workflows/emulators-ios.yml),
// the iOS twin of the Android HandheldActivity.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface RetrodexEmulator : NSObject
/// The window of the app, or of the game over it.
+ (nullable UIWindow *)appWindow;

/// True when both cores are inside the app.
+ (BOOL)coresInstalled;

/// True while a game is running.
@property (class, readonly) BOOL isRunning;

/// True also while the last game is still closing: another one cannot start.
@property (class, readonly) BOOL isBusy;

/// The picture filters there are, by name ("none" first), and the player's.
@property (class, readonly) NSArray<NSString *> *filters;
@property (class, copy) NSString *filter;
/// "Filter", or "Filter: " and the one in use, for a game's menu.
@property (class, readonly) NSString *filterTitle;
/// The list of the filters, over a game that goes on. `picked` runs when one is
/// chosen (it is `filter` already), `closed` after "Back to the game".
+ (UIView *)filterPageOver:(UIView *)game picked:(void (^)(void))picked closed:(void (^)(void))closed;

/// Starts `rom` ("gba", "gb", "gbc" or "nds") full screen. `saveDir` holds
/// the cartridge save (game.sav) and the save states. Returns NO (with a
/// reason) when the game cannot start. `completion` runs when the player
/// goes back to the Library.
+ (BOOL)launchRom:(NSString *)rom
           system:(NSString *)system
            title:(NSString *)title
          saveDir:(NSString *)saveDir
       completion:(void (^_Nullable)(void))completion
            error:(NSString *_Nullable *_Nullable)error;

/// "Button and screen layout" from the Settings, without a game: the page of
/// the games of `kind` ("rpg", "gba" or "ds") over a sample picture, as it
/// opens from a game's menu. `upright` is the player's choice in the Settings
/// (a DS game turns with the phone). `completion` runs when the page closes.
/// Returns NO while a game runs.
+ (BOOL)openPadSetup:(NSString *)kind upright:(BOOL)upright completion:(void (^_Nullable)(void))completion;

@end

NS_ASSUME_NONNULL_END
