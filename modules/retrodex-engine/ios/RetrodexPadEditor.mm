#import "RetrodexPadEditor.h"

NSString *const RetrodexPadRPG = @"rpg";
NSString *const RetrodexPadGBA = @"gba";
NSString *const RetrodexPadDSPortrait = @"ds-portrait";
NSString *const RetrodexPadDSLandscape = @"ds-landscape";
static NSString *const kOptions = @"options";

#pragma mark - Texts and storage

// The same words as the Android strings (values-*/strings.xml, pad_*).
NSString *RetrodexPadText(NSString *key)
{
  static NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *table;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    table = @{
      @"it": @{
        @"title": @"Posizione dei tasti", @"restore_menu": @"Ripristina i tasti originali",
        @"restore_ask": @"Rimettere i tasti come in origine?", @"restore": @"Ripristina", @"restore_all": @"Ripristina tutto",
        @"restored": @"Tutti i tasti sono tornati come in origine", @"hint": @"Trascina i tasti. Tocca per scegliere.",
        @"all": @"Tutti i tasti", @"cross": @"Croce", @"menu_button": @"il tasto del menu", @"smaller": @"Più piccolo",
        @"bigger": @"Più grande", @"guides": @"Linee guida", @"snap": @"Aggancio", @"mirror": @"Specchio",
        @"group": @"%@ uniti", @"on": @"acceso", @"off": @"spento", @"undo": @"Annulla", @"quit": @"Esci", @"save": @"Salva",
        @"less": @"Riduci", @"more": @"Opzioni", @"save_ask": @"Salvare le modifiche?", @"discard": @"Non salvare",
        @"go_on": @"Continua", @"covered": @"Copriva %@: rimesso nell'ultimo punto libero.",
        @"over_touch": @"Questo tasto copre lo schermo da toccare.",
        @"no_room": @"Non c'è spazio tra %@ e %@: prima allontanali.",
        @"taken": @"Lì ora c'è un altro tasto: spostalo o usa «Ripristina tutto».",
        @"cancel": @"Annulla",
      },
      @"en": @{
        @"title": @"Button layout", @"restore_menu": @"Restore original buttons",
        @"restore_ask": @"Put the buttons back as they were?", @"restore": @"Restore", @"restore_all": @"Restore all",
        @"restored": @"All buttons are back in their original places", @"hint": @"Drag the buttons. Tap to select.",
        @"all": @"All buttons", @"cross": @"D-pad", @"menu_button": @"the menu button", @"smaller": @"Smaller",
        @"bigger": @"Bigger", @"guides": @"Guide lines", @"snap": @"Snapping", @"mirror": @"Mirror", @"group": @"%@ together",
        @"on": @"on", @"off": @"off", @"undo": @"Undo", @"quit": @"Exit", @"save": @"Save", @"less": @"Minimize",
        @"more": @"Options", @"save_ask": @"Save your changes?", @"discard": @"Don't save", @"go_on": @"Keep editing",
        @"covered": @"It covered %@: moved back to the last free spot.",
        @"over_touch": @"This button covers the touch screen.",
        @"no_room": @"No room between %@ and %@: move them apart first.",
        @"taken": @"Another button is there now: move it, or use “Restore all”.",
        @"cancel": @"Cancel",
      },
      @"es": @{
        @"title": @"Posición de los botones", @"restore_menu": @"Restaurar los botones originales",
        @"restore_ask": @"¿Volver a dejar los botones como al principio?", @"restore": @"Restaurar",
        @"restore_all": @"Restaurar todo", @"restored": @"Todos los botones han vuelto a su sitio original",
        @"hint": @"Arrastra los botones. Toca para elegir.", @"all": @"Todos", @"cross": @"Cruceta",
        @"menu_button": @"el botón del menú", @"smaller": @"Más pequeño", @"bigger": @"Más grande", @"guides": @"Guías",
        @"snap": @"Imán", @"mirror": @"Espejo", @"group": @"%@ juntos", @"on": @"activado", @"off": @"desactivado",
        @"undo": @"Deshacer", @"quit": @"Salir", @"save": @"Guardar", @"less": @"Reducir", @"more": @"Opciones",
        @"save_ask": @"¿Guardar los cambios?", @"discard": @"No guardar", @"go_on": @"Seguir",
        @"covered": @"Tapaba %@: ha vuelto al último sitio libre.", @"over_touch": @"Este botón tapa la pantalla táctil.",
        @"no_room": @"No hay espacio entre %@ y %@: sepáralos primero.",
        @"taken": @"Ahora hay otro botón ahí: muévelo o usa «Restaurar todo».",
        @"cancel": @"Cancelar",
      },
      @"fr": @{
        @"title": @"Position des boutons", @"restore_menu": @"Rétablir les boutons d'origine",
        @"restore_ask": @"Remettre les boutons comme à l'origine ?", @"restore": @"Rétablir",
        @"restore_all": @"Tout rétablir", @"restored": @"Tous les boutons ont repris leur place d'origine",
        @"hint": @"Fais glisser les boutons. Touche pour choisir.", @"all": @"Tous", @"cross": @"Croix",
        @"menu_button": @"le bouton du menu", @"smaller": @"Plus petit", @"bigger": @"Plus grand", @"guides": @"Repères",
        @"snap": @"Aimant", @"mirror": @"Miroir", @"group": @"%@ ensemble", @"on": @"activé", @"off": @"désactivé",
        @"undo": @"Annuler", @"quit": @"Quitter", @"save": @"Enregistrer", @"less": @"Réduire", @"more": @"Options",
        @"save_ask": @"Enregistrer les changements ?", @"discard": @"Ne pas enregistrer", @"go_on": @"Continuer",
        @"covered": @"Il couvrait %@ : remis au dernier endroit libre.", @"over_touch": @"Ce bouton couvre l'écran tactile.",
        @"no_room": @"Pas de place entre %@ et %@ : éloigne-les d'abord.",
        @"taken": @"Un autre bouton est là maintenant : déplace-le ou utilise « Tout rétablir ».",
        @"cancel": @"Annuler",
      },
    };
  });
  const char *env = getenv("RETRODEX_LANG");
  NSDictionary *t = table[env ? @(env) : @"en"] ?: table[@"en"];
  return t[key] ?: key;
}

