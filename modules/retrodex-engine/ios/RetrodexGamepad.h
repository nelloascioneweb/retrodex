#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Posted when the player picks "Import saves" or "Export saves" in the
/// in-game menu. object = view controller to present from; userInfo
/// "action" = "import" or "export".
extern NSString *const RetrodexInGameMenuNotification;

/// On-screen gamepad over the game window (Nintendo-style, like Android).
@interface RetrodexGamepad : NSObject
+ (void)start;
/// Like start; once the game window is up, also hides the app's own window
/// (portrait only), so rotating an iPad can't turn the screen under the game.
+ (void)startHidingAppWindow:(nullable UIWindow *)appWindow;
// Turns the app on its side, then calls start.
+ (void)turn:(nullable UIWindowScene *)scene then:(void (^)(void))start;
+ (void)stop;
@end

NS_ASSUME_NONNULL_END
