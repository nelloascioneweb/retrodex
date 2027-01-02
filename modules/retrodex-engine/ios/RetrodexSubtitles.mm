#import "RetrodexSubtitles.h"
#import "RetrodexGameLauncher.h"
#import <WebKit/WebKit.h>
#include <stdlib.h>

static NSString *const kScheme = @"retrodex-subs";

static NSArray<NSString *> *Titles(void) { return @[ @"Sottotitoli", @"Posizione", @"Grandezza", @"Sfondo" ]; }
static NSArray<NSArray<NSString *> *> *Choices(void)
{
  return @[ @[ @"Accesi", @"Spenti" ], @[ @"Sopra il riquadro", @"In alto" ], @[ @"Piccola", @"Media", @"Grande" ], @[ @"Leggero", @"Medio", @"Scuro" ] ];
}
static const int kFirst[] = { 1, 0, 1, 1 };
static const CGFloat kSizes[] = { 0.043, 0.053, 0.066 };
static const CGFloat kGrounds[] = { 0x73 / 255.0, 0xAD / 255.0, 0xE6 / 255.0 };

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
static NSString *const kNoRoom = @"Sottotitoli fermi: poca memoria libera. Chiudi le altre app e riaccendili dal menu.";

static void Say(NSString *what)
{
  NSLog(@"[Retrodex] subtitles: %@", what);
#if TARGET_OS_SIMULATOR
  printf("[retrodex-subs] %s\n", what.UTF8String);
  fflush(stdout);
#endif
}

@interface RetrodexSubtitles () <WKURLSchemeHandler, WKScriptMessageHandler, WKNavigationDelegate>
@end

// The web view keeps its message handler: through this one it does not keep us.
@interface RetrodexSubtitlesEar : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> to;
@end
@implementation RetrodexSubtitlesEar
- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m { [self.to userContentController:c didReceiveScriptMessage:m]; }
@end

@implementation RetrodexSubtitles {
  WKWebView *_web;
  UIView *_strip;
  UILabel *_label;
  __weak UIView *_game;
  NSTimer *_timer;
  NSURL *_switch;
  BOOL _italian, _ready, _named, _told;
  int _set[4], _deaths, _id;
  NSString *_last, *_failure, *_names;
  // Where the game's own box is, in thousandths of the picture's height.
  int _boxTop, _boxBottom;
  BOOL _asks, _fight;
  CGRect _dressed;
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

+ (void)openSettingsFrom:(UIViewController *)controller { [sNow openSettingsFrom:controller]; }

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
  NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
  _switch = [[documents URLByAppendingPathComponent:@"subtitles"] URLByAppendingPathComponent:name];
  NSString *now = [[NSString stringWithContentsOfURL:_switch encoding:NSUTF8StringEncoding error:nil]
    stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  _italian = [now isEqualToString:@"italian"];
  _set[0] = [now isEqualToString:@"on"] ? 0 : 1;
  for (int i = 1; i < 4; i++) {
    NSNumber *kept = [NSUserDefaults.standardUserDefaults objectForKey:[NSString stringWithFormat:@"retrodex_subtitles_%d", i]];
    _set[i] = MIN(MAX(kept ? kept.intValue : kFirst[i], 0), (int)Choices()[i].count - 1);
  }
  _boxTop = _boxBottom = -1;
  Say([NSString stringWithFormat:@"%@ (%@)", now ?: @"no choice", name]);

  _strip = [UIView new];
  _strip.hidden = YES;
  _strip.userInteractionEnabled = NO;
  _label = [UILabel new];
  _label.numberOfLines = 0;
  _label.textAlignment = NSTextAlignmentCenter;
  _label.textColor = UIColor.whiteColor;
  [_strip addSubview:_label];

  __weak RetrodexSubtitles *weak = self;
  // The game comes first: when iOS asks for memory, the translator goes.
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(littleMemory) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
  _timer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) { [weak look]; }];
  [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
  return self;
}

- (BOOL)on { return _set[0] == 0; }

- (void)littleMemory
{
  if (!_web)
    return;
  Say(@"little memory: stopped");
  [self stopTranslator];
  _failure = kNoRoom;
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

- (void)placeInWindow:(UIWindow *)window over:(UIView *)game under:(UIView *)pad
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
    [self write:[[NSAttributedString alloc] initWithString:@"Preparo i sottotitoli…"]];
  [_web evaluateJavaScript:[NSString stringWithFormat:@"say(%d,'%@')", _id, parts] completionHandler:nil];
}

#pragma mark - The translator