static NSString *StoreKey(NSString *kind) { return [@"retrodex.pad." stringByAppendingString:kind]; }

std::string RetrodexPadSaved(NSString *kind)
{
  return ([NSUserDefaults.standardUserDefaults stringForKey:StoreKey(kind)] ?: @"").UTF8String;
}

void RetrodexPadSave(NSString *kind, const std::string &text)
{
  if (text.empty()) [NSUserDefaults.standardUserDefaults removeObjectForKey:StoreKey(kind)];
  else [NSUserDefaults.standardUserDefaults setObject:@(text.c_str()) forKey:StoreKey(kind)];
}

UIAlertController *RetrodexPadRestoreAlert(NSString *kind, void (^done)(void), void (^cancelled)(void))
{
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:RetrodexPadText(@"restore_ask") message:nil
                                                        preferredStyle:UIAlertControllerStyleAlert];
  [ask addAction:[UIAlertAction actionWithTitle:RetrodexPadText(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    if (cancelled) cancelled();
  }]];
  [ask addAction:[UIAlertAction actionWithTitle:RetrodexPadText(@"restore") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    RetrodexPadSave(kind, "");
    done();
  }]];
  return ask;
}

static UIColor *Color(uint32_t argb)
{
  return [UIColor colorWithRed:((argb >> 16) & 255) / 255.0 green:((argb >> 8) & 255) / 255.0 blue:(argb & 255) / 255.0
                         alpha:(argb >> 24) / 255.0];
}
static const uint32_t kBack = 0xFF1B1340, kRaised = 0xFF261B57, kBorder = 0xFF33266E, kPrimary = 0xFF7A62F0,
                      kAccent = 0xFF7CFFC4, kDark = 0xFF160B3A, kSoft = 0xFFB9B0E0, kBad = 0xFFFF7A8A, kBadFill = 0xFF7D2036,
                      kKeyFill = 0xEB2B2060, kDistance = 0xFFFFD166, kWhite = 0xFFFFFFFF;

