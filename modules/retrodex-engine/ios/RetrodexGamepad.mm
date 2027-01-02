#import "RetrodexGamepad.h"
#import "RetrodexEmulator.h"
#import "RetrodexGameLauncher.h"
#import "RetrodexPadEditor.h"
#import "RetrodexSubtitles.h"
#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <atomic>
#include <math.h>
#include <stdlib.h>

// A controller hides the touch pad. The simulator always reports a virtual
// one, which would hide the pad in every test screenshot: ignore it there.
static BOOL RetrodexControllerConnected(void)
{
#if TARGET_OS_SIMULATOR
  return NO;
#else
  return GCController.controllers.count > 0;
#endif
}


// On-screen gamepad shown over the game on iPhone: the same Nintendo-style
// layout and keys as the Android one (android/.../gamepad_layout.xml and
// GamepadConfig.java). Each button sends to SDL the keyboard key that mkxp-z
// binds by default to an RGSS button:
//   A (right)  -> C  (confirm)      B (bottom) -> X (back)
//   X (top)    -> Z  (menu)         Y (left)   -> D (special)
//   L -> Q, R -> W, START -> Z (menu), SELECT -> A.

typedef int SDLScancode;
// SDL internals, linked from the engine library (libSDL2.a). They update
// SDL's keyboard state and queue SDL_KEYDOWN/SDL_KEYUP like a real keyboard.
extern "C" int SDL_SendKeyboardKey(unsigned char state, SDLScancode scancode);
extern "C" int SDL_SendQuit(void);

enum {
  kScanA = 4, kScanC = 6, kScanD = 7, kScanQ = 20, kScanW = 26, kScanX = 27, kScanZ = 29,
  kScanF1 = 58, kScanScrollLock = 71, kScanRight = 79, kScanLeft = 80, kScanDown = 81, kScanUp = 82,
};

static const CGFloat kOpacity = 0.45;

NSString *const RetrodexInGameMenuNotification = @"RetrodexInGameMenu";

// Texts of the in-game menu, in the app's language (RETRODEX_LANG, set from
// the preload): the same words as the Android side menu (values-*/strings.xml).
static NSString *MenuText(NSString *key)
{
  static NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *table;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    table = @{
      @"it": @{ @"title": @"Menu", @"library": @"Torna alla libreria", @"controls": @"Comandi", @"import": @"Importa salvataggi",
                @"export": @"Esporta salvataggi", @"close": @"Chiudi",
                @"report": @"Segnala un problema", @"reported": @"Segnalazione salvata: verrà inviata quando torni alla Libreria." },
      @"en": @{ @"title": @"Menu", @"library": @"Back to library", @"controls": @"Controls", @"import": @"Import saves",
                @"export": @"Export saves", @"close": @"Close",
                @"report": @"Report a problem", @"reported": @"Report saved: it will be sent when you go back to the Library." },
      @"es": @{ @"title": @"Menú", @"library": @"Volver a la biblioteca", @"controls": @"Controles", @"import": @"Importar partidas",
                @"export": @"Exportar partidas", @"close": @"Cerrar",
                @"report": @"Informar de un problema", @"reported": @"Informe guardado: se enviará cuando vuelvas a la Biblioteca." },
      @"fr": @{ @"title": @"Menu", @"library": @"Retour à la bibliothèque", @"controls": @"Commandes", @"import": @"Importer les sauvegardes",
                @"export": @"Exporter les sauvegardes", @"close": @"Fermer",
                @"report": @"Signaler un problème", @"reported": @"Signalement enregistré : il sera envoyé quand tu reviendras à la Bibliothèque." },
    };
  });
  const char *env = getenv("RETRODEX_LANG");
  NSString *lang = env ? @(env) : @"en";
  NSDictionary *t = table[lang] ?: table[@"en"];
  return t[key] ?: key;
}

// Android sizes are in "sdp" (screen-scaled dp): 1 sdp = shortest side / 300.
// Capped, so the buttons on an iPad are not twice as big as on a phone.
static CGFloat RetrodexPadUnit(CGSize size)
{
  return MIN(MIN(size.width, size.height) / 300.0, 1.5);
}

// On a phone (wide screen) the game leaves room at the sides for the pad. An
// iPad is almost 4:3 like the games, so the game would fill it and sit under
// the buttons: shrink it so the pad has its own bands at the sides, as on a
// phone. 1 = no change.
static CGFloat RetrodexGameScale(CGSize size)
{
  CGFloat w = MAX(size.width, size.height), h = MIN(size.width, size.height);
  if (w / h > 1.7)
    return 1;
  CGFloat u = RetrodexPadUnit(size);
  CGFloat side = 160 * u;              // d-pad / face buttons and their margins
  CGFloat game = MIN(w, h * 4.0 / 3.0); // width of a 4:3 game fitted to the screen
  return MAX(0.5, MIN(1, (w - 2 * side) / game));
}

#pragma mark - Button

@interface RetrodexPadButton : UIView
@property (nonatomic) SDLScancode scancode;
@property (nonatomic, copy) NSString *label;
@property (nonatomic) BOOL round;
@property (nonatomic) BOOL pressed;
@property (nonatomic) BOOL lit; // the speed button while the game goes faster
@end

@implementation RetrodexPadButton

- (instancetype)initWithLabel:(NSString *)label scancode:(SDLScancode)scancode round:(BOOL)round
{
  if ((self = [super initWithFrame:CGRectZero])) {
    _label = [label copy];
    _scancode = scancode;
    _round = round;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = YES;
    self.contentMode = UIViewContentModeRedraw;
  }
  return self;
}

- (void)setPressed:(BOOL)pressed
{
  if (_pressed == pressed)
    return;
  _pressed = pressed;
  SDL_SendKeyboardKey(pressed ? 1 : 0, _scancode);
  [self setNeedsDisplay];
}

