#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Italian subtitles over a game in English, as Subtitles.java on Android: the
/// preload (RetrodexSubs in win32_wrap.rb) says which dialogue is on the
/// screen, the translator in a hidden web view (assets/subs) turns it into
/// Italian on the phone, and this class writes it over the picture. The game
/// is never changed. All on the main thread.
@interface RetrodexSubtitles : NSObject
+ (void)startForGame:(NSString *)path;
+ (void)stop;
/// Keeps the strip over the game's view and under the buttons.
+ (void)placeInWindow:(UIWindow *)window over:(UIView *)game under:(UIView *)pad;
/// Is the strip over this place of the window now?
+ (BOOL)covers:(CGRect)place;
/// The page of the settings, over the game.
+ (void)openSettingsFrom:(UIViewController *)controller;
@end

NS_ASSUME_NONNULL_END