#pragma mark - The page

@implementation RetrodexPadEditor {
  void (^_onClose)(void);
  NSString *_kind;
  retrodex::PadLayout _pad;
  BOOL _open;
  CGRect _area, _touch;
  std::map<std::string, std::string> _drafts; // not saved yet, by kind
  retrodex::Ids _selected;                    // empty = every button

  UITouch *_finger;
  BOOL _dragging, _moved;
  CGPoint _down;
  double _offX, _offY;

  UIScrollView *_panel;
  UIStackView *_content;
  UILabel *_note;
  NSUInteger _noteCount;
  BOOL _small;
}

- (instancetype)initWithFrame:(CGRect)frame onClose:(void (^)(void))onClose
{
  if ((self = [super initWithFrame:frame])) {
    _onClose = [onClose copy];
    _touch = CGRectNull;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.accessibilityViewIsModal = YES;

    _panel = [UIScrollView new];
    _panel.backgroundColor = Color(kBack);
    _panel.layer.cornerRadius = 14;
    _panel.layer.borderWidth = 1.5;
    _panel.layer.borderColor = Color(kPrimary).CGColor;
    [self addSubview:_panel];
    _content = [UIStackView new];
    _content.axis = UILayoutConstraintAxisVertical;
    _content.spacing = 6;
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    [_panel addSubview:_content];
    UILayoutGuide *in = _panel.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
      [_content.leadingAnchor constraintEqualToAnchor:in.leadingAnchor constant:10],
      [_content.trailingAnchor constraintEqualToAnchor:in.trailingAnchor constant:-10],
      [_content.topAnchor constraintEqualToAnchor:in.topAnchor constant:8],
      [_content.bottomAnchor constraintEqualToAnchor:in.bottomAnchor constant:-10],
      [_content.widthAnchor constraintEqualToAnchor:_panel.frameLayoutGuide.widthAnchor constant:-20],
    ]];

    _note = [UILabel new];
    _note.textColor = UIColor.whiteColor;
    _note.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    _note.textAlignment = NSTextAlignmentCenter;
    _note.numberOfLines = 0;
    _note.backgroundColor = Color(kDark);
    _note.layer.cornerRadius = 12;
    _note.layer.borderWidth = 1.5;
    _note.layer.borderColor = Color(kAccent).CGColor;
    _note.clipsToBounds = YES;
    _note.hidden = YES;
    [self addSubview:_note];
  }
  return self;
}

- (void)showKind:(NSString *)kind layout:(const retrodex::PadLayout &)layout area:(CGRect)area touch:(CGRect)touch
{
  _touch = touch;
  // The owner lays itself out more often than the screen changes.
  if (_open && [kind isEqualToString:_kind] && CGRectEqualToRect(area, _area))
    return;
  [self keepDraft];
  _open = YES;
  _kind = [kind copy];
  _area = area;
  _pad = layout;
  std::string o = RetrodexPadSaved(kOptions);
  if (o.size() == 4) {
    _pad.guides = o[0] == '1';
    _pad.snap = o[1] == '1';
    _pad.mirror = o[2] == '1';
    _pad.group = o[3] == '1';
  }
  auto draft = _drafts.find(kind.UTF8String);
  _pad.load(draft != _drafts.end() ? draft->second : RetrodexPadSaved(kind));
  _selected.clear();
  _panel.hidden = NO;
  [self changed];
}

- (void)keepDraft
{
  if (!_open)
    return;
  if (_dragging) {
    _dragging = NO;
    _finger = nil;
    _pad.end();
  }
  std::string now = _pad.save();
  if (now == RetrodexPadSaved(_kind)) _drafts.erase(_kind.UTF8String);
  else _drafts[_kind.UTF8String] = now;
}

