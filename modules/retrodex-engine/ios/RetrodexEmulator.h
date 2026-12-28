// GBA / GB / GBC and DS games on iPhone: a small libretro frontend for the
// mGBA and melonDS DS cores (built by .github/workflows/emulators-ios.yml),
// the iOS twin of the Android HandheldActivity.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RetrodexEmulator : NSObject

/// True when both cores are inside the app.
+ (BOOL)coresInstalled;

/// True while a game is running.
@property (class, readonly) BOOL isRunning;

/// The picture filters there are, by name ("none" first), and the player's.
@property (class, readonly) NSArray<NSString *> *filters;
@property (class, copy) NSString *filter;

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