- (void)setLit:(BOOL)lit
{
  _lit = lit;
  self.alpha = lit ? 0.9 : kOpacity;
  [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect
{
  UIColor *violet = [UIColor colorWithRed:91 / 255.0 green:63 / 255.0 blue:217 / 255.0 alpha:0.9];
  UIColor *mint = [UIColor colorWithRed:124 / 255.0 green:1 blue:196 / 255.0 alpha:1];
  CGRect r = CGRectInset(self.bounds, 1.5, 1.5);
  UIBezierPath *shape = _round
    ? [UIBezierPath bezierPathWithOvalInRect:r]
    : [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:r.size.height / 2];
  [_lit && !_pressed ? violet : [UIColor colorWithWhite:_pressed ? 0.55 : 0.15 alpha:0.85] setFill];
  [shape fill];
  [_lit ? mint : [UIColor colorWithWhite:1 alpha:0.9] setStroke];
  shape.lineWidth = 2;
  [shape stroke];

  CGFloat size = _round ? r.size.height * 0.42 : r.size.height * 0.5;
  NSDictionary *attrs = @{
    NSFontAttributeName: [UIFont systemFontOfSize:size weight:UIFontWeightBold],
    NSForegroundColorAttributeName: _lit ? mint : UIColor.whiteColor,
  };
  CGSize text = [_label sizeWithAttributes:attrs];
  [_label drawAtPoint:CGPointMake(CGRectGetMidX(r) - text.width / 2, CGRectGetMidY(r) - text.height / 2)
       withAttributes:attrs];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.pressed = YES; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.pressed = NO; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.pressed = NO; }

@end

#pragma mark - D-pad

@interface RetrodexPadDPad : UIView
@property (nonatomic) SDLScancode held; // 0 = none
@end

@implementation RetrodexPadDPad

- (instancetype)init
{
  if ((self = [super initWithFrame:CGRectZero])) {
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
  }
  return self;
}

- (void)setHeld:(SDLScancode)held
{
  if (_held == held)
    return;
  if (_held)
    SDL_SendKeyboardKey(0, _held);
  _held = held;
  if (held)
    SDL_SendKeyboardKey(1, held);
  [self setNeedsDisplay];
}

// 4-way, like the Android pad with diagonalMovement = false.
- (void)track:(UITouch *)touch
{
  CGPoint p = [touch locationInView:self];
  CGFloat dx = p.x - CGRectGetMidX(self.bounds), dy = p.y - CGRectGetMidY(self.bounds);
  if (hypot(dx, dy) < self.bounds.size.width * 0.08) {
    self.held = 0;
    return;
  }
  if (fabs(dx) > fabs(dy))
    self.held = dx > 0 ? kScanRight : kScanLeft;
  else
    self.held = dy > 0 ? kScanDown : kScanUp;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self track:touches.anyObject]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self track:touches.anyObject]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.held = 0; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.held = 0; }

- (void)drawRect:(CGRect)rect
{
  CGFloat s = self.bounds.size.width, arm = s / 3;
  CGRect h = CGRectMake(1.5, arm, s - 3, arm), v = CGRectMake(arm, 1.5, arm, s - 3);
  UIBezierPath *cross = [UIBezierPath bezierPathWithRoundedRect:h cornerRadius:6];
  [cross appendPath:[UIBezierPath bezierPathWithRoundedRect:v cornerRadius:6]];
  cross.usesEvenOddFillRule = NO;
  [[UIColor colorWithWhite:0.15 alpha:0.85] setFill];
  [cross fill];

  CGRect lit = CGRectZero;
  switch (_held) {
    case kScanUp: lit = CGRectMake(arm, 0, arm, arm); break;
    case kScanDown: lit = CGRectMake(arm, 2 * arm, arm, arm); break;
    case kScanLeft: lit = CGRectMake(0, arm, arm, arm); break;
    case kScanRight: lit = CGRectMake(2 * arm, arm, arm, arm); break;
  }
  if (!CGRectIsEmpty(lit)) {
    [[UIColor colorWithWhite:0.55 alpha:0.9] setFill];
    UIRectFill(CGRectInset(lit, 2, 2));
  }

  // Outline of the cross.
  UIBezierPath *outline = [UIBezierPath bezierPath];
  CGFloat a = arm, b = 2 * arm, e = s - 1.5, o = 1.5;
  [outline moveToPoint:CGPointMake(a, o)];
  [outline addLineToPoint:CGPointMake(b, o)];
  [outline addLineToPoint:CGPointMake(b, a)];
  [outline addLineToPoint:CGPointMake(e, a)];
  [outline addLineToPoint:CGPointMake(e, b)];
  [outline addLineToPoint:CGPointMake(b, b)];
  [outline addLineToPoint:CGPointMake(b, e)];
  [outline addLineToPoint:CGPointMake(a, e)];
  [outline addLineToPoint:CGPointMake(a, b)];
  [outline addLineToPoint:CGPointMake(o, b)];
  [outline addLineToPoint:CGPointMake(o, a)];
  [outline addLineToPoint:CGPointMake(a, a)];
  [outline closePath];
  outline.lineWidth = 2;
  [[UIColor colorWithWhite:1 alpha:0.9] setStroke];
  [outline stroke];
}

@end

#pragma mark - Overlay

@interface RetrodexGamepad ()
// The picture of a game played upright moved: shows it there.
+ (void)placePicture;
@end

@interface RetrodexGamepadView : UIView
// Upright: where the game's picture goes in this view; empty with the phone on its side.
@property (nonatomic, readonly) CGRect picture;
// From the Settings, where no game runs: see setupViewUpright:onClose:.
- (instancetype)initForSetupUpright:(BOOL)upright onClose:(void (^)(void))onClose;
@end

@implementation RetrodexGamepadView {
  RetrodexPadDPad *_dpad;
  RetrodexPadButton *_a, *_b, *_x, *_y, *_l, *_r, *_start, *_select, *_speed;
  UIButton *_menuButton;
  UIView *_scrim;
  UIView *_panel;
  retrodex::PadLayout _home; // the buttons where the app puts them
  CGRect _area;              // where _home is in this view
  __weak UIView *_filterPage; // the list of the picture filters, while it is open
  RetrodexPadEditor *_editor; // open while the player moves the buttons
  BOOL _hasSpeed;             // the preload has a speed for this game
  BOOL _upright;              // the player holds the phone upright (the Settings)
  double _shape;              // upright: how high the game's picture is, for one of width
  retrodex::DsScreens _pictureHome; // upright: the picture where the app puts it, in _area
  retrodex::DsScreens _placed;      // and where it is
  UIImageView *_sample;             // from the Settings: a picture in place of the game
  void (^_onSetupClose)(void);      // and what closes the page there
  BOOL _setupWaited;                // the turn did not come: see layoutSubviews
}

- (instancetype)init { return [self initUpright:RetrodexGameLauncher.upright]; }