#pragma mark Panel

- (UIButton *)button:(NSString *)title fill:(uint32_t)fill ink:(uint32_t)ink stroke:(uint32_t)stroke action:(void (^)(void))action
{
  UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
  [b setTitle:title forState:UIControlStateNormal];
  [b setTitleColor:Color(ink) forState:UIControlStateNormal];
  b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
  b.titleLabel.adjustsFontSizeToFitWidth = YES;
  b.titleLabel.minimumScaleFactor = 0.7;
  b.backgroundColor = Color(fill);
  b.layer.cornerRadius = 10;
  b.layer.borderWidth = 1.5;
  b.layer.borderColor = Color(stroke).CGColor;
  [b addAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }] forControlEvents:UIControlEventTouchUpInside];
  [b.heightAnchor constraintEqualToConstant:38].active = YES;
  return b;
}

- (UIButton *)plain:(NSString *)key enabled:(BOOL)enabled action:(void (^)(void))action
{
  UIButton *b = [self button:RetrodexPadText(key) fill:kRaised ink:kWhite stroke:kBorder action:action];
  b.enabled = enabled;
  b.alpha = enabled ? 1 : 0.4;
  return b;
}

- (UIButton *)option:(NSString *)title on:(BOOL)on flip:(void (^)(RetrodexPadEditor *me))flip
{
  __weak RetrodexPadEditor *weak = self;
  UIButton *b = [self button:[(on ? @"● " : @"○ ") stringByAppendingString:title] fill:kRaised ink:on ? kAccent : kWhite
                      stroke:on ? kAccent : kBorder action:^{
    RetrodexPadEditor *me = weak;
    if (!me) return;
    flip(me);
    retrodex::PadLayout &p = me->_pad;
    RetrodexPadSave(kOptions, std::string{p.guides ? '1' : '0', p.snap ? '1' : '0', p.mirror ? '1' : '0', p.group ? '1' : '0'});
    me->_selected.clear();
    [me changed];
  }];
  b.accessibilityLabel = title;
  b.accessibilityValue = RetrodexPadText(on ? @"on" : @"off");
  return b;
}

- (UIStackView *)row:(NSArray<UIView *> *)views equal:(BOOL)equal
{
  UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:views];
  row.spacing = 6;
  row.alignment = UIStackViewAlignmentCenter;
  row.distribution = equal ? UIStackViewDistributionFillEqually : UIStackViewDistributionFill;
  return row;
}

