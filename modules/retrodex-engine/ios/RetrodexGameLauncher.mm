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

@implementation RetrodexGameLauncher

+ (BOOL)isRunning
{
  return sRunning;
}

+ (BOOL)upright { return sUpright; }
+ (void)setUpright:(BOOL)upright { sUpright = upright; }

+ (void)standUp:(UIWindow *)window { [self standUp:window time:1]; }

+ (void)standUp:(UIWindow *)window time:(int)time
{
  if (@available(iOS 16.0, *)) {
    // The next game may already be open: its window decides.
    if (!window.windowScene || sRunning || RetrodexEmulator.isRunning) return;
    [window.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
    UIWindowSceneGeometryPreferencesIOS *prefs =
      [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskPortrait];
    [window.windowScene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *error) {
      NSLog(@"[Retrodex] back to portrait failed: %@", error);
    }];
    __weak UIWindow *weakWindow = window;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
      UIWindowScene *scene = weakWindow.windowScene;
      if (!scene) return;
      CGSize size = scene.coordinateSpace.bounds.size;
      NSLog(@"[Retrodex] after the game, request %d: orientation %ld, screen %@", time, (long)scene.interfaceOrientation, NSStringFromCGSize(size));
      if (time < 6 && (UIInterfaceOrientationIsLandscape(scene.interfaceOrientation) || size.width > size.height))
        [self standUp:weakWindow time:time + 1];
    });
  }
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
    sRunning = NO;
    appWindow.hidden = NO;
    [appWindow makeKeyAndVisible];
    // Back to portrait for the Library (an iPad stays as it is otherwise).
    [self standUp:appWindow];
    if (completion)
      completion(code);
  });
  CFRunLoopWakeUp(CFRunLoopGetMain());
  return YES;
}

@end
