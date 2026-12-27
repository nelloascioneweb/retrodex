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
+ (void)stop;
/// "Button and screen layout" from the Settings, where no game runs: the same
/// buttons over a sample picture, with the page open on them. `upright` is
/// the player's choice in the Settings; `onClose` runs when the page closes.
+ (UIView *)setupViewUpright:(BOOL)upright onClose:(void (^)(void))onClose;
@end

NS_ASSUME_NONNULL_END
