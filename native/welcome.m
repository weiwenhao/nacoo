// welcome.m: what the guide of the first launch shows that is not on its pages: nacoo's mark in its colors, what lies behind them, and
// the opening that leads to the window. The times and measures are the model's (OnboardingIntro, BrandArtwork), the colors are the mark's.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import "mac.h"
#import "mac_in.h"

#define SCALE 2.0

static const uint32_t BRAND = 0xFF4A24; // the rocket's nose
static const uint32_t PARTS[] = {BRAND, 0xFF7A2E, 0xFFA63D, 0xFFCB57, 0xFFE59A};
enum { COUNT = sizeof PARTS / sizeof *PARTS };

static CGColorRef color(uint32_t c, CGFloat alpha) CF_RETURNS_RETAINED;
static CGColorRef color(uint32_t c, CGFloat alpha) { return CGColorCreateSRGB((c >> 16 & 255) / 255.0, (c >> 8 & 255) / 255.0, (c & 255) / 255.0, alpha); }

// --- the mark ---------------------------------------------------------------------------------------------------------------

// The i-th part of the rocket in data/pictures/nacoo.svg, before it is turned.
static void add_part(CGMutablePathRef to, int i, const CGAffineTransform *m) {
    static const struct { CGFloat x, y, w, h, r; } BARS[] = {{410, 502, 204, 74, 22}, {424, 604, 176, 54, 20}, {444, 686, 136, 38, 17}, {468, 752, 88, 24, 12}};
    if (i > 0) {
        CGPathAddRoundedRect(to, m, CGRectMake(BARS[i - 1].x, BARS[i - 1].y, BARS[i - 1].w, BARS[i - 1].h), BARS[i - 1].r, BARS[i - 1].r);
        return;
    }
    CGPathMoveToPoint(to, m, 404, 430);
    CGPathAddCurveToPoint(to, m, 404, 335.4, 493, 258, 512, 258);
    CGPathAddCurveToPoint(to, m, 531, 258, 620, 335.4, 620, 430);
    CGPathAddLineToPoint(to, m, 620, 452);
    CGPathAddArcToPoint(to, m, 620, 474, 598, 474, 22);
    CGPathAddLineToPoint(to, m, 426, 474);
    CGPathAddArcToPoint(to, m, 404, 474, 404, 452, 22);
    CGPathCloseSubpath(to);
}

// From the svg to a square of `side`, y down, which the rocket fills.
static CGAffineTransform into(CGFloat side) {
    static CGRect r;
    CGAffineTransform turn = CGAffineTransformMakeRotation(M_PI_4);
    if (!r.size.width) {
        CGMutablePathRef all = CGPathCreateMutable();
        for (int i = 0; i < COUNT; i++) add_part(all, i, &turn);
        r = CGPathGetPathBoundingBox(all);
        CGPathRelease(all);
    }
    CGFloat k = side / MAX(r.size.width, r.size.height);
    return CGAffineTransformConcat(turn, CGAffineTransformMake(k, 0, 0, k, side / 2 - CGRectGetMidX(r) * k, side / 2 - CGRectGetMidY(r) * k));
}

