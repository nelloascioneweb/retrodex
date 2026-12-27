// "Button layout": the player drags the on-screen buttons where they are
// comfortable. A page over the game for RPG Maker, GBA and DS games alike;
// RetrodexPadLayout.h has the rules. The Android twin is
// com/mkxpz/gamepad/PadEditor.java, with the same words and behaviour.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
#include "RetrodexDsScreens.h"
#include "RetrodexPadLayout.h"

NS_ASSUME_NONNULL_BEGIN

// The kinds of layout kept on this device.
extern NSString *const RetrodexPadRPG;
extern NSString *const RetrodexPadGBA;
// The same games played with the phone upright: other places, kept apart.
extern NSString *const RetrodexPadRPGPortrait;
extern NSString *const RetrodexPadGBAPortrait;
extern NSString *const RetrodexPadDSPortrait;
extern NSString *const RetrodexPadDSLandscape;
// Where the two screens of a DS kind, or the picture of an upright one, are
// kept, beside its buttons.
NSString *RetrodexPadScreens(NSString *kind);

// The saved positions of a kind; empty = every button where the app puts it.
std::string RetrodexPadSaved(NSString *kind);
void RetrodexPadSave(NSString *kind, const std::string &text);
// A text of this page, in the app's language.
NSString *RetrodexPadText(NSString *key);
// "Put the buttons (and the screens of a DS game, or the picture of an upright one) back as they were?"; done runs once they are.
UIAlertController *RetrodexPadRestoreAlert(NSString *kind, void (^done)(void), void (^_Nullable cancelled)(void));

// A picture in place of a game, for this page opened from the Settings, where
// no game runs: screen 0 is a map, screen 1 the touch screen of a DS. width and
// height are those of the game, in its own pixels. The Android twin is
// com/mkxpz/gamepad/SampleGame.java, with the same drawing.
UIImage *RetrodexSampleGame(int width, int height, int screen);

@interface RetrodexPadEditor : UIView
- (instancetype)initWithFrame:(CGRect)frame onClose:(void (^)(void))onClose;
// Opens on this layout (its buttons where the app puts them), or goes on with
// it after a turn: what is not saved yet waits. area: where the layout is in
// this view; screens: the two of a DS game, or the one picture of a game
// played upright (where the app puts them), which get a page of their own;
// null for the others.
- (void)showKind:(NSString *)kind layout:(const retrodex::PadLayout &)layout area:(CGRect)area
         screens:(const retrodex::DsScreens *_Nullable)screens;
// The player is moving the screens: the owner shows the game there.
@property (nonatomic, copy, nullable) void (^onScreens)(const retrodex::DsScreens &screens);
#if TARGET_OS_SIMULATOR
// Makes both screens smaller and swaps them, without saving. Returns their places.
- (std::string)testScreens;
- (std::string)testPlaces;
- (void)testSave;
// For .github/workflows/ios-check.yml: moves some buttons and saves.
- (void)runTest;
#endif
@end

NS_ASSUME_NONNULL_END
#endif
