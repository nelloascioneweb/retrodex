#import "RetrodexGameLauncher.h"
#import "RetrodexGamepad.h"
#import "RetrodexEmulator.h"
#import <UIKit/UIKit.h>
#include <stdlib.h>

// From the engine library (libretrodex-engine.a). mkxp-z's main() is renamed
// SDL_main by SDL_main.h on iOS.
extern "C" int SDL_main(int argc, char *argv[]);
extern "C" void SDL_SetMainReady(void);
// The picture filter, by its place in kNames (engine/patches/0017).
extern "C" void RetrodexPictureFilter(int kind);

static BOOL sRunning = NO;
static BOOL sUpright = NO;

/// Black, over everything, while an iPad turns: the only screen that may be either
/// way. A window of its own kind: the app delegate allows only portrait to the
/// others (RetrodexAppDelegateSubscriber.swift).
@interface RetrodexTurnWindow : UIWindow
@end
@implementation RetrodexTurnWindow
@end
@interface RetrodexTurnController : UIViewController
@property (nonatomic) BOOL turning;
@end
@implementation RetrodexTurnController
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
  [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
  self.turning = YES;
  [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
    self.turning = NO;
  }];
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
  return UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskLandscape;
}
- (BOOL)prefersStatusBarHidden { return YES; }
@end

@implementation RetrodexGameLauncher

+ (BOOL)isRunning
{
  return sRunning;
}

+ (BOOL)upright { return sUpright; }
+ (void)setUpright:(BOOL)upright { sUpright = upright; }

static void AskPortrait(UIWindow *window)
{
  if (@available(iOS 16.0, *)) {
    [window.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
    UIWindowSceneGeometryPreferencesIOS *prefs =
      [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskPortrait];
    [window.windowScene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *error) {
      NSLog(@"[Retrodex] back to portrait failed: %@", error);
    }];
  }
}

static BOOL Stands(UIWindowScene *scene)
{
  CGSize size = scene.coordinateSpace.bounds.size;
  return UIInterfaceOrientationIsPortrait(scene.interfaceOrientation) && size.height >= size.width;
}

/// Every 0.1 s: `done` when the screen has stood for half a second (the turn is
/// over), or after 4 s whatever it does.
static void WaitUpright(UIWindow *window, int tries, int stood, void (^done)(void))
{
  RetrodexTurnController *screen = (RetrodexTurnController *)window.rootViewController;
  stood = Stands(window.windowScene) && !screen.turning ? stood + 1 : 0;
  if (stood > 5 || tries >= 40 || !window.windowScene) {
    NSLog(@"[Retrodex] after the game: %@ after %d00 ms", stood > 5 ? @"upright" : @"still on its side", tries);
    return done();
  }
  if (tries % 10 == 0 && !stood && !screen.turning) AskPortrait(window);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{
    WaitUpright(window, tries + 1, stood, done);
  });
}

+ (void)showApp:(UIWindow *)app after:(UIWindow *)game then:(void (^)(void))then
{
  void (^show)(void) = ^{
    app.hidden = NO;
    [app makeKeyAndVisible];
    game.hidden = YES;
    AskPortrait(app); // a phone turns with the Library already there
    then();
  };
  if (@available(iOS 16.0, *)) {
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad && app.windowScene && !Stands(app.windowScene)) {
      UIWindow *cover = [[RetrodexTurnWindow alloc] initWithWindowScene:app.windowScene];
      cover.rootViewController = [RetrodexTurnController new];
      cover.backgroundColor = UIColor.blackColor;
      cover.windowLevel = UIWindowLevelNormal + 2;
      [cover makeKeyAndVisible];
      game.hidden = YES;
      WaitUpright(cover, 0, 0, ^{
        show();
        cover.hidden = YES;
      });
      return;
    }
  }
  show();
}

+ (void)setEngineEnv:(NSString *)name value:(NSString *)value
{
  if (value.length > 0)
    setenv(name.UTF8String, value.UTF8String, 1);
  else
    unsetenv(name.UTF8String);
}

+ (void)useFilter
{
  NSUInteger kind = [@[ @"none", @"sharp", @"smooth", @"lcd", @"crt" ] indexOfObject:RetrodexEmulator.filter];
  RetrodexPictureFilter(kind == NSNotFound ? 0 : (int)kind);
}

+ (BOOL)launchGameAtPath:(NSString *)path completion:(void (^)(int))completion
{
  if (sRunning)
    return NO;
  sRunning = YES;
  [self setEngineEnv:@"RETRODEX_GAME_PATH" value:path];
  [self useFilter]; // it may have changed since the last game
  // SDL's view controller allows only these (SDL reads hints from the
  // environment): games are landscape, on iPad too, unless the player chose
  // to hold the phone upright.
  if (!getenv("RETRODEX_TEST_NO_ORIENT"))
    [self setEngineEnv:@"SDL_IOS_ORIENTATIONS" value:sUpright ? @"Portrait" : @"LandscapeLeft LandscapeRight"];
  // What the game before said of its picture.
  unsetenv("RETRODEX_SIZE");

  // Leave the current React Native call first: SDL_main only returns when
  // the game ends, and pumps the main run loop meanwhile (UI, timers and
  // React Native keep working).
  // From the run loop, not from the main queue: a queue runs one block at a
  // time, so a game started from it would hold back everything iOS sends
  // there until it ends (the keyboard never opened to type a name).
  CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{
    // The React Native window, shown again when the game ends. Asked here, on
    // the main thread: this method is called from the JavaScript one.
    UIWindow *appWindow = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
      if (![scene isKindOfClass:UIWindowScene.class])
        continue;
      for (UIWindow *w in ((UIWindowScene *)scene).windows) {
        if (w.isKeyWindow) { appWindow = w; break; }
      }
    }
    SDL_SetMainReady();
    static char arg0[] = "retrodex";
    char *argv[] = { arg0, NULL };
    NSLog(@"[Retrodex] starting game in %@", path);
    [RetrodexGamepad startHidingAppWindow:appWindow];
    int code = SDL_main(1, argv);
    NSLog(@"[Retrodex] game ended (%d)", code);
    [RetrodexGamepad stop];
    // Back to portrait for the Library (an iPad stays as it is otherwise).
    [self showApp:appWindow after:nil then:^{
      sRunning = NO;
      if (completion)
        completion(code);
    }];
  });
  CFRunLoopWakeUp(CFRunLoopGetMain());
  return YES;
}

@end