- (UILabel *)label:(NSString *)text size:(CGFloat)size color:(uint32_t)color bold:(BOOL)bold
{
  UILabel *l = [UILabel new];
  l.text = text;
  l.textColor = Color(color);
  l.font = [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
  l.numberOfLines = bold ? 1 : 0;
  l.adjustsFontSizeToFitWidth = bold;
  l.minimumScaleFactor = 0.7;
  return l;
}

- (NSString *)name:(const std::string &)id
{
  if (id == "+") return RetrodexPadText(@"cross");
  if (id == "MENU") return RetrodexPadText(@"menu_button");
  if (id == "SPEED") return @"1x";
  return id == "SWAP" ? @"⇄" : @(id.c_str());
}

- (NSString *)percent
{
  int size = -1;
  for (const retrodex::PadKey &k : _pad.keys)
    if (_selected.empty() || retrodex::PadLayout::has(_selected, k.id)) {
      if (size >= 0 && size != k.size)
        return @"…"; // not all the same
      size = k.size;
    }
  return [NSString stringWithFormat:@"%d%%", size];
}

- (void)fill
{
  for (UIView *v in _content.arrangedSubviews.copy)
    [v removeFromSuperview];
  __weak RetrodexPadEditor *weak = self;

  UILabel *title = [self label:RetrodexPadText(@"title") size:16 color:kWhite bold:YES];
  [title setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
  UIButton *fold = [self plain:_small ? @"more" : @"less" enabled:YES action:^{
    RetrodexPadEditor *me = weak;
    if (!me) return;
    me->_small = !me->_small;
    [me changed];
  }];
  [fold.widthAnchor constraintEqualToConstant:84].active = YES;
  [_content addArrangedSubview:[self row:@[title, fold] equal:NO]];
  if (_small)
    return;

  [_content addArrangedSubview:[self label:RetrodexPadText(@"hint") size:12.5 color:kSoft bold:NO]];

  // Size of what is picked, or of every button.
  NSString *who = RetrodexPadText(@"all");
  if (_selected.size() == 1) {
    who = [self name:_selected[0]];
  } else if (_selected.size() > 1) {
    NSMutableArray *names = [NSMutableArray new];
    for (const std::string &id : _selected) [names addObject:@(id.c_str())];
    who = [names componentsJoinedByString:@" "];
  }
  UILabel *name = [self label:who size:14 color:kWhite bold:YES];
  [name setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
  [name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
  UIButton *less = [self button:@"−" fill:kRaised ink:kWhite stroke:kBorder action:^{ [weak resize:-10]; }];
  UIButton *more = [self button:@"+" fill:kRaised ink:kWhite stroke:kBorder action:^{ [weak resize:10]; }];
  less.accessibilityLabel = RetrodexPadText(@"smaller");
  more.accessibilityLabel = RetrodexPadText(@"bigger");
  for (UIButton *b in @[less, more]) {
    b.titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    [b.widthAnchor constraintEqualToConstant:42].active = YES;
  }
  UILabel *percent = [self label:[self percent] size:13 color:kWhite bold:YES];
  percent.textAlignment = NSTextAlignmentCenter;
  [percent.widthAnchor constraintEqualToConstant:44].active = YES;
  NSMutableArray *size = [@[name, less, percent, more] mutableCopy];
  if (!_selected.empty()) {
    UIButton *one = [self plain:@"restore" enabled:!_pad.isHome(&_selected) action:^{
      RetrodexPadEditor *me = weak;
      if (!me) return;
      if (!me->_pad.reset(&me->_selected))
        [me say:RetrodexPadText(@"taken")];
      [me changed];
    }];
    [one.widthAnchor constraintEqualToConstant:84].active = YES;
    [size addObject:one];
  }
  [_content addArrangedSubview:[self row:size equal:NO]];

  NSString *face = [NSString stringWithFormat:RetrodexPadText(@"group"), _pad.key("X") ? @"ABXY" : @"A B"];
  [_content addArrangedSubview:[self row:@[
    [self option:RetrodexPadText(@"guides") on:_pad.guides flip:^(RetrodexPadEditor *me) { me->_pad.guides = !me->_pad.guides; }],
    [self option:RetrodexPadText(@"snap") on:_pad.snap flip:^(RetrodexPadEditor *me) { me->_pad.snap = !me->_pad.snap; }],
  ] equal:YES]];
  [_content addArrangedSubview:[self row:@[
    [self option:RetrodexPadText(@"mirror") on:_pad.mirror flip:^(RetrodexPadEditor *me) { me->_pad.mirror = !me->_pad.mirror; }],
    [self option:face on:_pad.group flip:^(RetrodexPadEditor *me) { me->_pad.group = !me->_pad.group; }],
  ] equal:YES]];
  [_content addArrangedSubview:[self row:@[
    [self plain:@"undo" enabled:_pad.canUndo() action:^{
      RetrodexPadEditor *me = weak;
      if (!me) return;
      me->_pad.undo();
      [me changed];
    }],
    [self plain:@"restore_all" enabled:!_pad.isHome() action:^{ [weak restoreAll]; }],
  ] equal:YES]];
  [_content addArrangedSubview:[self row:@[
    [self plain:@"quit" enabled:YES action:^{ [weak back]; }],
    [self button:RetrodexPadText(@"save") fill:kAccent ink:kDark stroke:kAccent action:^{ [weak save]; }],
  ] equal:YES]];
}

- (void)restoreAll
{
  _pad.reset(nullptr);
  _selected.clear();
  [self changed];
  [self say:RetrodexPadText(@"restored")];
}

- (void)layoutSubviews
{
  [super layoutSubviews];
  if (!_open)
    return;
  CGRect a = _area;
  BOOL portrait = a.size.height > a.size.width;
  CGFloat width = MIN(312, a.size.width * 0.94);
  CGSize fit = [_content systemLayoutSizeFittingSize:CGSizeMake(width - 20, UILayoutFittingCompressedSize.height)
                       withHorizontalFittingPriority:UILayoutPriorityRequired
                             verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
  CGFloat height = MIN(fit.height + 18, a.size.height - 12);
  CGFloat y = portrait || _small ? a.origin.y + 6 : CGRectGetMidY(a) - height / 2;
  _panel.frame = CGRectMake(CGRectGetMidX(a) - width / 2, y, width, height);
  CGSize text = [_note sizeThatFits:CGSizeMake(a.size.width - 76, CGFLOAT_MAX)];
  CGFloat nw = MIN(text.width + 28, a.size.width - 48), nh = text.height + 16;
  _note.frame = CGRectMake(CGRectGetMidX(a) - nw / 2, CGRectGetMaxY(a) - nh - 20, nw, nh);
}

- (void)changed
{
  [self fill];
  [self setNeedsLayout];
  [self setNeedsDisplay];
}

- (void)resize:(int)percent
{
  std::string pair = _pad.resize(_selected.empty() ? nullptr : &_selected, percent);
  if (!pair.empty()) {
    size_t bar = pair.find('|');
    [self say:[NSString stringWithFormat:RetrodexPadText(@"no_room"), [self name:pair.substr(0, bar)], [self name:pair.substr(bar + 1)]]];
  }
  [self changed];
}

- (void)say:(NSString *)text
{
  _note.text = text;
  _note.hidden = NO;
  [self setNeedsLayout];
  UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
  NSUInteger mine = ++_noteCount;
  __weak RetrodexPadEditor *weak = self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    RetrodexPadEditor *me = weak;
    if (me && me->_noteCount == mine) me->_note.hidden = YES;
  });
}

#pragma mark Closing

- (void)save
{
  [self keepDraft];
  for (const auto &d : _drafts)
    RetrodexPadSave(@(d.first.c_str()), d.second);
  [self close];
}

// "Exit": asks when something is not saved.
- (void)back
{
  [self keepDraft];
  if (_drafts.empty()) {
    [self close];
    return;
  }
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:RetrodexPadText(@"save_ask") message:nil
                                                        preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexPadEditor *weak = self;
  [ask addAction:[UIAlertAction actionWithTitle:RetrodexPadText(@"save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [weak save]; }]];
  [ask addAction:[UIAlertAction actionWithTitle:RetrodexPadText(@"discard") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [weak close]; }]];
  [ask addAction:[UIAlertAction actionWithTitle:RetrodexPadText(@"go_on") style:UIAlertActionStyleCancel handler:nil]];
  UIViewController *vc = self.window.rootViewController;
  while (vc.presentedViewController)
    vc = vc.presentedViewController;
  [vc presentViewController:ask animated:YES completion:nil];
}

- (void)close
{
  if (!_open)
    return;
  _open = NO;
  [self removeFromSuperview];
  _onClose();
}

#pragma mark Dragging

- (void)fingerDown:(CGPoint)p
{
  double x = p.x - _area.origin.x, y = p.y - _area.origin.y;
  std::string id = _pad.pick(x, y);
  if (id.empty()) {
    _selected.clear();
    [self changed];
    return;
  }
  _dragging = YES;
  _moved = NO;
  _selected = _pad.begin(id);
  _down = p;
  _offX = _pad.startBox().x() - x;
  _offY = _pad.startBox().y() - y;
  [self setNeedsDisplay];
}

- (void)fingerMoved:(CGPoint)p
{
  if (!_dragging || (!_moved && hypot(p.x - _down.x, p.y - _down.y) < 5))
    return;
  if (!_moved) {
    _moved = YES;
    _panel.hidden = YES;
    _note.hidden = YES;
  }
  _pad.move(p.x - _area.origin.x + _offX, p.y - _area.origin.y + _offY);
  [self setNeedsDisplay];
}

- (void)fingerUp
{
  _finger = nil;
  if (!_dragging)
    return;
  _dragging = NO;
  std::string pair = _pad.end();
  _panel.hidden = NO;
  if (!pair.empty()) {
    size_t bar = pair.find('|');
    std::string a = pair.substr(0, bar), b = pair.substr(bar + 1);
    [self say:[NSString stringWithFormat:RetrodexPadText(@"covered"), [self name:retrodex::PadLayout::has(_selected, a) ? b : a]]];
  } else if (_moved && [self overTouch]) {
    [self say:RetrodexPadText(@"over_touch")];
  }
  [self changed];
}

- (BOOL)overTouch
{
  if (CGRectIsNull(_touch) || CGRectIsEmpty(_touch))
    return NO;
  for (const retrodex::PadKey &k : _pad.keys)
    if (retrodex::PadLayout::has(_selected, k.id) && CGRectIntersectsRect(_touch, CGRectInset([self rectOf:k], 4, 4)))
      return YES;
  return NO;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  // Touches on the panel arrive here too when nothing there wants them.
  UITouch *t = touches.anyObject;
  if (_finger || t.view != self)
    return;
  _finger = t;
  [self fingerDown:[t locationInView:self]];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  if (_finger && [touches containsObject:_finger])
    [self fingerMoved:[_finger locationInView:self]];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  if (_finger && [touches containsObject:_finger])
    [self fingerUp];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }

#pragma mark Drawing

- (CGRect)rectOf:(const retrodex::PadKey &)k
{
  return CGRectMake(_area.origin.x + k.x - k.w / 2, _area.origin.y + k.y - k.h / 2, k.w, k.h);
}

static void Line(CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat width, BOOL dashed)
{
  UIBezierPath *p = [UIBezierPath bezierPath];
  [p moveToPoint:CGPointMake(x1, y1)];
  [p addLineToPoint:CGPointMake(x2, y2)];
  p.lineWidth = width;
  if (dashed) {
    CGFloat dash[] = { 6, 5 };
    [p setLineDash:dash count:2 phase:0];
  }
  [p stroke];
}

- (void)drawRect:(CGRect)rect
{
  [Color(0x9E0F0A24) setFill];
  UIRectFillUsingBlendMode(self.bounds, kCGBlendModeCopy);
  if (!_open)
    return;
  CGFloat l = _area.origin.x, t = _area.origin.y, w = _area.size.width, h = _area.size.height, step = 20 * _pad.unit;
  if (_pad.guides) {
    [Color(0x297A62F0) setStroke];
    for (CGFloat x = fmod(w / 2, step); x < w; x += step) Line(l + x, t, l + x, t + h, 0.5, NO);
    for (CGFloat y = fmod(h / 2, step); y < h; y += step) Line(l, t + y, l + w, t + y, 0.5, NO);
  }
  for (const retrodex::PadKey &k : _pad.keys)
    [self drawKey:k];
  for (const retrodex::PadLine &i : _pad.lines) {
    [Color(i.type == 'd' ? kDistance : kAccent) setStroke];
    if (i.type == 'v') {
      Line(l + i.a, t, l + i.a, t + h, 1.5, i.dashed);
    } else if (i.type == 'h') {
      Line(l, t + i.a, l + w, t + i.a, 1.5, i.dashed);
    } else {
      Line(l + i.a, t + i.c, l + i.b, t + i.c, 3, i.dashed);
      Line(l + i.b, t + i.c - 6, l + i.b, t + i.c + 6, 3, NO);
    }
  }
}

- (void)drawKey:(const retrodex::PadKey &)k
{
  BOOL bad = _pad.isBad(k.id), picked = retrodex::PadLayout::has(_selected, k.id);
  CGRect r = CGRectInset([self rectOf:k], 1, 1);
  UIBezierPath *shape;
  if (k.id == "+") {
    CGFloat x0 = r.origin.x, y0 = r.origin.y, x = r.size.width / 3, y = r.size.height / 3;
    const CGFloat p[12][2] = { { 1, 0 }, { 2, 0 }, { 2, 1 }, { 3, 1 }, { 3, 2 }, { 2, 2 }, { 2, 3 }, { 1, 3 }, { 1, 2 }, { 0, 2 }, { 0, 1 }, { 1, 1 } };
    shape = [UIBezierPath bezierPath];
    for (int i = 0; i < 12; i++) {
      CGPoint at = CGPointMake(x0 + p[i][0] * x, y0 + p[i][1] * y);
      if (i) [shape addLineToPoint:at];
      else [shape moveToPoint:at];
    }
    [shape closePath];
    shape.lineJoinStyle = kCGLineJoinRound;
  } else {
    shape = k.round ? [UIBezierPath bezierPathWithOvalInRect:r]
                    : [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:r.size.height / 2];
  }
  [Color(bad ? kBadFill : kKeyFill) setFill];
  [shape fill];
  [Color(bad ? kBad : picked ? kAccent : kPrimary) setStroke];
  shape.lineWidth = 2;
  [shape stroke];
  if (k.id == "+")
    return;
  NSString *label = [self name:k.id];
  CGFloat size = MIN(r.size.height * (k.round ? 0.42 : 0.5), r.size.width / MAX(3.0, label.length * 0.8));
  NSDictionary *attrs = @{ NSFontAttributeName: [UIFont systemFontOfSize:size weight:UIFontWeightBold], NSForegroundColorAttributeName: UIColor.whiteColor };
  CGSize text = [label sizeWithAttributes:attrs];
  [label drawAtPoint:CGPointMake(CGRectGetMidX(r) - text.width / 2, CGRectGetMidY(r) - text.height / 2) withAttributes:attrs];
}

#if TARGET_OS_SIMULATOR
#pragma mark Test

// One step every 3 seconds, slow enough for the pictures.
- (void)runTest
{
  __block int step = 0;
  __weak RetrodexPadEditor *weak = self;
  [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *timer) {
    RetrodexPadEditor *me = weak;
    if (!me || !me->_open) { [timer invalidate]; return; }
    retrodex::PadLayout &p = me->_pad;
    auto at = [&](const char *id) { CGRect r = [me rectOf:*p.key(id)]; return CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); };
    CGFloat unit = MIN(me->_area.size.width, me->_area.size.height) / 10;
    switch (step++) {
      case 0: { // A (and its group) up and towards the middle
        CGPoint a = at("A");
        [me fingerDown:a];
        [me fingerMoved:CGPointMake(a.x - 0.6 * unit, a.y - 1.1 * unit)];
        break;
      }
      case 1:
        [me fingerUp];
        [me resize:10];
        [me resize:10];
        break;
      case 2: { // START over SELECT: it must go back
        CGPoint from = at("START"), to = at("SELECT");
        [me fingerDown:from];
        [me fingerMoved:to];
        [me fingerUp];
        CGPoint now = at("START");
        printf("pad test: %s START back %s\n", me->_kind.UTF8String, hypot(now.x - from.x, now.y - from.y) < 1 ? "ok" : "WRONG");
        break;
      }
      case 3:
        printf("pad test: %s clashes %d\n", me->_kind.UTF8String, (int)p.clashes().size());
        [me save];
        printf("pad test: %s saved %s\n", me->_kind.UTF8String, RetrodexPadSaved(me->_kind).c_str());
        fflush(stdout);
        [timer invalidate];
        break;
    }
  }];
}
#endif

@end