// From the Settings (RetrodexGamepad setupViewUpright:onClose:): no game runs,
// the page opens at once and closing it closes all.
- (instancetype)initForSetupUpright:(BOOL)upright onClose:(void (^)(void))onClose
{
  if ((self = [self initUpright:upright])) {
    _onSetupClose = [onClose copy];
    _hasSpeed = YES; // most games have the speed button: it has its place too
    _sample = [[UIImageView alloc] initWithImage:RetrodexSampleGame(640, 480, 0)];
    _sample.layer.magnificationFilter = kCAFilterNearest;
    [self insertSubview:_sample atIndex:0];
  }
  return self;
}

- (instancetype)initUpright:(BOOL)upright
{
  if ((self = [super initWithFrame:CGRectZero])) {
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _upright = upright;
    _shape = 0.75;
    _dpad = [RetrodexPadDPad new];
    _a = [[RetrodexPadButton alloc] initWithLabel:@"A" scancode:kScanC round:YES];
    _b = [[RetrodexPadButton alloc] initWithLabel:@"B" scancode:kScanX round:YES];
    _x = [[RetrodexPadButton alloc] initWithLabel:@"X" scancode:kScanZ round:YES];
    _y = [[RetrodexPadButton alloc] initWithLabel:@"Y" scancode:kScanD round:YES];
    _l = [[RetrodexPadButton alloc] initWithLabel:@"L" scancode:kScanQ round:NO];
    _r = [[RetrodexPadButton alloc] initWithLabel:@"R" scancode:kScanW round:NO];
    _start = [[RetrodexPadButton alloc] initWithLabel:@"START" scancode:kScanZ round:NO];
    _select = [[RetrodexPadButton alloc] initWithLabel:@"SELECT" scancode:kScanA round:NO];
    _speed = [[RetrodexPadButton alloc] initWithLabel:@"1x" scancode:kScanScrollLock round:NO];
    _speed.hidden = YES;
    for (UIView *v in @[_dpad, _a, _b, _x, _y, _l, _r, _start, _select, _speed]) {
      v.alpha = kOpacity;
      [self addSubview:v];
    }
    // Opens the in-game menu (like the Android side menu): back to the
    // library and the saves.
    _menuButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_menuButton setImage:[UIImage systemImageNamed:@"line.3.horizontal.circle.fill"] forState:UIControlStateNormal];
    _menuButton.tintColor = UIColor.whiteColor;
    // The drawing as big as the button, also on an iPad.
    _menuButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
    _menuButton.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
    _menuButton.alpha = kOpacity;
    _menuButton.accessibilityLabel = MenuText(@"title");
    [_menuButton addTarget:self action:@selector(openMenu) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_menuButton];
  }
  return self;
}

