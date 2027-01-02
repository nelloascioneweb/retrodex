#import "RetrodexSubtitles.h"
#import "RetrodexGameLauncher.h"
#import <WebKit/WebKit.h>
#include <stdlib.h>

static NSString *const kScheme = @"retrodex-subs";

static const CGFloat kSizes[] = { 0.043, 0.053, 0.066 };
static const CGFloat kGrounds[] = { 0, 0.45, 0.68, 0.9 };
// Place (over the box, at the top, where the player dragged it), size, ground, colour, height.
static NSString *const kLook = @"retrodex_subtitles_look";
static const double kFirst[] = { 0, 1, 2, 0, 0.45 }, kLast[] = { 2, 2, 3, 2, 1 };

static NSString *T(NSString *key)
{
  static NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *table;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    table = @{
      @"it": @{ @"title": @"Sottotitoli", @"wait": @"Preparo i sottotitoli…",
                @"patch": @"Per questo gioco esiste già una versione o una patch in italiano, molto migliore di una traduzione automatica.",
                @"room": @"Sottotitoli fermi: poca memoria libera. Chiudi le altre app e riaccendili dal menu.",
                @"small": @"Sottotitoli: questo dispositivo ha poca memoria per il traduttore.", @"failed": @"Sottotitoli non partiti: %@",
                @"missing": @"Sottotitoli: la lingua non è ancora scaricata. Torna alla Libreria con internet attivo, poi riapri il gioco." },
      @"en": @{ @"title": @"Subtitles", @"wait": @"Getting the subtitles ready…",
                @"patch": @"This game is already in your language: there is nothing to translate.",
                @"room": @"Subtitles stopped: little free memory. Close the other apps and turn them on again from the menu.",
                @"small": @"Subtitles: this device has little memory for the translator.", @"failed": @"The subtitles did not start: %@",
                @"missing": @"Subtitles: the language is not downloaded yet. Go back to the Library with the internet on, then open the game again." },
      @"es": @{ @"title": @"Subtítulos", @"wait": @"Preparando los subtítulos…",
                @"patch": @"Este juego ya está en tu idioma: no hay nada que traducir.",
                @"room": @"Subtítulos detenidos: poca memoria libre. Cierra las otras apps y vuelve a activarlos desde el menú.",
                @"small": @"Subtítulos: este dispositivo tiene poca memoria para el traductor.", @"failed": @"Los subtítulos no se han iniciado: %@",
                @"missing": @"Subtítulos: el idioma aún no está descargado. Vuelve a la Biblioteca con internet activado y abre de nuevo el juego." },
      @"fr": @{ @"title": @"Sous-titres", @"wait": @"Préparation des sous-titres…",
                @"patch": @"Ce jeu est déjà dans ta langue : il n'y a rien à traduire.",
                @"room": @"Sous-titres arrêtés : peu de mémoire libre. Ferme les autres apps et réactive-les depuis le menu.",
                @"small": @"Sous-titres : cet appareil a peu de mémoire pour le traducteur.", @"failed": @"Les sous-titres n'ont pas démarré : %@",
                @"missing": @"Sous-titres : la langue n'est pas encore téléchargée. Reviens à la Bibliothèque avec internet activé, puis rouvre le jeu." },
    };
  });
  const char *env = getenv("RETRODEX_LANG");
  return (table[env ? @(env) : @"en"] ?: table[@"en"])[key] ?: key;
}

static NSURL *Folder(void)
{
  return [[NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"subtitles"];
}

// A variable of the process, written by the game's own thread.
static NSString *Variable(const char *name)
{
  const char *value = getenv(name);
  return value && *value ? [NSString stringWithUTF8String:value] : nil;
}

static NSString *Safe(NSString *base64)
{
  static NSCharacterSet *other;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    other = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/="].invertedSet;
  });
  return [[base64 componentsSeparatedByCharactersInSet:other] componentsJoinedByString:@""];
}

// Said on the console too: the checks on the simulator read it there.
static void Say(NSString *what)
{
  NSLog(@"[Retrodex] subtitles: %@", what);
#if TARGET_OS_SIMULATOR
  printf("[retrodex-subs] %s\n", what.UTF8String);
  fflush(stdout);
#endif
}

@interface RetrodexSubtitles () <WKScriptMessageHandler, WKNavigationDelegate>
@end

// The web view keeps its message handler: through this one it does not keep us.
@interface RetrodexSubtitlesEar : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> to;
@end
@implementation RetrodexSubtitlesEar
- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m { [self.to userContentController:c didReceiveScriptMessage:m]; }
@end

