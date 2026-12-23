// "Button layout": the player drags the on-screen buttons where they are
// comfortable. A page over the game for RPG Maker, GBA and DS games alike;
// RetrodexPadLayout.h has the rules. The Android twin is
// com/mkxpz/gamepad/PadEditor.java, with the same words and behaviour.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
#include "RetrodexPadLayout.h"

NS_ASSUME_NONNULL_BEGIN

// The kinds of layout kept on this device.
extern NSString *const RetrodexPadRPG;
extern NSString *const RetrodexPadGBA;
extern NSString *const RetrodexPadDSPortrait;
extern NSString *const RetrodexPadDSLandscape;

// The saved positions of a kind; empty = every button where the app puts it.
std::string RetrodexPadSaved(NSString *kind);
void RetrodexPadSave(NSString *kind, const std::string &text);
// A text of this page, in the app's language.
NSString *RetrodexPadText(NSString *key);
// "Put the buttons back as they were?"; done runs once they are.
UIAlertController *RetrodexPadRestoreAlert(NSString *kind, void (^done)(void), void (^_Nullable cancelled)(void));

@interface RetrodexPadEditor : UIView
- (instancetype)initWithFrame:(CGRect)frame onClose:(void (^)(void))onClose;
// Opens on this layout (its buttons where the app puts them), or goes on with
// it after a turn: what is not saved yet waits. area: where the layout is in
// this view; touch: the DS touch screen (a button over it is allowed, with a note).
- (void)showKind:(NSString *)kind layout:(const retrodex::PadLayout &)layout area:(CGRect)area touch:(CGRect)touch;
#if TARGET_OS_SIMULATOR
// For .github/workflows/ios-check.yml: moves some buttons and saves.
- (void)runTest;
#endif
@end

NS_ASSUME_NONNULL_END
#endif