- (UIButton *)menuItem:(NSString *)title action:(SEL)action
{
  UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
  [b setTitle:title forState:UIControlStateNormal];
  [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
  b.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
  b.titleLabel.adjustsFontSizeToFitWidth = YES;
  b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
  b.layer.cornerRadius = 10;
  [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [b.heightAnchor constraintEqualToConstant:48].active = YES;
  return b;
}

- (void)openMenu
{
  if (_scrim)
    return;
  // Lift every key the pad holds, so the hero doesn't keep walking.
  for (UIView *v in self.subviews) {
    if ([v isKindOfClass:RetrodexPadButton.class])
      ((RetrodexPadButton *)v).pressed = NO;
    else if ([v isKindOfClass:RetrodexPadDPad.class])
      ((RetrodexPadDPad *)v).held = 0;
  }

  _scrim = [[UIView alloc] initWithFrame:self.bounds];
  _scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  _scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
  [_scrim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeMenu)]];
  [self addSubview:_scrim];

  UILabel *title = [UILabel new];
  title.text = @"Retrodex";
  title.textColor = UIColor.whiteColor;
  title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];

  UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
    title,
    [self menuItem:MenuText(@"library") action:@selector(backToLibrary)],
    [self menuItem:MenuText(@"controls") action:@selector(showControls)],
    [self menuItem:RetrodexSubtitles.menuTitle action:@selector(showSubtitles)],
    [self menuItem:RetrodexEmulator.filterTitle action:@selector(showFilters)],
    [self menuItem:RetrodexPadText(_upright ? @"screens_title" : @"title") action:@selector(moveButtons)],
    [self menuItem:RetrodexPadText(_upright ? @"screens_restore_menu" : @"restore_menu") action:@selector(restoreButtons)],
    [self menuItem:MenuText(@"import") action:@selector(importSaves)],
    [self menuItem:MenuText(@"export") action:@selector(exportSaves)],
    [self menuItem:MenuText(@"report") action:@selector(reportProblem)],
    [self menuItem:MenuText(@"close") action:@selector(closeMenu)],
  ]];
  // Only when some button, or the picture, was moved.
  stack.arrangedSubviews[6].hidden = RetrodexPadSaved(self.kind).empty() && (!_upright || RetrodexPadSaved(RetrodexPadScreens(self.kind)).empty());
  stack.axis = UILayoutConstraintAxisVertical;
  stack.spacing = 12;
  stack.translatesAutoresizingMaskIntoConstraints = NO;

  _panel = [UIView new];
  _panel.backgroundColor = [UIColor colorWithRed:22 / 255.0 green:22 / 255.0 blue:22 / 255.0 alpha:1];
  _panel.translatesAutoresizingMaskIntoConstraints = NO;
  // Taller than some phones on their side.
  UIScrollView *scroll = [UIScrollView new];
  scroll.translatesAutoresizingMaskIntoConstraints = NO;
  scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  [scroll addSubview:stack];
  [_panel addSubview:scroll];
  [self addSubview:_panel];

  UILayoutGuide *safe = self.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [_panel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
    [_panel.topAnchor constraintEqualToAnchor:self.topAnchor],
    [_panel.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    [_panel.trailingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:300],
    [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
    [scroll.trailingAnchor constraintEqualToAnchor:_panel.trailingAnchor constant:-20],
    [scroll.topAnchor constraintEqualToAnchor:_panel.topAnchor],
    [scroll.bottomAnchor constraintEqualToAnchor:_panel.bottomAnchor],
    [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
    [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
    [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
    [stack.topAnchor constraintGreaterThanOrEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
    [stack.bottomAnchor constraintLessThanOrEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
    [stack.centerYAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.centerYAnchor],
    // Centred when there is room.
    [scroll.contentLayoutGuide.heightAnchor constraintGreaterThanOrEqualToAnchor:scroll.frameLayoutGuide.heightAnchor],
  ]];
  NSLayoutConstraint *tight = [scroll.contentLayoutGuide.heightAnchor constraintEqualToConstant:0];
  tight.priority = UILayoutPriorityDefaultLow;
  tight.active = YES;

  // Slides in from the left, like on Android.
  [self layoutIfNeeded];
  _panel.transform = CGAffineTransformMakeTranslation(-_panel.bounds.size.width, 0);
  _scrim.alpha = 0;
  [UIView animateWithDuration:0.22 animations:^{
    self->_panel.transform = CGAffineTransformIdentity;
    self->_scrim.alpha = 1;
  }];
}

- (void)closeMenu
{
  UIView *panel = _panel, *scrim = _scrim;
  _panel = nil;
  _scrim = nil;
  [UIView animateWithDuration:0.2 animations:^{
    panel.transform = CGAffineTransformMakeTranslation(-panel.bounds.size.width, 0);
    scrim.alpha = 0;
  } completion:^(BOOL finished) {
    [panel removeFromSuperview];
    [scrim removeFromSuperview];
  }];
}

- (void)backToLibrary
{
  [self closeMenu];
  SDL_SendQuit();
}

// The pickers live in Swift (RetrodexSaves.swift): ask the module for them.
- (void)postMenuAction:(NSString *)action
{
  [self closeMenu];
  UIViewController *vc = self.window.rootViewController;
  while (vc.presentedViewController)
    vc = vc.presentedViewController;
  [NSNotificationCenter.defaultCenter postNotificationName:RetrodexInGameMenuNotification
                                                    object:vc
                                                  userInfo:@{ @"action": action }];
}

- (void)showSubtitles
{
  [self closeMenu];
  [RetrodexSubtitles openSettingsFrom:self.window.rootViewController closed:nil];
}

// The words first: the button under them stays in its place, almost invisible.
- (void)giveWayToSubtitles
{
  _menuButton.alpha = [RetrodexSubtitles covers:[self convertRect:_menuButton.frame toView:self.superview]] ? 0.06 : kOpacity;
}

// The preload opens the page of the controls with F1, as on a computer.
- (void)showControls
{
  [self closeMenu];
  SDL_SendKeyboardKey(1, kScanF1);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{
    SDL_SendKeyboardKey(0, kScanF1);
  });
}

- (NSArray<UIView *> *)keys
{
  NSArray<UIView *> *keys = @[_dpad, _a, _b, _x, _y, _l, _r, _select, _start];
  return _hasSpeed ? [keys arrayByAddingObject:_speed] : keys;
}

// The places of the buttons are kept apart for the phone upright.
- (NSString *)kind { return _upright ? RetrodexPadRPGPortrait : RetrodexPadRPG; }

- (CGRect)picture
{
  if (!_upright || CGRectIsEmpty(_area))
    return CGRectZero;
  const retrodex::DsRect &r = _placed.get(retrodex::DsScreens::kUpper);
  return CGRectMake(_area.origin.x + r.x, _area.origin.y + r.y, r.w, r.h());
}

// What the preload says in RETRODEX_SIZE: the size of the game's picture
// ("512x384"), also when the game changes it.
- (void)readShape
{
  int w = 0, h = 0;
  const char *said = getenv("RETRODEX_SIZE");
  // Not while the player places the picture: the page has its shape.
  if (!_upright || _editor || !said || sscanf(said, "%dx%d", &w, &h) != 2)
    return;
  // Not what no game is: a broken answer would hide the picture.
  double shape = w > 0 ? (double)h / w : 0;
  if (w < 160 || h < 120 || shape < 0.3 || shape > 2 || fabs(shape - _shape) < 0.001)
    return;
  _shape = shape;
  [self setNeedsLayout];
}

// What the preload says in RETRODEX_SPEED: "1x", "2x", "3x", or nothing in a
// game with a speed of its own.
- (void)readSpeed
{
  const char *said = getenv("RETRODEX_SPEED");
  BOOL has = said && *said;
  if (has && ![_speed.label isEqualToString:@(said)]) {
    _speed.label = @(said);
    _speed.lit = ![_speed.label isEqualToString:@"1x"];
  }
  if (has == _hasSpeed)
    return;
  _hasSpeed = has;
  if (!has)
    _speed.hidden = YES;
  [self setNeedsLayout];
}

/// The game goes on behind the list, and shows each filter as it is chosen.
- (void)showFilters
{
  if (_scrim)
    [self closeMenu];
  [_filterPage removeFromSuperview];
  __weak RetrodexGamepadView *weak = self;
  _filterPage = [RetrodexEmulator filterPageOver:self
      picked:^{
        [RetrodexGameLauncher useFilter];
        [weak showFilters]; // with the new one marked
      }
      closed:^{}];
}

- (void)moveButtons
{
  if (_scrim)
    [self closeMenu];
  if (_editor)
    return;
  for (UIView *v in self.keys) v.hidden = YES;
  _menuButton.enabled = NO;
  __weak RetrodexGamepadView *weak = self;
  _editor = [[RetrodexPadEditor alloc] initWithFrame:self.bounds onClose:^{
    RetrodexGamepadView *me = weak;
    if (!me) return;
    me->_editor = nil;
    if (me->_onSetupClose) {
      void (^close)(void) = me->_onSetupClose;
      me->_onSetupClose = nil;
      close();
      return;
    }
    me->_menuButton.enabled = YES;
    for (UIView *v in me.keys) v.hidden = NO;
    [me setNeedsLayout];
  }];
  _editor.onScreens = ^(const retrodex::DsScreens &screens) {
    RetrodexGamepadView *me = weak;
    if (!me) return;
    me->_placed = screens;
    [me placeSample];
    [RetrodexGamepad placePicture];
  };
  [self addSubview:_editor];
  [self showEditor];
}

- (void)showEditor
{
  [_editor showKind:self.kind layout:_home area:_area screens:_upright ? &_pictureHome : nullptr];
}

// From the Settings: the sample picture where a game's would be, upright in
// its place and sideways in the middle, as big as a game is.
- (void)placeSample
{
  if (!_sample)
    return;
  CGRect r = self.picture;
  if (!_upright) {
    CGSize all = self.bounds.size;
    // Smaller on an iPad, as the game is there.
    CGFloat w = MIN(all.width, all.height / _shape) * RetrodexGameScale(all);
    r = CGRectMake((all.width - w) / 2, (all.height - w * _shape) / 2, w, w * _shape);
  }
  _sample.frame = r;
}

- (void)restoreButtons
{
  [self closeMenu];
  __weak RetrodexGamepadView *weak = self;
  UIAlertController *ask = RetrodexPadRestoreAlert(self.kind, ^{ [weak setNeedsLayout]; }, nil);
  [self.window.rootViewController presentViewController:ask animated:YES completion:nil];
}

#if TARGET_OS_SIMULATOR
- (void)testButtons
{
  [self moveButtons];
  [_editor runTest];
}

- (void)testFilter:(NSUInteger)step
{
  NSArray<NSString *> *all = RetrodexEmulator.filters;
  if (step > all.count) {
    [_filterPage removeFromSuperview];
    return;
  }
  RetrodexEmulator.filter = all[step % all.count];
  [RetrodexGameLauncher useFilter];
  [self showFilters];
  printf("rpg filter test: %s, menu \"%s\"\n", RetrodexEmulator.filter.UTF8String, RetrodexEmulator.filterTitle.UTF8String);
  fflush(stdout);
}
#endif

- (void)importSaves { [self postMenuAction:@"import"]; }
- (void)exportSaves { [self postMenuAction:@"export"]; }

// "Report a problem", as in the Android side menu: saved by the module, sent
// from the Library. A short note says so, like Android's toast.
- (void)reportProblem
{
  [self postMenuAction:@"report"];
  UILabel *note = [UILabel new];
  note.text = MenuText(@"reported");
  note.numberOfLines = 0;
  note.textAlignment = NSTextAlignmentCenter;
  note.textColor = UIColor.whiteColor;
  note.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
  note.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.85];
  note.layer.cornerRadius = 14;
  note.clipsToBounds = YES;
  CGRect b = self.window.bounds;
  CGSize size = [note sizeThatFits:CGSizeMake(b.size.width - 64, CGFLOAT_MAX)];
  note.frame = CGRectMake((b.size.width - size.width - 32) / 2, b.size.height - size.height - 64, size.width + 32, size.height + 20);
  [self.window addSubview:note];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    [note removeFromSuperview];
  });
}

// Touches outside the buttons go to the game (mkxp-z reads them as the mouse).
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event
{
  UIView *hit = [super hitTest:point withEvent:event];
  return hit == self ? nil : hit;
}

- (void)layoutSubviews
{
  [super layoutSubviews];
  CGSize size = self.bounds.size;
  CGFloat u = RetrodexPadUnit(size);
  UIEdgeInsets safe = self.safeAreaInsets;
  CGFloat left = safe.left, right = size.width - safe.right, top = safe.top, bottom = size.height - safe.bottom;

  if (_upright) {
    // As a DS game held upright (RetrodexEmulator.mm): drawn for a 380 pt wide
    // screen, the buttons at its bottom.
    u = (right - left) / 380;
    auto y = ^CGFloat(CGFloat from) { return bottom - (780 - from) * u; };
    auto x = ^CGFloat(CGFloat from, CGFloat width) { return right - (from + width) * u; };
    _l.frame = CGRectMake(left + 14 * u, y(584), 84 * u, 30 * u);
    _r.frame = CGRectMake(x(14, 84), y(584), 84 * u, 30 * u);
    _dpad.frame = CGRectMake(left + 24 * u, y(626), 120 * u, 120 * u);
    _x.frame = CGRectMake(x(62, 44), y(620), 44 * u, 44 * u);
    _y.frame = CGRectMake(x(110, 44), y(664), 44 * u, 44 * u);
    _a.frame = CGRectMake(x(14, 44), y(664), 44 * u, 44 * u);
    _b.frame = CGRectMake(x(62, 44), y(708), 44 * u, 44 * u);
    _select.frame = CGRectMake(left + 132 * u, y(722), 54 * u, 24 * u);
    _start.frame = CGRectMake(left + 194 * u, y(722), 54 * u, 24 * u);
    _speed.frame = CGRectMake(left + 162 * u, y(640), 56 * u, 26 * u);
    CGFloat c = 30 * u;
    _menuButton.frame = CGRectMake((left + right - c) / 2, y(584), c, c);
  } else {
  CGFloat pad = 120 * u;
  _dpad.frame = CGRectMake(left + 14 * u, bottom - 14 * u - pad, pad, pad);

  CGFloat face = 132 * u, btn = 44 * u;
  CGRect f = CGRectMake(right - 10 * u - face, bottom - 8 * u - face, face, face);
  _x.frame = CGRectMake(CGRectGetMidX(f) - btn / 2, f.origin.y, btn, btn);
  _b.frame = CGRectMake(CGRectGetMidX(f) - btn / 2, CGRectGetMaxY(f) - btn, btn, btn);
  _y.frame = CGRectMake(f.origin.x, CGRectGetMidY(f) - btn / 2, btn, btn);
  _a.frame = CGRectMake(CGRectGetMaxX(f) - btn, CGRectGetMidY(f) - btn / 2, btn, btn);

  CGSize shoulder = CGSizeMake(60 * u, 22 * u), small = CGSizeMake(52 * u, 22 * u);
  _l.frame = (CGRect){ { left + 14 * u, top + 14 * u }, shoulder };
  _r.frame = (CGRect){ { right - 14 * u - shoulder.width, top + 14 * u }, shoulder };
  _select.frame = (CGRect){ { left + 18 * u, CGRectGetMaxY(_l.frame) + 10 * u }, small };
  _start.frame = (CGRect){ { right - 18 * u - small.width, CGRectGetMaxY(_r.frame) + 10 * u }, small };

  _speed.frame = (CGRect){ { _start.frame.origin.x, CGRectGetMaxY(_start.frame) + 10 * u }, small };

  CGFloat c = 30 * u;
  _menuButton.frame = CGRectMake(size.width / 2 - c / 2, top + 6 * u, c, c);
  }

  // Then where the player moved them.
  if (right <= left || bottom <= top)
    return;
  _area = CGRectMake(left, top, right - left, bottom - top);
  if (_upright) {
    _pictureHome = retrodex::DsScreens::upright(_area.size.width, _area.size.height, 0, _shape);
    _placed = _pictureHome;
    _placed.load(RetrodexPadSaved(RetrodexPadScreens(self.kind)));
  }
  _home = retrodex::PadLayout(_area.size.width, _area.size.height, u);
  const char *ids[] = { "+", "A", "B", "X", "Y", "L", "R", "SELECT", "START", "SPEED" };
  NSArray<UIView *> *keys = self.keys;
  for (NSUInteger i = 0; i < keys.count; i++) {
    CGRect r = CGRectOffset(keys[i].frame, -left, -top);
    _home.add(ids[i], r.origin.x, r.origin.y, r.size.width, r.size.height, i >= 1 && i <= 4);
  }
  CGRect m = CGRectOffset(_menuButton.frame, -left, -top);
  _home.setMenu(m.origin.x, m.origin.y, m.size.width, m.size.height);
  _speed.hidden = !_hasSpeed || _editor;
  std::string saved = RetrodexPadSaved(self.kind);
  if (!saved.empty()) {
    retrodex::PadLayout now = _home;
    now.load(saved);
    for (NSUInteger i = 0; i < keys.count; i++) {
      const retrodex::PadKey &k = now.keys[i];
      keys[i].frame = CGRectMake(left + k.x - k.w / 2, top + k.y - k.h / 2, k.w, k.h);
    }
    // Where the player had moved another button before there was this one: the
    // page of the controls has the speed too, and "Button layout" shows both
    // to part them.
    for (const std::string &pair : now.clashes())
      if (("|" + pair + "|").find("|SPEED|") != std::string::npos) _speed.hidden = YES;
  }
  // The page goes on with what is not saved yet, and shows the picture there.
  // From the Settings it opens by itself, once the buttons have their places.
  // Not on the screen as it was a moment before the turn (the Settings stand):
  // places read at that size would not be the saved ones, and the page would
  // ask to save them. A screen that does not turn gets the page all the same.
  if (_onSetupClose && !_editor) {
    if ((size.height > size.width) == _upright || _setupWaited) {
      [self moveButtons];
    } else {
      __weak RetrodexGamepadView *weak = self;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        RetrodexGamepadView *me = weak;
        if (!me) return;
        me->_setupWaited = YES;
        [me setNeedsLayout];
      });
    }
  } else {
    [self showEditor];
  }
  [self placeSample];
  [RetrodexGamepad placePicture];
}

