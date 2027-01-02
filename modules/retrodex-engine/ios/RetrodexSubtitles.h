#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Subtitles in the language of the app over a game in another one, as
/// Subtitles.java on Android: the preload (RetrodexSubs in win32_wrap.rb), or
/// RetrodexWords.h for GBA and DS games, says which dialogue is on the screen,
/// the translator in a hidden web view (assets/subs) turns it on the phone, and
/// this class writes it over the picture. The game is never changed. All on the
/// main thread.
@interface RetrodexSubtitles : NSObject
+ (void)startForGame:(NSString *)path;
+ (void)stop;
/// Keeps the strip over the game's view and under the buttons.
+ (void)placeInWindow:(UIWindow *)window over:(UIView *)game under:(UIView *)pad;
/// Is the strip over this place of the window now?
+ (BOOL)covers:(CGRect)place;
/// The same for the GBA and DS games, which say where their picture is.
+ (void)placeInView:(UIView *)view picture:(CGRect)picture under:(UIView *)pad;
/// Are the words of a GBA or DS game wanted now?
+ (BOOL)reading;
/// Those words, as RetrodexWords.h tells them; nil without a dialogue.
+ (void)say:(nullable NSString *)words fight:(BOOL)fight;
+ (void)names:(NSString *)names;
/// The page of the settings, over the game.
+ (void)openSettingsFrom:(UIViewController *)controller closed:(nullable void (^)(void))closed;
+ (NSString *)menuTitle;
/// The same page from the Library: from and to which language; "lookOnly" from the Settings.
+ (void)openMenuFrom:(UIViewController *)controller languages:(NSArray<NSString *> *)pair on:(BOOL)on lookOnly:(BOOL)only
             changed:(nullable void (^)(BOOL on))changed closed:(nullable void (^)(BOOL on))closed NS_SWIFT_NAME(openMenu(from:languages:on:lookOnly:changed:closed:));
@end

NS_ASSUME_NONNULL_END