static CGContextRef canvas(CGFloat w, CGFloat h) CF_RETURNS_RETAINED;
static CGContextRef canvas(CGFloat w, CGFloat h) {
    CGColorSpaceRef s = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(0, w * SCALE, h * SCALE, 8, 0, s, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(s);
    CGContextScaleCTM(c, SCALE, -SCALE);
    CGContextTranslateCTM(c, 0, -h);
    return c;
}

static void fill(CGContextRef c, CGPathRef p, CGColorRef with) {
    CGContextSetFillColorWithColor(c, with);
    CGContextAddPath(c, p);
    CGContextFillPath(c);
}

// The parts of the mark with their light, in a square of `side`.
static void draw_mark(CGContextRef c, CGFloat side) {
    CGColorRef light = color(BRAND, 0.62);
    CGContextSetShadowWithColor(c, CGSizeZero, side * 0.22 * 2 * SCALE, light);
    CGContextBeginTransparencyLayer(c, 0);
    CGAffineTransform m = into(side);
    for (int i = 0; i < COUNT; i++) {
        CGMutablePathRef p = CGPathCreateMutable();
        add_part(p, i, &m);
        CGColorRef with = color(PARTS[i], 1);
        fill(c, p, with);
        CGColorRelease(with);
        CGPathRelease(p);
    }
    CGContextEndTransparencyLayer(c);
    CGColorRelease(light);
}

// --- keys and badges --------------------------------------------------------------------------------------------------------

// What lies between the shape and the same `by` inside it.
static void clip_rim(CGContextRef c, CGRect r, CGFloat radius, CGFloat by) {
    CGPathRef outer = mac_smooth(r, radius), inner = mac_smooth(CGRectInset(r, by, by), radius - by);
    CGContextAddPath(c, outer);
    CGContextAddPath(c, inner);
    CGContextEOClip(c);
    CGPathRelease(outer);
    CGPathRelease(inner);
}

// A gray with an alpha: 1, 0.5 is white that lets half through.
typedef struct { CGFloat gray, alpha, at; } stop_t;

static CGGradientRef gradient(const stop_t *s, int n) CF_RETURNS_RETAINED;
static CGGradientRef gradient(const stop_t *s, int n) {
    CGFloat v[32], at[8];
    for (int i = 0; i < n; i++) {
        v[i * 4] = v[i * 4 + 1] = v[i * 4 + 2] = s[i].gray;
        v[i * 4 + 3] = s[i].alpha;
        at[i] = s[i].at;
    }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef g = CGGradientCreateWithColorComponents(space, v, at, n);
    CGColorSpaceRelease(space);
    return g;
}

static void down(CGContextRef c, CGRect r, const stop_t *s, int n) {
    CGGradientRef g = gradient(s, n);
    CGContextDrawLinearGradient(c, g, CGPointMake(0, CGRectGetMinY(r)), CGPointMake(0, CGRectGetMaxY(r)), 0);
    CGGradientRelease(g);
}

static CGColorRef gray(CGFloat g, CGFloat alpha) CF_RETURNS_RETAINED;
static CGColorRef gray(CGFloat g, CGFloat alpha) { return CGColorCreateSRGB(g, g, g, alpha); }

// Theme.Onboarding.Keycap's: dark or light, resting or pressed.
static void draw_key(CGContextRef c, CGRect r, BOOL pressed) {
    BOOL dark = mac_dark();
    CGFloat radius = r.size.height * 0.14;
    CGPathRef shape = mac_smooth(r, radius), edge = mac_smooth(CGRectInset(r, -0.5, -0.5), radius + 0.5);
    // Its edge and what that throws on the ground, near and around it; the face lets some of it through.
    CGColorRef line = gray(0, dark ? 0.85 : 0.11), near = gray(0, dark ? 0.5 : 0.12), around = gray(0, dark ? 0.35 : 0.08);
    CGContextSaveGState(c);
    CGContextSetShadowWithColor(c, CGSizeMake(0, -(pressed ? 1 : 4) * SCALE), (pressed ? 2 : 7) * 2 * SCALE, around);
    CGContextBeginTransparencyLayer(c, 0);
    CGContextSetShadowWithColor(c, CGSizeMake(0, -(pressed ? 0.5 : 1) * SCALE), (pressed ? 0.5 : 1) * 2 * SCALE, near);
    fill(c, edge, line);
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
    CGColorRef face = pressed ? gray(dark ? 0.09 : 0.955, dark ? 0.78 : 1) : gray(dark ? 0.125 : 1, dark ? 0.78 : 1);
    fill(c, shape, face);
    CGContextSaveGState(c);
    CGContextAddPath(c, shape);
    CGContextClip(c);
    if (pressed) {
        CGColorRef warm = color(BRAND, dark ? 0.16 : 0.07);
        fill(c, shape, warm);
        CGColorRelease(warm);
    }
    down(c, r, dark ? (stop_t[]){{1, 0.045, 0}, {1, 0, 1}} : (stop_t[]){{0, 0, 0}, {0, 0.025, 1}}, 2);
    if (dark) {
        CGGradientRef glow = gradient((stop_t[]){{1, 0.055, 0}, {1, 0, 1}}, 2);
        CGPoint at = CGPointMake(CGRectGetMidX(r), CGRectGetMaxY(r));
        CGContextDrawRadialGradient(c, glow, at, 0, at, MAX(r.size.width, r.size.height) * 0.6, 0);
        CGGradientRelease(glow);
    }
    CGContextRestoreGState(c);
    clip_rim(c, r, radius, 1);
    CGContextSetAlpha(c, pressed ? 0.5 : 1);
    down(c, r, dark ? (stop_t[]){{1, 0.2, 0}, {1, 0.05, 0.18}, {1, 0.015, 0.6}, {1, 0.03, 1}} : (stop_t[]){{1, 1, 0}, {1, 0.6, 0.18}, {1, 0, 0.6}, {1, 0, 1}}, 4);
    CGPathRelease(shape);
    CGPathRelease(edge);
    CGColorRelease(line);
    CGColorRelease(near);
    CGColorRelease(around);
    CGColorRelease(face);
}

// A box of the mark's color with light on its upper and its lower edge.
static void draw_badge(CGContextRef c, CGRect all) {
    CGRect r = CGRectInset(all, 2, 2);
    CGPathRef shape = mac_smooth(r, 10);
    CGColorRef with = color(BRAND, 0.14);
    fill(c, shape, with);
    CGPathRelease(shape);
    CGColorRelease(with);
    clip_rim(c, r, 10, 1);
    // The color between the mark's and that of text, as SwiftUI mixes them.
    uint32_t ink = mac_dark() ? 0xFF957C : 0x8B240F;
    for (int low = 0; low < 2; low++) {
        CGColorRef from = color(ink, 0.94 * (low ? 0.20 : 0.34)), to = color(ink, 0);
        CGGradientRef g = CGGradientCreateWithColors(CGColorGetColorSpace(from), (__bridge CFArrayRef) @[ (__bridge id)from, (__bridge id)to ], 0);
        CGPoint at = CGPointMake(CGRectGetMidX(r), low ? CGRectGetMaxY(r) : CGRectGetMinY(r));
        CGContextDrawRadialGradient(c, g, at, 0, at, 14, 0);
        CGGradientRelease(g);
        CGColorRelease(from);
        CGColorRelease(to);
    }
}

BOOL mac_guide_picture(const char *name, CGFloat w, CGFloat h, mac_img *out) {
    enum { MARK_ONE, BADGE, KEY, PRESSED, NAMES };
    static const char *const NAMED[] = {"mark", "badge", "key", "pressed"};
    int what = 0;
    while (what < NAMES && strcmp(name, NAMED[what])) what++;
    if (what == NAMES) return NO;
    @autoreleasepool {
        CGFloat room = what == MARK_ONE ? ceil(h * 0.22 * 3) : what == BADGE ? 0 : 26; // for its light, or its shadow
        CGContextRef c = canvas(w + 2 * room, h + 2 * room);
        CGContextTranslateCTM(c, room, room);
        CGRect r = CGRectMake(0, 0, w, h);
        if (what == MARK_ONE) draw_mark(c, h);
        else if (what == BADGE) draw_badge(c, r);
        else draw_key(c, r, what == PRESSED);
        CGImageRef i = CGBitmapContextCreateImage(c);
        mac_pixels(i, out);
        out->x = out->y = -room;
        out->width = w;
        out->height = h;
        CGImageRelease(i);
        CGContextRelease(c);
    }
    return YES;
}

// --- behind the pages -------------------------------------------------------------------------------------------------------

static CGImageRef grain(void) {
    enum { SIDE = 128 };
    static CGImageRef made;
    if (made) return made;
    static uint8_t px[SIDE * SIDE];
    uint32_t seed = 0x71AC57;
    for (int i = 0; i < SIDE * SIDE; i++) {
        seed = seed * 1664525 + 1013904223;
        px[i] = seed >> 24;
    }
    CGDataProviderRef from = CGDataProviderCreateWithData(0, px, sizeof px, 0);
    CGColorSpaceRef s = CGColorSpaceCreateDeviceGray();
    made = CGImageCreate(SIDE, SIDE, 8, 8, SIDE, s, 0, from, 0, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(s);
    CGDataProviderRelease(from);
    return made;
}

CGImageRef mac_atmosphere(CGFloat w, CGFloat h) {
    int dark = mac_dark();
    CGContextRef c = canvas(w, h);
    __block CGColorRef under = color(0x130D0B, 1);
    if (!dark) {
        CGColorRelease(under);
        [[NSAppearance appearanceNamed:NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{ under = CGColorRetain(NSColor.windowBackgroundColor.CGColor); }];
    }
    CGContextSetFillColorWithColor(c, under);
    CGContextFillRect(c, CGRectMake(0, 0, w, h));
    CGColorRef from = color(BRAND, dark ? 0.24 : 0.10), to = color(BRAND, 0);
    CGGradientRef light = CGGradientCreateWithColors(CGColorGetColorSpace(from), (__bridge CFArrayRef) @[ (__bridge id)from, (__bridge id)to ], 0);
    CGPoint at = CGPointMake(w * 0.49, h * 0.05);
    CGContextDrawRadialGradient(c, light, at, 0, at, w * 0.63, 0);
    CGContextSetAlpha(c, dark ? 0.085 : 0.04);
    CGContextSetBlendMode(c, kCGBlendModeSoftLight);
    CGContextSetInterpolationQuality(c, kCGInterpolationNone);
    CGContextDrawTiledImage(c, CGRectMake(0, 0, CGImageGetWidth(grain()) / SCALE, CGImageGetHeight(grain()) / SCALE), grain());
    CGImageRef i = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    CGGradientRelease(light);
    CGColorRelease(from);
    CGColorRelease(to);
    CGColorRelease(under);
    return i;
}

// --- the opening ------------------------------------------------------------------------------------------------------------

enum { MARK = 96 }; // how high the mark is when it has come out of the dark
static const double LASTS = 3.16, UNVEILS = 1.2, SETTLES = 0.64;

static double part_of(double t, double from, double over) { return MIN(MAX((t - from) / over, 0), 1); }
static double eased(double p) { return p * p * p * (p * (6 * p - 15) + 10); }

static double on_curve(double t, double x1, double y1, double x2, double y2) {
    double low = 0, high = 1;
#define AT(s, a, b) ((s) * (3 * (1 - (s)) * ((1 - (s)) * (a) + (s) * (b)) + (s) * (s)))
    for (int i = 0; i < 24; i++) {
        double s = (low + high) / 2;
        if (AT(s, x1, x2) < t) low = s;
        else high = s;
    }
    return t <= 0 ? 0 : t >= 1 ? 1 : AT(low, y1, y2);
#undef AT
}

static void run(CALayer *l, NSString *path, double began, id (^at)(double)) {
    enum { STEPS = 190 };
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:STEPS + 1];
    for (int i = 0; i <= STEPS; i++) [values addObject:at(LASTS * i / STEPS)];
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:path];
    a.values = values;
    a.duration = LASTS;
    a.beginTime = began;
    a.fillMode = kCAFillModeBoth;
    a.removedOnCompletion = NO;
    [l addAnimation:a forKey:path];
}

// The rocket as layers, its parts in their colors or all in white: shapes stay sharp when they are scaled. It turns and grows around its
// nose, so the inside of that is what fills the screen when the mark is larger than it.
static CALayer *rocket(BOOL white) {
    CALayer *all = [CALayer layer];
    all.bounds = CGRectMake(0, 0, MARK, MARK);
    CGAffineTransform m = into(MARK);
    CGPoint nose = CGPointApplyAffineTransform(CGPointMake(512, 400), m);
    all.anchorPoint = CGPointMake(nose.x / MARK, nose.y / MARK);
    for (int i = 0; i < COUNT; i++) {
        CAShapeLayer *l = [CAShapeLayer layer];
        CGMutablePathRef p = CGPathCreateMutable();
        add_part(p, i, &m);
        l.path = p;
        CGPathRelease(p);
        CGColorRef fill = color(white ? 0xFFFFFF : PARTS[i], 1);
        l.fillColor = fill;
        CGColorRelease(fill);
        [all addSublayer:l];
    }
    return all;
}

@interface NacooStage : NSView
@end
@implementation NacooStage
- (BOOL)isFlipped { return YES; }
@end

static void after(double s, dispatch_block_t then) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), then); }