- (void)startTranslator
{
  if (_web || _deaths > 2 || _failure)
    return;
  // The translator takes about 600 MB: not on the iPhones with 2 GB.
  if (NSProcessInfo.processInfo.physicalMemory < 2500ull << 20) {
    _failure = @"Sottotitoli: questo dispositivo ha poca memoria per il traduttore.";
    return;
  }
  WKWebViewConfiguration *config = [WKWebViewConfiguration new];
  config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
  RetrodexSubtitlesEar *ear = [RetrodexSubtitlesEar new];
  ear.to = self;
  [config.userContentController addScriptMessageHandler:ear name:@"subs"];
  // The page speaks to "Android": here the same three words arrive as messages.
  NSString *bridge = @"window.Android={};for(const k of ['ready','show','failed'])Android[k]=(...a)=>webkit.messageHandlers.subs.postMessage([k,...a]);";
  [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:bridge injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
  [config setURLSchemeHandler:self forURLScheme:kScheme];
  _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 2, 2) configuration:config];
  _web.userInteractionEnabled = NO;
  _web.accessibilityElementsHidden = YES;
  _web.navigationDelegate = self;
  [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[kScheme stringByAppendingString:@"://app/index.html"]]]];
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

// Only the files inside the app: nothing is asked to the network.
- (void)webView:(WKWebView *)web startURLSchemeTask:(id<WKURLSchemeTask>)task
{
  NSURL *url = task.request.URL;
  NSString *name = url.lastPathComponent, *kind = name.pathExtension;
  NSURL *assets = [[NSBundle bundleForClass:RetrodexGameLauncher.class] URLForResource:@"RetrodexEngineAssets" withExtension:@"bundle"];
  NSData *data = name.length ? [NSData dataWithContentsOfURL:[assets URLByAppendingPathComponent:name] options:NSDataReadingMappedIfSafe error:nil] : nil;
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

// iOS may end the translator to save memory: never the game with it.
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web
{
  Say(@"the translator was closed");
  _deaths++;
  [self stopTranslator];
  _last = nil;
  if (_deaths > 2)
    _failure = kNoRoom;
}

- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
  _failure = [@"Sottotitoli non partiti: " stringByAppendingString:error.localizedDescription];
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
      _failure = [NSString stringWithFormat:@"Sottotitoli non partiti: %@", a[1]];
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
  CGFloat px = p.size.height * kSizes[_set[2]];
  _label.font = [UIFont systemFontOfSize:px weight:UIFontWeightMedium];
  CGFloat side = px * 0.7, above = px * 0.25, below = px * 0.3;
  CGSize fit = [_label sizeThatFits:CGSizeMake(p.size.width * (beside ? 0.52 : 0.97) - 2 * side, CGFLOAT_MAX)];
  CGFloat w = ceil(fit.width) + 2 * side, h = ceil(fit.height) + above + below, gap = p.size.height * 0.012, y;
  // The list of answers stands over the box: not on top of it.
  if ((_set[1] == 1 || (_asks && !_fight)) && top > 250)
    y = gap;
  else if (top > 250)
    y = p.size.height * top / 1000 - gap - h;
  // A box at the top, its list under it: at the foot of the picture.
  else if (_asks)
    y = p.size.height - gap - h;
  else
    y = p.size.height * bottom / 1000 + gap;
  y = MAX(0, MIN(y, p.size.height - h));
  CGFloat free = p.size.width - w, x = !beside ? free / 2 : _set[1] == 1 ? free - p.size.width * 0.015 : p.size.width * 0.015;
  _strip.frame = CGRectMake(p.origin.x + x, p.origin.y + y, w, h);
  _label.frame = CGRectMake(side, above, w - 2 * side, ceil(fit.height));
  _strip.backgroundColor = [UIColor colorWithWhite:0 alpha:kGrounds[_set[3]]];
  _strip.layer.cornerRadius = px * 0.4;
}

#pragma mark - The menu

// Each row goes to its next value as it is touched; the game shows it behind.
- (void)openSettingsFrom:(UIViewController *)controller
{
  UIAlertController *page = [UIAlertController alertControllerWithTitle:@"Sottotitoli"
    message:_italian ? @"Per questo gioco esiste già una versione o una patch in italiano, molto migliore di una traduzione automatica."
                     : @"Traduzione automatica. Tocca una voce per cambiarla."
    preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexSubtitles *weak = self;
  __weak UIViewController *from = controller;
  for (int i = 0; i < 4 && !_italian; i++)
    [page addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@: %@", Titles()[i], Choices()[i][_set[i]]]
                                             style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
      [weak change:i];
      if (from)
        [weak openSettingsFrom:from];
    }]];
  [page addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
  [controller presentViewController:page animated:YES completion:nil];
}

- (void)change:(int)i
{
  _set[i] = (_set[i] + 1) % (int)Choices()[i].count;
  if (i) {
    [NSUserDefaults.standardUserDefaults setInteger:_set[i] forKey:[NSString stringWithFormat:@"retrodex_subtitles_%d", i]];
    if (!_strip.hidden)
      [self dress];
    return;
  }
  [NSFileManager.defaultManager createDirectoryAtURL:_switch.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
  [self.on ? @"on" : @"off" writeToURL:_switch atomically:YES encoding:NSUTF8StringEncoding error:nil];
  _last = nil;
  _failure = nil;
  _told = NO;
  _deaths = 0;
  _id++;
  _strip.hidden = YES;
  // Turned on, it starts at the next placeInWindow:over:under:.
  if (!self.on)
    [self stopTranslator];
}

@end
