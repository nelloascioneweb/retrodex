// The look of the Android on-screen buttons (android/src/main/res/drawable/
// gamepad_*.xml and com.mkxpz.gamepad.GamepadButton), for the iPhone pads:
// GBA and DS (RetrodexEmulator.mm) and RPG Maker games (RetrodexGamepad.mm).
// Each drawing is in its 128 x 128 box (170 x 128 for the quick state icons)
// stretched to the button, as Android stretches its vectors.
#pragma once
#import <UIKit/UIKit.h>

static inline UIColor *RdxHex(uint32_t rgb)
{
  return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

/// gamepad_button_square, gamepad_button_circle, and gamepad_button_lit for the speed when faster.
static inline void RdxDrawButtonBack(CGRect b, BOOL round, BOOL lit)
{
  CGContextRef c = UIGraphicsGetCurrentContext();
  CGContextSaveGState(c);
  CGContextTranslateCTM(c, b.origin.x, b.origin.y);
  CGContextScaleCTM(c, b.size.width / 128, b.size.height / 128);
  UIBezierPath *outer = round ? [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 128, 128)]
                              : [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 128, 128) cornerRadius:16];
  UIBezierPath *inner = round ? [UIBezierPath bezierPathWithOvalInRect:CGRectMake(6, 6, 116, 116)]
                              : [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6, 6, 116, 116) cornerRadius:13.53];
  [RdxHex(lit ? 0x7CFFC4 : 0x606060) setFill];
  [outer fill];
  [RdxHex(lit ? 0x5B3FD9 : 0x404040) setFill];
  [inner fill];
  CGContextRestoreGState(c);
}

/// gamepad_quick_save ("save"), gamepad_quick_load ("load") and gamepad_menu ("menu"),
/// in the middle 90% of the button, where GamepadButton puts its foreground.
static inline void RdxDrawIcon(NSString *icon, CGRect b)
{
  BOOL menu = [icon isEqualToString:@"menu"];
  CGFloat vw = menu ? 128 : 170, vh = 128;
  CGRect f = CGRectInset(b, b.size.width * 0.05, b.size.height * 0.05);
  CGContextRef c = UIGraphicsGetCurrentContext();
  CGContextSaveGState(c);
  CGContextTranslateCTM(c, f.origin.x, f.origin.y);
  CGContextScaleCTM(c, f.size.width / vw, f.size.height / vh);
  UIBezierPath *p = [UIBezierPath bezierPath];
  if (menu) {
    const CGFloat lines[] = {45, 64, 83};
    for (CGFloat y : lines) { [p moveToPoint:CGPointMake(42, y)]; [p addLineToPoint:CGPointMake(86, y)]; }
  } else if ([icon isEqualToString:@"save"]) {
    [p moveToPoint:CGPointMake(85, 30)]; [p addLineToPoint:CGPointMake(85, 82)];
    [p moveToPoint:CGPointMake(63, 62)]; [p addLineToPoint:CGPointMake(85, 84)]; [p addLineToPoint:CGPointMake(107, 62)];
    [p moveToPoint:CGPointMake(57, 102)]; [p addLineToPoint:CGPointMake(113, 102)];
  } else {
    // A32,32 from (53,64) to (64,40), the long way round.
    [p moveToPoint:CGPointMake(53, 64)];
    [p addArcWithCenter:CGPointMake(85, 64.146) radius:32 startAngle:-179.739 * M_PI / 180 endAngle:-131.014 * M_PI / 180 clockwise:NO];
    [p moveToPoint:CGPointMake(52, 26)]; [p addLineToPoint:CGPointMake(52, 46)]; [p addLineToPoint:CGPointMake(72, 46)];
  }
  p.lineWidth = 9;
  p.lineCapStyle = kCGLineCapRound;
  p.lineJoinStyle = kCGLineJoinRound;
  [UIColor.whiteColor setStroke];
  [p stroke];
  CGContextRestoreGState(c);
}

/// White bold text of 36 px, smaller until it fits in 85% of the button (GamepadButton.getTextSize).
static inline void RdxDrawLabel(NSString *label, CGRect r)
{
  if (!label.length) return;
  CGFloat px = UIScreen.mainScreen.scale, size = 36 / px;
  NSDictionary *attrs;
  CGSize text;
  for (;;) {
    attrs = @{ NSFontAttributeName: [UIFont boldSystemFontOfSize:size], NSForegroundColorAttributeName: UIColor.whiteColor };
    text = [label sizeWithAttributes:attrs];
    if ((text.height <= r.size.height * 0.85 && text.width <= r.size.width * 0.85) || size <= 2 / px) break;
    size -= 2 / px;
  }
  [label drawAtPoint:CGPointMake(CGRectGetMidX(r) - text.width / 2, CGRectGetMidY(r) - text.height / 2) withAttributes:attrs];
}

/// gamepad_dpad_back and gamepad_dpad_front. Android shows no pressed arm, and neither does this.
static inline void RdxDrawDPad(CGRect b)
{
  CGContextRef c = UIGraphicsGetCurrentContext();
  CGContextSaveGState(c);
  CGContextTranslateCTM(c, b.origin.x, b.origin.y);
  CGContextScaleCTM(c, b.size.width / 128, b.size.height / 128);
  UIBezierPath *outer = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(40, 0, 48, 128) cornerRadius:4];
  [outer appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 40, 128, 48) cornerRadius:4]];
  UIBezierPath *inner = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(42, 2, 44, 124) cornerRadius:2];
  [inner appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, 42, 124, 44) cornerRadius:2]];
  outer.usesEvenOddFillRule = NO;
  inner.usesEvenOddFillRule = NO;
  [RdxHex(0x606060) setFill];
  [outer fill];
  [RdxHex(0x404040) setFill];
  [inner fill];
  [RdxHex(0x808080) setFill];
  [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(60, 60, 8, 8)] fill];
  // The four small arrows at the ends of the arms.
  UIBezierPath *arrows = [UIBezierPath bezierPath];
  for (int k = 0; k < 4; k++) {
    CGAffineTransform t = CGAffineTransformMakeTranslation(64, 64);
    t = CGAffineTransformRotate(t, k * M_PI_2);
    t = CGAffineTransformTranslate(t, -64, -64);
    UIBezierPath *a = [UIBezierPath bezierPath];
    [a moveToPoint:CGPointMake(64, 10)];
    [a addLineToPoint:CGPointMake(68.6, 15.7)];
    [a addLineToPoint:CGPointMake(59.4, 15.7)];
    [a closePath];
    [a applyTransform:t];
    [arrows appendPath:a];
  }
  arrows.lineJoinStyle = kCGLineJoinRound;
  arrows.lineWidth = 1;
  [UIColor.whiteColor set];
  [arrows fill];
  [arrows stroke];
  CGContextRestoreGState(c);
}

/// The menu button: a round button with the three lines of gamepad_menu.
static inline UIImage *RdxMenuImage(void)
{
  UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(128, 128)];
  return [[r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
    RdxDrawButtonBack(CGRectMake(0, 0, 128, 128), YES, NO);
    RdxDrawIcon(@"menu", CGRectMake(0, 0, 128, 128));
  }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