// Seen from the mark outward, with a soft edge.
static void unveil(NSWindow *w, CGPoint mark, void (^then)(void)) {
    enum { FEATHER = 480, STEPS = 12 };
    NSView *content = w.contentView;
    CGSize s = content.bounds.size;
    CGFloat far = hypot(MAX(mark.x, s.width - mark.x), MAX(mark.y, s.height - mark.y)), radius = far + FEATHER;
    NSMutableArray *at = [NSMutableArray arrayWithObject:@0], *none = [NSMutableArray arrayWithObject:@0];
    NSMutableArray *colors = [NSMutableArray arrayWithObject:CFBridgingRelease(CGColorCreateGenericGray(1, 1))];
    for (int i = 0; i <= STEPS; i++) {
        double p = (double)i / STEPS;
        [at addObject:@((far + FEATHER * p) / radius)];
        [none addObject:@0];
        [colors addObject:CFBridgingRelease(CGColorCreateGenericGray(1, 1 - p * p * (3 - 2 * p)))];
    }
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    for (NSView *v in content.superview.subviews)
        if (NSEqualSizes(v.frame.size, content.frame.size)) [views addObject:v]; // what lies under the engine's picture, that, and the glass over it
    for (NSInteger i = NSWindowCloseButton; i <= NSWindowZoomButton; i++)
        if ([w standardWindowButton:i]) [views addObject:[w standardWindowButton:i]];
    [CATransaction begin];
    CATransaction.disableActions = YES;
    CATransaction.completionBlock = ^{
        for (NSView *v in views) v.layer.mask = nil;
        then();
    };
    for (NSView *v in views) {
        v.wantsLayer = YES;
        CGPoint middle = [v convertPoint:[content.superview convertPoint:CGPointMake(mark.x, s.height - mark.y) toView:nil] fromView:nil];
        CAGradientLayer *m = [CAGradientLayer layer];
        m.type = kCAGradientLayerRadial;
        m.startPoint = CGPointMake(0.5, 0.5);
        m.endPoint = CGPointMake(1, 1);
        m.frame = CGRectMake(middle.x - radius, middle.y - radius, radius * 2, radius * 2);
        m.colors = colors;
        m.locations = at;
        v.layer.mask = m;
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"locations"];
        a.fromValue = none;
        a.duration = UNVEILS;
        a.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.43:0:0.27:1];
        [m addAnimation:a forKey:@"unveil"];
    }
    w.alphaValue = 1;
    [CATransaction commit];
}