@end

#pragma mark - Attaching to the game window

@implementation RetrodexGamepad

+ (UIView *)setupViewUpright:(BOOL)upright onClose:(void (^)(void))onClose
{
  return [[RetrodexGamepadView alloc] initForSetupUpright:upright onClose:onClose];
}

static NSTimer *sTimer;
static __weak RetrodexGamepadView *sView;
static __weak UIWindow *sAppWindow;

+ (UIView *)gameRootView
{
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if (![scene isKindOfClass:UIWindowScene.class])
      continue;
    for (UIWindow *w in ((UIWindowScene *)scene).windows) {
      if ([NSStringFromClass(w.class) isEqualToString:@"SDL_uikitwindow"])
        return w.rootViewController.view;
    }
  }
  return nil;
}

// A game played upright has a place for its picture (RetrodexDsScreens.h).
// SDL's view covers the window, and the game draws itself in the middle of it,
// as big as fits: the view is made smaller and moved, so that the picture
// comes where it belongs, and up while the keyboard would cover it.
static void RetrodexPlacePicture(UIView *root, CGRect picture)
{
  UIWindow *window = root.window;
  if (!window || CGRectIsEmpty(picture))
    return;
  CGSize all = window.bounds.size;
  // Setting the frame of a scaled view sets a wrong size: back to the window's first.
  if (!CGSizeEqualToSize(root.bounds.size, all)) {
    root.transform = CGAffineTransformIdentity;
    root.frame = window.bounds;
  }
  CGFloat scale = picture.size.width / MIN(all.width, all.height * picture.size.width / picture.size.height);
  CGAffineTransform want = CGAffineTransformMakeScale(scale, scale);
  if (!CGAffineTransformEqualToTransform(root.transform, want))
    root.transform = want;
  // SDL keeps the height in the coordinates of the scaled view.
  UIViewController *sdl = window.rootViewController;
  CGFloat keyboard = [sdl isKindOfClass:NSClassFromString(@"SDL_uikitviewcontroller")] ? [[sdl valueForKey:@"keyboardHeight"] doubleValue] * scale : 0;
  CGFloat up = MAX(0, MIN(picture.origin.y, CGRectGetMaxY(picture) - (all.height - keyboard)));
  CGPoint centre = CGPointMake(CGRectGetMidX(picture), CGRectGetMidY(picture) - up);
  if (!CGPointEqualToPoint(root.center, centre))
    root.center = centre;
}