// The pages and the translator, inside the app, and the languages that were
// downloaded (src/lib/subtitle-models): nothing is asked to the network.
@interface RetrodexSubtitlesFiles : NSObject <WKURLSchemeHandler>
@end
@implementation RetrodexSubtitlesFiles
- (void)webView:(WKWebView *)web startURLSchemeTask:(id<WKURLSchemeTask>)task
{
  NSURL *url = task.request.URL;
  NSString *name = url.lastPathComponent, *kind = name.pathExtension;
  NSURL *assets = [[NSBundle bundleForClass:RetrodexGameLauncher.class] URLForResource:@"RetrodexEngineAssets" withExtension:@"bundle"];
  NSURL *file = [assets URLByAppendingPathComponent:name ?: @""];
  if ([name rangeOfString:@"^[a-z]{4}\\.gz$" options:NSRegularExpressionSearch].location == 0)
    file = [[Folder() URLByAppendingPathComponent:@"models"] URLByAppendingPathComponent:[[name substringToIndex:4] stringByAppendingString:@"-1.bin.gz"]];
  NSData *data = name.length ? [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil] : nil;
  if (!data)
    Say([@"no " stringByAppendingString:name ?: @"name"]);
  NSString *type = @{ @"html": @"text/html; charset=utf-8", @"js": @"text/javascript; charset=utf-8", @"wasm": @"application/wasm" }[kind] ?: @"application/octet-stream";
  NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:data ? 200 : 404 HTTPVersion:@"HTTP/1.1"
    headerFields:@{ @"Content-Type": type, @"Content-Length": @(data.length).stringValue }];
  [task didReceiveResponse:response];
  [task didReceiveData:data ?: NSData.data];
  [task didFinish];
}

- (void)webView:(WKWebView *)web stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
@end

// A page of ours that speaks to "Android": here its words arrive as messages.
static WKWebView *Page(NSString *address, NSArray<NSString *> *words, id<WKScriptMessageHandler> to)
{
  WKWebViewConfiguration *config = [WKWebViewConfiguration new];
  config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
  RetrodexSubtitlesEar *ear = [RetrodexSubtitlesEar new];
  ear.to = to;
  [config.userContentController addScriptMessageHandler:ear name:@"subs"];
  NSString *bridge = [NSString stringWithFormat:@"window.Android={};for(const k of ['%@'])Android[k]=(...a)=>webkit.messageHandlers.subs.postMessage([k,...a]);", [words componentsJoinedByString:@"','"]];
  [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:bridge injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
  [config setURLSchemeHandler:[RetrodexSubtitlesFiles new] forURLScheme:kScheme];
  WKWebView *web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 2, 2) configuration:config];
  [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@://app/%@", kScheme, address]]]];
  return web;
}

static void ReadLook(double *look)
{
  NSArray<NSString *> *kept = [[NSUserDefaults.standardUserDefaults stringForKey:kLook] componentsSeparatedByString:@" "];
  for (int i = 0; i < 5; i++) {
    double n = kept.count == 5 ? kept[i].doubleValue : kFirst[i];
    look[i] = n >= 0 && n <= kLast[i] ? (i < 4 ? floor(n) : n) : kFirst[i];
  }
}

/// menu.html: how the subtitles look, with a small game to try it on.
@interface RetrodexSubtitlesMenu : UIViewController <WKScriptMessageHandler>
@property (nonatomic, copy) NSString *address;
@property (nonatomic) BOOL on;
@property (nonatomic, copy, nullable) void (^changed)(BOOL on);
@property (nonatomic, copy, nullable) void (^closed)(BOOL on);
@end
@implementation RetrodexSubtitlesMenu {
  WKWebView *_web;
}