double mac_opening(NSWindow *w, CGPoint mark, CGFloat side) {
    NSScreen *screen = w.screen;
    for (NSScreen *each in NSScreen.screens)
        if (NSPointInRect(NSMakePoint(NSMidX(w.frame), NSMidY(w.frame)), each.frame)) screen = each;
    NSRect all = screen.frame;
    NSPanel *p = [[NSPanel alloc] initWithContentRect:all styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    p.opaque = NO;
    p.backgroundColor = NSColor.clearColor;
    p.hasShadow = NO;
    p.ignoresMouseEvents = YES;
    p.releasedWhenClosed = NO;
    p.hidesOnDeactivate = NO;
    p.level = NSStatusWindowLevel;
    p.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorIgnoresCycle;
    NSView *stage = [[NacooStage alloc] initWithFrame:NSMakeRect(0, 0, all.size.width, all.size.height)];
    stage.wantsLayer = YES;
    p.contentView = stage;

    CGSize size = all.size;
    CGFloat diagonal = hypot(size.width, size.height);
    CGPoint middle = CGPointMake(size.width / 2, size.height / 2);
    CGPoint landing = CGPointMake(NSMinX(w.frame) + mark.x - NSMinX(all), NSMaxY(all) - NSMaxY(w.frame) + mark.y);
    double began = CACurrentMediaTime() + 0.02;
    double (^zoom)(double) = ^(double t) { return eased(part_of(t, 0.99, 1.41)); };
    double (^seen)(double) = ^(double t) { return eased(part_of(zoom(t), 0.48, 0.44)); };
    double (^lift)(double) = ^(double t) { return on_curve(part_of(t, 2.49, LASTS - 2.49), 0.72, 0, 0.28, 1); };
    id (^size_at)(double) = ^id(double t) { return @(pow(diagonal * 4.4 / MARK, 1 - zoom(t)) * (1 + (side / MARK - 1) * lift(t))); };
    [CATransaction begin];
    CATransaction.disableActions = YES;

    CALayer *night = [CALayer layer];
    night.frame = stage.bounds;
    CGColorRef dark = color(0x120806, 1);
    night.backgroundColor = dark;
    CGColorRelease(dark);
    run(night, @"opacity", began, ^id(double t) {
        double q = 1 - part_of(t, 0, 1.30);
        return @((1 - pow(q, 5) * (6 - 5 * q)) * 0.94);
    });
    CALayer *behind = [CALayer layer];
    behind.frame = stage.bounds;
    [behind addSublayer:night];
    [stage.layer addSublayer:behind];

    CALayer *glow = [CALayer layer];
    glow.frame = stage.bounds;
    CAGradientLayer *light = [CAGradientLayer layer];
    light.frame = stage.bounds;
    light.type = kCAGradientLayerRadial;
    light.startPoint = CGPointMake(0.5, 0.5);
    light.endPoint = CGPointMake(0.5 + diagonal * 0.57 / size.width, 0.5 + diagonal * 0.57 / size.height);
    light.colors = @[ CFBridgingRelease(color(BRAND, 0.40)), CFBridgingRelease(color(BRAND, 0.18)), CFBridgingRelease(color(BRAND, 0)) ];
    [glow addSublayer:light];
    CALayer *rough = [CALayer layer];
    rough.frame = stage.bounds;
    NSImage *tile = [[NSImage alloc] initWithCGImage:grain() size:NSMakeSize(CGImageGetWidth(grain()) / SCALE, CGImageGetHeight(grain()) / SCALE)];
    rough.backgroundColor = [NSColor colorWithPatternImage:tile].CGColor;
    rough.opacity = 0.055;
    [glow addSublayer:rough];
    run(glow, @"opacity", began, ^id(double t) { return @(on_curve(part_of(t, 0.14, 1.32), 0.16, 0, 0.35, 1) * (1 - seen(t))); });
    CALayer *hole = rocket(YES);
    // How far its nose is from the middle of the mark, for each point that is high.
    CGPoint off = CGPointMake(hole.anchorPoint.x - 0.5, hole.anchorPoint.y - 0.5);
    hole.position = CGPointMake(middle.x + off.x * MARK, middle.y + off.y * MARK);
    run(hole, @"transform.scale", began, size_at);
    glow.mask = hole;
    [stage.layer addSublayer:glow];

    CALayer *star = rocket(NO);
    CGColorRef shine = color(BRAND, 1);
    star.shadowColor = shine;
    CGColorRelease(shine);
    star.shadowOpacity = 0.62;
    star.shadowOffset = CGSizeZero;
    star.shadowRadius = MARK * 0.22;
    run(star, @"opacity", began, ^id(double t) { return @(seen(t)); });
    run(star, @"transform.scale", began, size_at);
    run(star, @"position", began, ^id(double t) {
        double up = lift(t), high = MARK + (side - MARK) * up;
        return [NSValue valueWithPoint:NSMakePoint(middle.x + (landing.x - middle.x) * up + off.x * high, middle.y + (landing.y - middle.y) * up + off.y * high)];
    });
    [stage.layer addSublayer:star];
    [CATransaction commit];
    [p orderFrontRegardless];

    after(LASTS, ^{
        if (![NSScreen.screens containsObject:screen]) { // it was unplugged
            [p close];
            [w center];
            w.alphaValue = 1;
            mac_panel_show();
            return;
        }
        NSInteger level = w.level;
        w.hasShadow = NO;
        w.level = p.level;
        mac_panel_show();
        [w orderFrontRegardless];
        [p orderWindow:NSWindowBelow relativeTo:w.windowNumber];
        unveil(w, mark, ^{
            [p close];
            w.level = level;
        });
        CABasicAnimation *away = [CABasicAnimation animationWithKeyPath:@"opacity"];
        away.fromValue = @1;
        away.toValue = @0;
        away.beginTime = CACurrentMediaTime() + UNVEILS / 2;
        away.duration = UNVEILS / 2;
        away.fillMode = kCAFillModeBoth;
        away.removedOnCompletion = NO;
        away.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [behind addAnimation:away forKey:@"away"];
        after(SETTLES, ^{
            [CATransaction begin];
            CATransaction.disableActions = YES;
            star.hidden = YES;
            [CATransaction commit];
            w.hasShadow = YES;
        });
    });
    return LASTS;
}