#if TARGET_OS_SIMULATOR
// RETRODEX_TEST_UPRIGHT: some seconds after the start says whether the phone
// stands and the picture is where it belongs, above L and R; then asks the
// system to lay the game on its side, which must change nothing.
static void RetrodexTestUpright(UIView *root, CGRect picture)
{
  static CFTimeInterval start;
  static int step;
  if (!getenv("RETRODEX_TEST_UPRIGHT") || step == 2)
    return;
  CFTimeInterval now = CACurrentMediaTime();
  if (!start) start = now;
  UIWindow *window = root.window;
  CGSize all = window.bounds.size;
  BOOL tall = all.height > all.width && UIInterfaceOrientationIsPortrait(window.windowScene.interfaceOrientation);
  if (step == 0 && now - start > 5) {
    step = 1;
    // The game draws itself in the middle of its view, as big as fits.
    CGRect f = root.frame;
    CGFloat width = MIN(f.size.width, f.size.height * picture.size.width / picture.size.height);
    CGFloat buttons = all.height - window.safeAreaInsets.bottom - retrodex::DsScreens::kButtons * (all.width - window.safeAreaInsets.left - window.safeAreaInsets.right) / 380;
    BOOL placed = !CGRectIsEmpty(picture) && fabs(width - picture.size.width) < 1 && fabs(CGRectGetMidX(f) - CGRectGetMidX(picture)) < 1 &&
                  fabs(CGRectGetMidY(f) - CGRectGetMidY(picture)) < 1 && CGRectContainsRect(CGRectInset(window.bounds, -1, -1), picture) &&
                  picture.size.width > all.width * 0.8 && CGRectGetMaxY(picture) <= buttons + 1;
    printf("upright test: start %s tall %d placed %d window %.0fx%.0f picture %.0f,%.0f %.0fx%.0f game %s\n", tall && placed ? "ok" : "WRONG", tall, placed,
           all.width, all.height, picture.origin.x, picture.origin.y, picture.size.width, picture.size.height, getenv("RETRODEX_SIZE") ?: "unknown");
    if (@available(iOS 16.0, *))
      [window.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskLandscapeRight]
                                                  errorHandler:^(NSError *e) { printf("upright test: the turn was refused\n"); fflush(stdout); }];
  } else if (step == 1 && now - start > 8) {
    step = 2;
    printf("upright test: turned %s window %.0fx%.0f\n", tall ? "ok" : "WRONG", all.width, all.height);
  }
  fflush(stdout);
}
#endif