// As the screen it is over, or a game would turn.
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return self.presentingViewController ? self.presentingViewController.supportedInterfaceOrientations : UIInterfaceOrientationMaskAll; }
- (BOOL)prefersHomeIndicatorAutoHidden { return NO; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad
{
  [super viewDidLoad];
  UIColor *ground = [UIColor colorWithRed:0x0F / 255.0 green:0x0A / 255.0 blue:0x24 / 255.0 alpha:1];
  self.view.backgroundColor = ground;
  _web = Page(_address, @[ @"look", @"closed" ], self);
  _web.opaque = NO;
  _web.backgroundColor = ground;
  _web.scrollView.backgroundColor = ground;
  _web.scrollView.bounces = NO;
  // The page keeps itself out of the notch.
  _web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  _web.frame = self.view.bounds;
  _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.view addSubview:_web];
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
{
  NSArray *a = message.body;
  if (![a isKindOfClass:NSArray.class] || !a.count)
    return;
  if ([a[0] isEqual:@"look"] && a.count > 2 && [a[2] isKindOfClass:NSString.class]) {
    _on = [a[1] boolValue];
    [NSUserDefaults.standardUserDefaults setObject:a[2] forKey:kLook];
    Say([NSString stringWithFormat:@"look %d %@", _on, a[2]]);
    if (_changed) _changed(_on);
  } else if ([a[0] isEqual:@"closed"])
    [self close];
}

- (BOOL)accessibilityPerformEscape { [self close]; return YES; }

- (void)close
{
  void (^closed)(BOOL) = _closed;
  _closed = nil;
  BOOL on = _on;
  [self.presentingViewController dismissViewControllerAnimated:YES completion:^{ if (closed) closed(on); }];
}
@end

@implementation RetrodexSubtitles {
  WKWebView *_web;
  UIView *_strip;
  UILabel *_label;
  __weak UIView *_game;
  NSTimer *_timer;
  NSURL *_switch;
  BOOL _italian, _ready, _named, _told;
  BOOL _on;
  double _look[5];
  int _deaths, _id;
  NSString *_from, *_to;
  NSString *_last, *_failure, *_names;
  // Where the game's own box is, in thousandths of the picture's height.
  int _boxTop, _boxBottom;
  BOOL _asks, _fight;
  CGRect _dressed;
  CGRect _given; // the picture, when the game says where it is
}

static RetrodexSubtitles *sNow;

+ (void)startForGame:(NSString *)path
{
  [self stop];
  unsetenv("RETRODEX_SUBS");
  unsetenv("RETRODEX_SUBS_NAMES");
  sNow = [[self alloc] initForGame:path];
}

+ (void)stop
{
  [sNow close];
  sNow = nil;
}

+ (void)placeInWindow:(UIWindow *)window over:(UIView *)game under:(UIView *)pad
{
  [sNow placeInWindow:window over:game under:pad];
}

+ (void)placeInView:(UIView *)view picture:(CGRect)picture under:(UIView *)pad
{
  if (!sNow)
    return;
  sNow->_given = picture;
  [sNow placeInWindow:view over:view under:pad];
}

+ (BOOL)reading { return sNow && sNow->_on && !sNow->_failure; }

+ (void)say:(NSString *)words fight:(BOOL)fight
{
  static int count = 0;
  setenv("RETRODEX_SUBS_FIGHT", fight ? "1" : "0", 1);
  if (!words.length)
    unsetenv("RETRODEX_SUBS");
  else
    setenv("RETRODEX_SUBS", [NSString stringWithFormat:@"%d|%@|%d", ++count, words, count].UTF8String, 1);
}

+ (void)names:(NSString *)names { setenv("RETRODEX_SUBS_NAMES", names.UTF8String, 1); }

+ (NSString *)menuTitle { return T(@"title"); }

+ (void)openSettingsFrom:(UIViewController *)controller closed:(nullable void (^)(void))closed
{
  if (sNow)
    [sNow openSettingsFrom:controller closed:closed];
  else if (closed)
    closed();
}

+ (void)openMenuFrom:(UIViewController *)controller languages:(NSArray<NSString *> *)pair on:(BOOL)on lookOnly:(BOOL)only
             changed:(nullable void (^)(BOOL))changed closed:(nullable void (^)(BOOL))closed
{
  double look[5];
  ReadLook(look);
  RetrodexSubtitlesMenu *menu = [RetrodexSubtitlesMenu new];
  menu.address = [NSString stringWithFormat:@"menu.html?from=%@&to=%@&on=%d&only=%d&look=%d,%d,%d,%d,%.3f", pair[0], pair[1], on, only, (int)look[0], (int)look[1], (int)look[2], (int)look[3], look[4]];
  menu.on = on;
  menu.changed = changed;
  menu.closed = closed;
  menu.modalPresentationStyle = UIModalPresentationFullScreen;
  [controller presentViewController:menu animated:YES completion:nil];
}

+ (BOOL)covers:(CGRect)place { return sNow && !sNow->_strip.hidden && sNow->_strip.superview && CGRectIntersectsRect(sNow->_strip.frame, place); }

- (instancetype)initForGame:(NSString *)path
{
  if (!(self = [super init]))
    return nil;
  // The same name as in src/lib/subtitles.ts: the folder of the app changes at every update.
  while ([path hasSuffix:@"/"])
    path = [path substringToIndex:path.length - 1];
  NSRange games = [path rangeOfString:@"/retrodex/games/" options:NSBackwardsSearch];
  if (games.location != NSNotFound)
    path = [path substringFromIndex:games.location + @"/retrodex/".length];
  NSString *name = [path stringByReplacingOccurrencesOfString:@"[^A-Za-z0-9]" withString:@"_" options:NSRegularExpressionSearch range:NSMakeRange(0, path.length)];
  _switch = [Folder() URLByAppendingPathComponent:name];
  NSString *languages = [NSString stringWithContentsOfURL:[Folder() URLByAppendingPathComponent:[name stringByAppendingString:@".lang"]] encoding:NSUTF8StringEncoding error:nil];
  // "es it"
  const BOOL good = [languages rangeOfString:@"^(en|es|fr|it) (en|es|fr|it)$" options:NSRegularExpressionSearch].location == 0 && languages.length;
  _from = good ? [languages substringToIndex:2] : @"en";
  _to = good ? [languages substringWithRange:NSMakeRange(3, 2)] : @"it";
  _given = CGRectNull;
  NSString *now = [[NSString stringWithContentsOfURL:_switch encoding:NSUTF8StringEncoding error:nil]
    stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  _italian = [now isEqualToString:@"italian"];
  _on = [now isEqualToString:@"on"];
  ReadLook(_look);
  _boxTop = _boxBottom = -1;
  Say([NSString stringWithFormat:@"%@ (%@)", now ?: @"no choice", name]);

  _strip = [UIView new];
  _strip.hidden = YES;
  _strip.userInteractionEnabled = NO;
  _label = [UILabel new];
  _label.numberOfLines = 0;
  _label.textAlignment = NSTextAlignmentCenter;
  // Readable without a ground too.
  _label.layer.shadowColor = UIColor.blackColor.CGColor;
  _label.layer.shadowOpacity = 0.85;
  _label.layer.shadowRadius = 1.5;
  _label.layer.shadowOffset = CGSizeMake(0, 1);
  [_strip addSubview:_label];

  __weak RetrodexSubtitles *weak = self;
  // The game comes first: when iOS asks for memory, the translator goes.
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(littleMemory) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
  _timer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) { [weak look]; }];
  [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
  return self;
}

- (BOOL)on { return _on; }

- (void)littleMemory
{
  if (!_web)
    return;
  Say(@"little memory: stopped");
  [self stopTranslator];
  _failure = T(@"room");
  _last = nil;
}

- (void)close
{
  [NSNotificationCenter.defaultCenter removeObserver:self];
  [_timer invalidate];
  _timer = nil;
  [self stopTranslator];
  [_strip removeFromSuperview];
}

- (void)placeInWindow:(UIView *)window over:(UIView *)game under:(UIView *)pad
{
  _game = game;
  // In the window, or iOS slows a page nobody sees.
  if (_web && _web.superview != window)
    [window insertSubview:_web atIndex:0];
  if (_strip.superview != window || [window.subviews indexOfObject:_strip] > [window.subviews indexOfObject:pad])
    [window insertSubview:_strip belowSubview:pad];
  if (self.on && !_web)
    [self startTranslator];
}

#pragma mark - What the game says

- (void)look
{
  if (!self.on || !_game)
    return;
  if (!_named && _ready) {
    NSString *names = Variable("RETRODEX_SUBS_NAMES");
    if (names && [names isEqualToString:_names]) {
      _named = YES;
      [_web evaluateJavaScript:[NSString stringWithFormat:@"names('%@')", Safe(names)] completionHandler:nil];
    }
    _names = names;
  }
  NSString *said = Variable("RETRODEX_SUBS");
  if (!said) {
    if (_last) {
      _last = nil;
      _id++;
      _strip.hidden = YES;
    }
    return;
  }
  if ([said isEqualToString:_last]) {
    // The phone turned, or the picture was moved.
    if (!_strip.hidden && !CGRectEqualToRect(_dressed, self.picture))
      [self dress];
    return;
  }
  // Read while the game was writing it: again in a moment.
  NSArray<NSString *> *three = [said componentsSeparatedByString:@"|"];
  if (three.count != 3 || !three[0].length || ![three[0] isEqualToString:three[2]])
    return;
  _last = said;
  _id++;
  NSString *parts = Safe(three[1]);
  NSData *data = [[NSData alloc] initWithBase64EncodedString:parts options:0];
  NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
  NSArray<NSString *> *p = [text componentsSeparatedByString:@"\x1f"];
  if (p.count < 6)
    return;
  _boxTop = p[3].intValue;
  _boxBottom = p[4].intValue;
  _asks = p.count > 7;
  _fight = [Variable("RETRODEX_SUBS_FIGHT") isEqualToString:@"1"];
  // Before the translation: a list that opens must not stay under the old words.
  if (_asks && !_strip.hidden)
    [self dress];
  if (_failure) {
    // Said over one dialogue, not over all of them.
    if (_told)
      _strip.hidden = YES;
    else
      [self write:[[NSAttributedString alloc] initWithString:_failure]];
    _told = YES;
  } else if (!_ready)
    [self write:[[NSAttributedString alloc] initWithString:T(@"wait")]];
  [_web evaluateJavaScript:[NSString stringWithFormat:@"say(%d,'%@')", _id, parts] completionHandler:nil];
}

#pragma mark - The translator

- (void)startTranslator
{
  if (_web || _deaths > 2 || _failure)
    return;
  // The translator takes about 600 MB: not on the iPhones with 2 GB.
  if (NSProcessInfo.processInfo.physicalMemory < 2500ull << 20) {
    _failure = T(@"small");
    return;
  }
  _web = Page([NSString stringWithFormat:@"index.html?from=%@&to=%@", _from, _to], @[ @"ready", @"show", @"failed" ], self);
  _web.userInteractionEnabled = NO;
  _web.accessibilityElementsHidden = YES;
  _web.navigationDelegate = self;
}

- (void)stopTranslator
{
  _ready = _named = NO;
  _names = nil;
  [_web stopLoading];
  [_web.configuration.userContentController removeScriptMessageHandlerForName:@"subs"];
  [_web removeFromSuperview];
  _web = nil;
}

// iOS may end the translator to save memory: never the game with it.
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web
{
  Say(@"the translator was closed");
  _deaths++;
  [self stopTranslator];
  _last = nil;
  if (_deaths > 2)
    _failure = T(@"room");
}

- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
  _failure = [NSString stringWithFormat:T(@"failed"), error.localizedDescription];
  Say(_failure);
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
{
  NSArray *a = message.body;
  if (![a isKindOfClass:NSArray.class] || a.count < 2)
    return;
  if ([a[0] isEqual:@"ready"]) {
    Say([NSString stringWithFormat:@"ready in %@ ms", a[1]]);
    _ready = YES;
  } else if ([a[0] isEqual:@"failed"]) {
    Say([NSString stringWithFormat:@"failed: %@", a[1]]);
    if (!_ready)
      _failure = [a[1] isEqual:@"missing"] ? T(@"missing") : [NSString stringWithFormat:T(@"failed"), a[1]];
  } else if ([a[0] isEqual:@"show"] && a.count > 5) {
    Say([NSString stringWithFormat:@"translated in %@ ms", a[5]]);
    if ([a[1] intValue] == _id && self.on)
      [self show:a[2] choices:a[3] chosen:[a[4] intValue]];
  }
}

- (void)show:(NSString *)text choices:(NSString *)choices chosen:(int)chosen
{
  if (!text.length && !choices.length) {
    _strip.hidden = YES;
    return;
  }
  NSMutableAttributedString *all = [[NSMutableAttributedString alloc] initWithString:text];
  if (choices.length) {
    if (text.length)
      [all appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
    NSArray<NSString *> *list = [choices componentsSeparatedByString:@"\x1f"];
    for (int i = 0; i < (int)list.count; i++) {
      if (i)
        [all appendAttributedString:[[NSAttributedString alloc] initWithString:text.length ? @"   " : @"\n"]];
      NSString *one = [list[i] stringByReplacingOccurrencesOfString:@" " withString:@"\u00a0"];
      BOOL here = i == chosen;
      [all appendAttributedString:[[NSAttributedString alloc] initWithString:here ? [@"▸\u00a0" stringByAppendingString:one] : one
        attributes:here ? @{ NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0xD2 / 255.0 blue:0x3E / 255.0 alpha:1] } : @{}]];
    }
  }
  [self write:all];
}

#pragma mark - Over the picture

- (void)write:(NSAttributedString *)text
{
  _label.attributedText = text;
  [self dress];
  _strip.hidden = NO;
}

// What the game draws, in the window: in the middle of its view, with its own shape.
- (CGRect)picture
{
  if (!CGRectIsNull(_given))
    return _given;
  CGRect f = _game.frame;
  CGFloat shape = 0.75;
  NSArray<NSString *> *size = [Variable("RETRODEX_SIZE") componentsSeparatedByString:@"x"];
  if (size.count == 2 && size[0].doubleValue > 0 && size[1].doubleValue > 0)
    shape = size[1].doubleValue / size[0].doubleValue;
  CGFloat w = MIN(f.size.width, f.size.height / shape), h = w * shape;
  return CGRectMake(CGRectGetMidX(f) - w / 2, CGRectGetMidY(f) - h / 2, w, h);
}

- (void)dress
{
  CGRect p = self.picture;
  if (CGRectIsEmpty(p))
    return;
  _dressed = p;
  int top = _boxTop < 0 ? 720 : _boxTop, bottom = _boxTop < 0 ? 1000 : _boxBottom;
  // In a battle the health of ours is over the box at the right, the foe's high
  // at the left: the strip keeps to the free side.
  BOOL beside = _fight && top > 250;
  CGFloat px = p.size.height * kSizes[(int)_look[1]];
  _label.font = [UIFont systemFontOfSize:px weight:UIFontWeightSemibold];
  _label.textColor = @[ UIColor.whiteColor, [UIColor colorWithRed:1 green:0xE0 / 255.0 blue:0x4A / 255.0 alpha:1], [UIColor colorWithRed:0x8F / 255.0 green:0xE3 / 255.0 blue:1 alpha:1] ][(int)_look[3]];
  CGFloat side = px * 0.7, above = px * 0.25, below = px * 0.3;
  CGSize fit = [_label sizeThatFits:CGSizeMake(p.size.width * (beside ? 0.52 : 0.97) - 2 * side, CGFLOAT_MAX)];
  CGFloat w = ceil(fit.width) + 2 * side, h = ceil(fit.height) + above + below, gap = p.size.height * 0.012, y;
  // Where the player dragged it, never over the game's own box.
  if (_look[0] == 2 && top > 250 && (!_asks || _fight))
    y = gap + MAX(0, p.size.height * top / 1000 - 2 * gap - h) * _look[4];
  // The list of answers stands over the box: not on top of it.
  else if ((_look[0] == 1 || (_asks && !_fight)) && top > 250)
    y = gap;
  else if (top > 250)
    y = p.size.height * top / 1000 - gap - h;
  // A box at the top, its list under it: at the foot of the picture.
  else if (_asks)
    y = p.size.height - gap - h;
  else
    y = p.size.height * bottom / 1000 + gap;
  y = MAX(0, MIN(y, p.size.height - h));
  CGFloat free = p.size.width - w, x = !beside ? free / 2 : _look[0] == 1 ? free - p.size.width * 0.015 : p.size.width * 0.015;
  _strip.frame = CGRectMake(p.origin.x + x, p.origin.y + y, w, h);
  _label.frame = CGRectMake(side, above, w - 2 * side, ceil(fit.height));
  _strip.backgroundColor = [UIColor colorWithWhite:0 alpha:kGrounds[(int)_look[2]]];
  _strip.layer.cornerRadius = px * 0.4;
}

#pragma mark - The menu

// The game shows each change behind the page as soon as it is closed.
- (void)openSettingsFrom:(UIViewController *)controller closed:(nullable void (^)(void))closed
{
  if (_italian) {
    UIAlertController *page = [UIAlertController alertControllerWithTitle:T(@"title") message:T(@"patch") preferredStyle:UIAlertControllerStyleAlert];
    [page addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { if (closed) closed(); }]];
    [controller presentViewController:page animated:YES completion:nil];
    return;
  }
  __weak RetrodexSubtitles *weak = self;
  [RetrodexSubtitles openMenuFrom:controller languages:@[ _from, _to ] on:_on lookOnly:NO
    changed:^(BOOL on) { [weak changed:on]; } closed:^(BOOL on) { if (closed) closed(); }];
}

- (void)changed:(BOOL)on
{
  ReadLook(_look);
  if (!_strip.hidden)
    [self dress];
  if (on == _on)
    return;
  _on = on;
  [NSFileManager.defaultManager createDirectoryAtURL:_switch.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
  [on ? @"on" : @"off" writeToURL:_switch atomically:YES encoding:NSUTF8StringEncoding error:nil];
  _last = nil;
  _failure = nil;
  _told = NO;
  _deaths = 0;
  _id++;
  _strip.hidden = YES;
  // Turned on, it starts at the next placeInWindow:over:under:.
  if (!on)
    [self stopTranslator];
}

@end