+ (void)placePicture
{
  UIView *root = [self gameRootView];
  if (root && sView.superview == root.window)
    RetrodexPlacePicture(root, sView.picture);
}

// SDL moves the game's view when the keyboard opens or closes by setting its
// frame. With the view scaled (iPad, see RetrodexGameScale) that changes its
// size too: the picture grew under the buttons, and its surface was replaced
// while the game was drawing on it. Scaled, the view is only moved: up into the
// free space above it, as far as the keyboard covers it.
static void (*sUpdateKeyboard)(id, SEL);
static void RetrodexUpdateKeyboard(UIViewController *self, SEL _cmd)
{
  UIView *view = self.view;
  if (view.window && RetrodexGameLauncher.upright) {
    [RetrodexGamepad placePicture];
    return;
  }
  if (!view.window || CGAffineTransformIsIdentity(view.transform)) {
    sUpdateKeyboard(self, _cmd);
    return;
  }
  CGRect window = view.window.bounds;
  // SDL keeps the height in the coordinates of the scaled view.
  CGFloat keyboard = [[self valueForKey:@"keyboardHeight"] doubleValue] * view.transform.d;
  CGFloat margin = (window.size.height - view.frame.size.height) / 2;
  CGFloat up = MAX(0, MIN(margin, keyboard - margin));
  view.center = CGPointMake(CGRectGetMidX(window), CGRectGetMidY(window) - up);
}

+ (void)keepSizeWithKeyboard
{
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    Method method = class_getInstanceMethod(NSClassFromString(@"SDL_uikitviewcontroller"), NSSelectorFromString(@"updateKeyboard"));
    if (method)
      sUpdateKeyboard = (void (*)(id, SEL))method_setImplementation(method, (IMP)RetrodexUpdateKeyboard);
  });
}

// When the screen was last refreshed and how often it is: the engine draws the
// movement of a 40 frames game at the screen's own 60 (engine/ios/patches/0112).
static CADisplayLink *sScreenLink;
static std::atomic<double> sLastRefresh, sRefreshPeriod;

extern "C" bool RetrodexVsync(double *last, double *period)
{
#if TARGET_OS_SIMULATOR
  if (getenv("RETRODEX_TEST_NO_SMOOTH"))
    return false;
#endif
  *last = sLastRefresh;
  *period = sRefreshPeriod;
  // A link that stopped (the app is in the background) says nothing.
  return *period > 0 && CACurrentMediaTime() - *last < 0.5;
}

#if TARGET_OS_SIMULATOR
static CFTimeInterval sGameStart;
#endif

// SDL creates its window once the game starts, and may replace its view: keep
// the gamepad on top of whatever SDL shows.
+ (void)tick
{
  UIView *root = [self gameRootView];
  if (!root)
    return;
  // The game window must stay the key window: when another window takes it
  // (e.g. after rotating an iPad) SDL tells the game it lost focus, and the
  // game stops reading the keys the gamepad sends.
  UIWindow *gameWindow = root.window;
  if (sAppWindow && !getenv("RETRODEX_TEST_NO_KEY") && gameWindow.isHidden == NO && !gameWindow.isKeyWindow && !gameWindow.rootViewController.presentedViewController)
    [gameWindow makeKeyWindow];
  UIWindow *app = sAppWindow;
  if (app && !app.hidden && gameWindow.isKeyWindow && !getenv("RETRODEX_TEST_NO_HIDE"))
    app.hidden = YES;
  // An iPad does not turn the screen by itself when the window on top only
  // allows landscape (an iPhone does): ask for it. The same for a game played
  // upright on an iPad that lies on its side.
  BOOL upright = RetrodexGameLauncher.upright;
  if (@available(iOS 16.0, *)) {
    UIWindowScene *scene = gameWindow.windowScene;
    static CFTimeInterval lastAsk;
    CFTimeInterval now = CACurrentMediaTime();
    BOOL turned = scene && (upright ? UIInterfaceOrientationIsLandscape(scene.interfaceOrientation) : UIInterfaceOrientationIsPortrait(scene.interfaceOrientation));
    if (turned && gameWindow.isKeyWindow && now - lastAsk > 1.5) {
      lastAsk = now;
      [gameWindow.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
      UIWindowSceneGeometryPreferencesIOS *prefs = [[UIWindowSceneGeometryPreferencesIOS alloc]
        initWithInterfaceOrientations:upright ? UIInterfaceOrientationMaskPortrait : UIInterfaceOrientationMaskLandscape];
      [scene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *error) {
        NSLog(@"[Retrodex] %s request failed: %@", upright ? "portrait" : "landscape", error);
      }];
    }
  }

#if TARGET_OS_SIMULATOR
  // Compatibility check: RETRODEX_TEST_PRESS_A = seconds during which A is
  // pressed every 2 s from the game's start (answers first-launch prompts
  // such as the language choice, through the same keys as the pad).
  if (const char *pressFor = getenv("RETRODEX_TEST_PRESS_A")) {
    static CFTimeInterval gameStart;
    static NSUInteger ticks;
    CFTimeInterval t = CACurrentMediaTime();
    if (!gameStart) gameStart = t;
    if (t - gameStart < atof(pressFor)) {
      ticks++;
      if (ticks % 8 == 0) SDL_SendKeyboardKey(1, kScanC);
      else if (ticks % 8 == 1) SDL_SendKeyboardKey(0, kScanC);
    }
  }
  // RETRODEX_TEST_RPG_EXIT = seconds after each start: "Back to library", as
  // from the menu (with RETRODEX_AUTOPLAY_TIMES the game is then opened again).
  const char *leave = getenv("RETRODEX_TEST_RPG_EXIT");
  if (leave && sView && sGameStart && CACurrentMediaTime() - sGameStart > atof(leave)) {
    sGameStart = 0;
    [sView backToLibrary];
  }
  // RETRODEX_TEST_PAD = seconds after the start: moves the on-screen buttons;
  // RETRODEX_TEST_MENU = seconds after the start: opens the menu.
  static CFTimeInterval padStart;
  static BOOL padDone, menuDone;
  if (!padStart) padStart = CACurrentMediaTime();
  const char *pad = getenv("RETRODEX_TEST_PAD"), *menu = getenv("RETRODEX_TEST_MENU");
  if (pad && !padDone && sView && CACurrentMediaTime() - padStart > atof(pad)) {
    padDone = YES;
    [sView testButtons];
  }
  // RETRODEX_TEST_FILTERS = seconds after the start: the page of the filters,
  // each one for 4 seconds (none is the last), then back to the game.
  static NSUInteger filterStep;
  const char *filters = getenv("RETRODEX_TEST_FILTERS");
  if (filters && sView && filterStep <= RetrodexEmulator.filters.count &&
      CACurrentMediaTime() - padStart > atof(filters) + 4 * filterStep)
    [sView testFilter:++filterStep];
  if (menu && !menuDone && sView && CACurrentMediaTime() - padStart > atof(menu)) {
    menuDone = YES;
    [sView openMenu];
  }
#endif

  // The pad lives in the game window, above SDL's view (which may be scaled).
  // With a controller connected it goes away.
  BOOL controller = RetrodexControllerConnected();
  RetrodexGamepadView *view = sView;
  if (view && view.superview == gameWindow) {
    if (gameWindow.subviews.lastObject != view)
      [gameWindow bringSubviewToFront:view];
    [view readSpeed];
    [view readShape];
  } else {
    [view removeFromSuperview];
    view = [RetrodexGamepadView new];
    view.frame = gameWindow.bounds;
    [gameWindow addSubview:view];
    sView = view;
  }
  view.hidden = controller;
  [RetrodexSubtitles placeInWindow:gameWindow over:root under:view];
  [view giveWayToSubtitles];

  if (upright) {
    // The picture where the pad says, from the first moment.
    [view layoutIfNeeded];
    RetrodexPlacePicture(root, view.picture);
#if TARGET_OS_SIMULATOR
    RetrodexTestUpright(root, view.picture);
#endif
    return;
  }
  // With a controller the game gets the whole screen back.
  CGFloat scale = (controller || getenv("RETRODEX_TEST_NO_SCALE")) ? 1 : RetrodexGameScale(gameWindow.bounds.size);
  CGAffineTransform want = CGAffineTransformMakeScale(scale, scale);
  if (!CGAffineTransformEqualToTransform(root.transform, want))
    root.transform = want;
}

+ (void)startHidingAppWindow:(UIWindow *)appWindow
{
  [self start];
  sAppWindow = appWindow;
}

#if TARGET_OS_SIMULATOR
// What the keyboard itself sends, to tell a letter lost on the way to the game
// from one that was never typed (engine/ios/test/add).
+ (void)logTyping
{
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    for (NSNotificationName name in @[UITextFieldTextDidChangeNotification, UIKeyboardWillShowNotification, UIKeyboardWillHideNotification])
      [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
        NSString *text = [n.object isKindOfClass:UITextField.class] ? [[n.object text] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] : @"";
        NSLog(@"[Retrodex] typing %.3f %@ '%@'", CACurrentMediaTime(), name, text.length > 24 ? [text substringFromIndex:text.length - 24] : text);
      }];
  });
}
#endif

+ (void)screenRefreshed:(CADisplayLink *)link
{
  sRefreshPeriod = link.duration;
  sLastRefresh = link.timestamp;
}

#if TARGET_OS_SIMULATOR
// RETRODEX_TEST_RESIZE = seconds during which the game's view changes size
// without a pause, while the game draws on its own thread, as when the phone
// turns or the keyboard opens (engine/ios/sdl-patches/0002). Then the view
// goes back to its size and the drawing thread must have followed.
+ (void)testResize
{
  const char *seconds = getenv("RETRODEX_TEST_RESIZE");
  if (!seconds)
    return;
  __block CFTimeInterval begin = 0, end = 0;
  __block int changes = 0;
  NSTimer *timer = [NSTimer timerWithTimeInterval:0.01 repeats:YES block:^(NSTimer *t) {
    UIView *root = [RetrodexGamepad gameRootView];
    if (!root)
      return;
    CFTimeInterval now = CACurrentMediaTime();
    if (!begin)
      begin = now;
    CGRect full = CGRectMake(0, 0, root.window.bounds.size.width, root.window.bounds.size.height);
    if (now - begin < atof(seconds)) {
      changes++;
      root.bounds = CGRectInset(full, changes % 20, changes % 20);
      [root layoutIfNeeded];
    } else if (!end) {
      end = now;
      root.bounds = full;
      [root layoutIfNeeded];
    } else if (now - end > 1) {
      [t invalidate];
      Ivar left = class_getInstanceVariable(root.class, "resizePending");
      BOOL pending = left && [[root valueForKey:@"resizePending"] boolValue];
      int width = [[root valueForKey:@"backingWidth"] intValue], want = (int)(full.size.width * root.contentScaleFactor);
      printf("resize test: %s, %d changes, on the drawing thread %d, width %d of %d\n", left && !pending && width == want ? "ok" : "WRONG", changes, left != NULL, width, want);
      fflush(stdout);
    }
  }];
  [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
#endif

+ (void)start
{
  [self stop];
  sScreenLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(screenRefreshed:)];
  [sScreenLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
#if TARGET_OS_SIMULATOR
  sGameStart = CACurrentMediaTime();
#endif
#if TARGET_OS_SIMULATOR
  if (getenv("RETRODEX_TEST_TYPING"))
    [self logTyping];
  [self testResize];
#endif
  [self keepSizeWithKeyboard];
  sTimer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) { [RetrodexGamepad tick]; }];
  [NSRunLoop.mainRunLoop addTimer:sTimer forMode:NSRunLoopCommonModes];
}

+ (void)stop
{
  [sTimer invalidate];
  sTimer = nil;
  [sScreenLink invalidate];
  sScreenLink = nil;
  sRefreshPeriod = 0;
  [sView removeFromSuperview];
  sView = nil;
  sAppWindow.hidden = NO;
  sAppWindow = nil;
}

@end
