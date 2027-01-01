// pictures.m: symbols, the icons of apps and files, and pictures in files
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#import "mac.h"
#import "mac_in.h"

#define SCALE 2.0

// The logo is nacoo's own; the others are Tinycast's.
#define DATA(name, file)                                                                                                       \
    __asm__(".section __TEXT,__const\n.globl _" #name "\n_" #name ":\n.incbin \"../data/pictures/" file "\"\n.globl _" #name  \
            "_end\n_" #name "_end:\n.byte 0\n");                                                                              \
    extern const char name[], name##_end[];
DATA(mac_logo, "logo.svg")
DATA(mac_github, "github.svg")
DATA(mac_compact_jpg, "compact.jpg")
DATA(mac_expanded_jpg, "expanded.jpg")
__asm__(".text");

static NSData *own(const char *name) {
    static const struct { const char *name, *from, *to; } all[] = {
        {"logo", mac_logo, mac_logo_end}, {"github", mac_github, mac_github_end}, {"compact", mac_compact_jpg, mac_compact_jpg_end}, {"expanded", mac_expanded_jpg, mac_expanded_jpg_end}};
    for (size_t n = 0; n < sizeof all / sizeof *all; n++)
        if (!strcmp(name, all[n].name)) return [NSData dataWithBytesNoCopy:(void *)all[n].from length:(NSUInteger)(all[n].to - all[n].from) freeWhenDone:NO];
    return nil;
}

NSImage *mac_mark(const char *name) {
    NSData *d = own(name);
    return d ? [[NSImage alloc] initWithData:d] : nil;
}

// Over `px`, clear memory for it that take() hands on, or with 0 over memory of its own.
static CGContextRef canvas(int32_t w, int32_t h, void *px) CF_RETURNS_RETAINED {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    return CGBitmapContextCreate(px, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
}

// Symbols and icons go by the look that is current, which on the main thread is now the system's and now the program's. The model has
// the icons of apps as its own look wants them, and its symbols always as in the light one.
static void in_look(int dark, void (^draw)(void)) {
    [[NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] performAsCurrentDrawingAppearance:draw];
}

static void *clear(int32_t w, int32_t h) { return mac_room((size_t)w * h * 4); }

static void take(CGContextRef c, mac_img *out) {
    int32_t w = (int32_t)CGBitmapContextGetWidth(c), h = (int32_t)CGBitmapContextGetHeight(c);
    uint8_t *px = CGBitmapContextGetData(c);
    for (size_t i = 0; i < (size_t)w * h; i++) {
        uint8_t *p = px + i * 4;
        uint32_t a = p[3];
        if (a == 255 || a == 0) continue;
        for (int k = 0; k < 3; k++) p[k] = MIN(255, (p[k] * 255 + a / 2) / a);
    }
    out->rgba = px;
    out->w = w;
    out->h = h;
}

void mac_pixels(CGImageRef i, mac_img *out) {
    int32_t w = (int32_t)CGImageGetWidth(i), h = (int32_t)CGImageGetHeight(i);
    CGContextRef c = canvas(w, h, clear(w, h));
    CGContextDrawImage(c, CGRectMake(0, 0, CGImageGetWidth(i), CGImageGetHeight(i)), i);
    take(c, out);
    CGContextRelease(c);
    out->width = out->w / SCALE;
    out->height = out->h / SCALE;
}

static NSFontWeight weight_of(int32_t w) {
    return w <= 300 ? NSFontWeightLight : w <= 400 ? NSFontWeightRegular : w <= 500 ? NSFontWeightMedium : w <= 600 ? NSFontWeightSemibold : w <= 700 ? NSFontWeightBold : NSFontWeightHeavy;
}

static NSImage *symbol(const char *name, float size, int32_t weight, int32_t scale) {
    NSImage *i = [NSImage imageWithSystemSymbolName:@(name) accessibilityDescription:nil];
    if (!i) return nil;
    NSImageSymbolConfiguration *c = [NSImageSymbolConfiguration configurationWithPointSize:size weight:weight_of(weight)
                                                                                     scale:scale ? (NSImageSymbolScale)scale : NSImageSymbolScaleMedium];
    return [i imageWithSymbolConfiguration:c];
}

// Draws a template picture in one color, given by its alpha.
static void draw_mask(CGContextRef c, NSImage *i, CGRect r, uint32_t color) {
    CGContextBeginTransparencyLayerWithRect(c, r, 0);
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = g;
    [i drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    CGContextSetBlendMode(c, kCGBlendModeSourceIn);
    CGColorRef ink = CGColorCreateSRGB(((color >> 16) & 255) / 255.0, ((color >> 8) & 255) / 255.0, (color & 255) / 255.0, (color >> 24) / 255.0);
    CGContextSetFillColorWithColor(c, ink);
    CGColorRelease(ink);
    CGContextFillRect(c, CGRectInset(r, -4, -4));
    CGContextEndTransparencyLayer(c);
}

// The coverage of a picture `w` × `h` put into `at` (in pixels, may lie between them) of a mask tw × th: each pixel the mean of what
// falls on it. Small, AppKit draws a symbol from a picture that it rounded to pixels.
static void shrink(const uint8_t *from, int w, int h, CGRect at, uint8_t *to, int tw, int th) {
    double kx = w / at.size.width, ky = h / at.size.height;
    float *rows = calloc((size_t)h * tw, sizeof *rows);
    for (int x = 0; x < tw; x++) {
        double a = MAX(0, (x - at.origin.x) * kx), b = MIN(w, (x + 1 - at.origin.x) * kx);
        for (int u = (int)a; u < b; u++) {
            float share = (float)((MIN(b, u + 1) - MAX(a, u)) / kx);
            for (int y = 0; y < h; y++) rows[(size_t)y * tw + x] += from[(size_t)y * w + u] * share;
        }
    }
    for (int y = 0; y < th; y++) {
        double a = MAX(0, (y - at.origin.y) * ky), b = MIN(h, (y + 1 - at.origin.y) * ky);
        for (int x = 0; x < tw; x++) {
            double sum = 0.5;
            for (int v = (int)a; v < b; v++) sum += rows[(size_t)v * tw + x] * (MIN(b, v + 1) - MAX(a, v)) / ky;
            to[y * tw + x] = (uint8_t)MIN(255, sum);
        }
    }
    free(rows);
}

// What AppKit keeps of a symbol: the box it is laid out by, to half a point and exactly.
@interface NSObject (Glyph)
- (id)vectorGlyph;
- (CGRect)alignmentRect;
- (CGRect)alignmentRectUnrounded;
@end

static id glyph(NSImage *i) {
    NSImageRep *r = i.representations.firstObject;
    id g = [r respondsToSelector:@selector(vectorGlyph)] ? [(id)r vectorGlyph] : nil;
    return [g respondsToSelector:@selector(alignmentRectUnrounded)] ? g : nil;
}

// A symbol as SwiftUI draws one that is resizable and fitted into a square: it has the size of one of 13 points, whose edges go to
// whole pixels. `square` counts in points from the top left of the mask, `side` pixels wide and high. Null when there is none of
// that name.
static uint8_t *fitted(const char *name, int32_t weight, int32_t flags, CGRect square, int side) {
    enum { BIG = 260 }; // the closest to SwiftUI of the sizes from 52 to 400; the system keeps every picture it makes
    int mark = name[0] == ':';
    NSImage *i = mark ? mac_mark(name + 1) : symbol(name, BIG, weight, 0);
    if (!i) return nil;
    if (mark) i.size = NSMakeSize(BIG * i.size.width / i.size.height, BIG);
    if (flags & MAC_LAYERS) i = [i imageWithSymbolConfiguration:[i.symbolConfiguration configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:NSColor.blackColor]]];
    int w = (int)ceil(i.size.width), h = (int)ceil(i.size.height);
    CGContextRef c = canvas(w, h, 0);
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = g;
    [i drawInRect:NSMakeRect(0, h - i.size.height, i.size.width, i.size.height)];
    [NSGraphicsContext restoreGraphicsState];
    const uint8_t *px = CGBitmapContextGetData(c);
    uint8_t *ink = malloc((size_t)w * h);
    for (size_t p = 0; p < (size_t)w * h; p++) ink[p] = px[p * 4 + 3];
    CGContextRelease(c);
    CGFloat u = mark ? 1 : 13.0 / BIG;
    CGRect box = CGRectMake(0, 0, w, h);
    CGSize laid = CGSizeMake(w * u, h * u);
    id big = glyph(i), small = glyph(symbol(name, 13, weight, 0));
    if (big && small) {
        box = CGRectOffset([big alignmentRectUnrounded], i.alignmentRect.origin.x, 0);
        laid = [small alignmentRect].size;
    }
    CGFloat k = square.size.width * SCALE / MAX(laid.width, laid.height), mx = CGRectGetMidX(square) * SCALE, my = CGRectGetMidY(square) * SCALE;
    CGFloat left = round(mx - laid.width * k / 2), right = round(mx + laid.width * k / 2), top = round(my - laid.height * k / 2), bottom = round(my + laid.height * k / 2);
    // From points of the big picture to pixels: what is drawn has its exact size, the box a rounded one.
    CGFloat kx = (right - left) / laid.width * u, ky = (bottom - top) / laid.height * u;
    uint8_t *mask = malloc((size_t)side * side);
    shrink(ink, w, h, CGRectMake(left - box.origin.x * kx, top - box.origin.y * ky, w * kx, h * ky), mask, side, side);
    free(ink);
    return mask;
}

// Fills the mask, `side` pixels wide and high, over all of the picture `points` wide and high.
static void fill_mask(CGContextRef c, uint8_t *mask, int side, CGFloat points, uint32_t color) {
    CFDataRef data = CFDataCreateWithBytesNoCopy(0, mask, (CFIndex)side * side, kCFAllocatorMalloc);
    CGDataProviderRef p = CGDataProviderCreateWithCFData(data);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGImageRef m = CGImageCreate(side, side, 8, 8, side, gray, (CGBitmapInfo)kCGImageAlphaNone, p, 0, false, kCGRenderingIntentDefault);
    CGRect all = CGRectMake(0, 0, points, points);
    CGContextSaveGState(c);
    CGContextClipToMask(c, all, m);
    CGContextSetRGBFillColor(c, ((color >> 16) & 255) / 255.0, ((color >> 8) & 255) / 255.0, (color & 255) / 255.0, (color >> 24) / 255.0);
    CGContextFillRect(c, all);
    CGContextRestoreGState(c);
    CGImageRelease(m);
    CGColorSpaceRelease(gray);
    CGDataProviderRelease(p);
    CFRelease(data);
}

static void draw_symbol(const char *name, float size, int32_t weight, int32_t flags, float fit, uint32_t color, mac_img *out) {
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        out->x = out->y = -2;
        if (fit > 0) {
            int side = (int)ceil((fit + 4) * SCALE);
            uint8_t *mask = fitted(name, weight, flags, CGRectMake(2, 2, fit, fit), side);
            if (!mask) return;
            CGContextRef c = canvas(side, side, clear(side, side));
            CGContextScaleCTM(c, SCALE, SCALE);
            fill_mask(c, mask, side, side / SCALE, color);
            out->width = out->height = fit;
            take(c, out);
            CGContextRelease(c);
            return;
        }
        NSImage *i = symbol(name, size, weight, flags & 3);
        if (!i) return;
        out->width = i.alignmentRect.size.width; // what SwiftUI lays out; the picture may be half a point wider
        out->height = i.size.height;
        int32_t w = (int32_t)ceil((i.size.width + 4) * SCALE), h = (int32_t)ceil((i.size.height + 4) * SCALE);
        CGContextRef c = canvas(w, h, clear(w, h));
        CGContextScaleCTM(c, SCALE, SCALE);
        // The top left at a whole pixel.
        CGRect r = CGRectMake(2, CGBitmapContextGetHeight(c) / SCALE - 2 - i.size.height, i.size.width, i.size.height);
        if (flags & MAC_LAYERS) {
            NSColor *ink = [NSColor colorWithSRGBRed:((color >> 16) & 255) / 255.0 green:((color >> 8) & 255) / 255.0 blue:(color & 255) / 255.0 alpha:(color >> 24) / 255.0];
            i = [i imageWithSymbolConfiguration:[i.symbolConfiguration configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:ink]]];
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
            [i drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
            [NSGraphicsContext restoreGraphicsState];
        } else draw_mask(c, i, r, color);
        take(c, out);
        CGContextRelease(c);
    }
}

void mac_symbol(const char *name, float size, int32_t weight, int32_t flags, float fit, uint32_t color, mac_img *out) {
    mac_ask a = {MAC_ASK_SYMBOL, weight, flags, size, fit, color};
    int32_t n = (int32_t)strlen(name);
    if (mac_early(&a, name, n, out) || mac_kept(&a, name, n, 0, out)) return;
    in_look(0, ^{ draw_symbol(name, size, weight, flags, fit, color, out); });
    mac_keep(&a, name, n, 0, out);
}

// The system's rounded rectangle, whose corners start to bend before the arc does.
CGPathRef mac_smooth(CGRect r, CGFloat radius) CF_RETURNS_RETAINED {
    CGFloat w = r.size.width, h = r.size.height, most = MIN(w, h) / 2;
    radius = MIN(radius, most);
    // The bend takes 1.528665 radii of each side; where there is less, it tightens toward a plain arc.
    CGFloat k = MIN(1.528665, most / MAX(radius, 0.001));
    CGFloat t = (k - 1) / 0.528665;
    CGFloat x0 = r.origin.x, y0 = r.origin.y, x1 = CGRectGetMaxX(r), y1 = CGRectGetMaxY(r);
    // Points of one corner along its first side and its second, in radii.
    CGFloat a = 1 + 0.528665 * t, b = 0.55228475 + (1.08849296 - 0.55228475) * t, c = 0.55228475 * (1 - t) + 0.86840694 * t;
    CGFloat d = 0.63149399, e = 0.07491100, f = 0.37282392, g = 0.16905899;
    CGMutablePathRef p = CGPathCreateMutable();
    if (t < 0.02) {
        CGPathAddRoundedRect(p, 0, r, radius, radius);
        return p;
    }
#define P(X, Y) (X), (Y)
    CGFloat R = radius;
    CGPathMoveToPoint(p, 0, P(x0 + a * R, y0));
    CGPathAddLineToPoint(p, 0, P(x1 - a * R, y0));
    CGPathAddCurveToPoint(p, 0, P(x1 - b * R, y0), P(x1 - c * R, y0), P(x1 - d * R, y0 + e * R));
    CGPathAddCurveToPoint(p, 0, P(x1 - f * R, y0 + g * R), P(x1 - g * R, y0 + f * R), P(x1 - e * R, y0 + d * R));
    CGPathAddCurveToPoint(p, 0, P(x1, y0 + c * R), P(x1, y0 + b * R), P(x1, y0 + a * R));
    CGPathAddLineToPoint(p, 0, P(x1, y1 - a * R));
    CGPathAddCurveToPoint(p, 0, P(x1, y1 - b * R), P(x1, y1 - c * R), P(x1 - e * R, y1 - d * R));
    CGPathAddCurveToPoint(p, 0, P(x1 - g * R, y1 - f * R), P(x1 - f * R, y1 - g * R), P(x1 - d * R, y1 - e * R));
    CGPathAddCurveToPoint(p, 0, P(x1 - c * R, y1), P(x1 - b * R, y1), P(x1 - a * R, y1));
    CGPathAddLineToPoint(p, 0, P(x0 + a * R, y1));
    CGPathAddCurveToPoint(p, 0, P(x0 + b * R, y1), P(x0 + c * R, y1), P(x0 + d * R, y1 - e * R));
    CGPathAddCurveToPoint(p, 0, P(x0 + f * R, y1 - g * R), P(x0 + g * R, y1 - f * R), P(x0 + e * R, y1 - d * R));
    CGPathAddCurveToPoint(p, 0, P(x0, y1 - c * R), P(x0, y1 - b * R), P(x0, y1 - a * R));
    CGPathAddLineToPoint(p, 0, P(x0, y0 + a * R));
    CGPathAddCurveToPoint(p, 0, P(x0, y0 + b * R), P(x0, y0 + c * R), P(x0 + e * R, y0 + d * R));
    CGPathAddCurveToPoint(p, 0, P(x0 + g * R, y0 + f * R), P(x0 + f * R, y0 + g * R), P(x0 + d * R, y0 + e * R));
    CGPathAddCurveToPoint(p, 0, P(x0 + c * R, y0), P(x0 + b * R, y0), P(x0 + a * R, y0));
    CGPathCloseSubpath(p);
#undef P
    return p;
}

static void shade(CGContextRef c, CGRect r, const CGFloat *rgba, const CGFloat *at, int n) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef g = CGGradientCreateWithColorComponents(space, rgba, at, n);
    CGContextDrawLinearGradient(c, g, CGPointMake(0, CGRectGetMaxY(r)), CGPointMake(0, r.origin.y),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
}

static void draw_tile(const char *name, uint32_t top, uint32_t bottom, float side, float extent, mac_img *out) {
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        out->width = out->height = side;
        int32_t px = (int32_t)ceil(side * SCALE);
        CGContextRef c = canvas(px, px, clear(px, px));
        CGContextScaleCTM(c, SCALE, SCALE);
        CGFloat t = side * extent, in = (side - t) / 2;
        CGRect r = CGRectMake(in, in, t, t);
        CGPathRef shape = mac_smooth(r, t * 0.26);
        CGContextSaveGState(c);
        CGContextAddPath(c, shape);
        CGContextClip(c);
#define C(v, s) ((((v) >> (s)) & 255) / 255.0)
        CGFloat fill[] = {C(top, 16), C(top, 8), C(top, 0), 1, C(bottom, 16), C(bottom, 8), C(bottom, 0), 1}, ends[] = {0, 1};
#undef C
        shade(c, r, fill, ends, 2);
        CGContextRestoreGState(c);
        CGFloat box = t * 0.6, edge = (side - box) / 2;
        uint8_t *mask = strcmp(name, "bluetooth") ? fitted(name, 600, 0, CGRectMake(edge, edge, box, box), px) : nil;
        if (mask) fill_mask(c, mask, px, px / SCALE, 0xffffffff);
        else if (!strcmp(name, "bluetooth")) {
            // Not among the system's symbols: a line of 2 in a square of 24.
            static const CGFloat line[] = {7, 7, 17, 17, 12, 22, 12, 2, 17, 7, 7, 17};
            CGFloat k = box / 24;
            CGContextSetRGBStrokeColor(c, 1, 1, 1, 1);
            CGContextSetLineWidth(c, 2 * k);
            CGContextSetLineCap(c, kCGLineCapRound);
            CGContextSetLineJoin(c, kCGLineJoinRound);
            for (int n = 0; n < 6; n++) (n ? CGContextAddLineToPoint : CGContextMoveToPoint)(c, edge + line[n * 2] * k, side - edge - line[n * 2 + 1] * k);
            CGContextStrokePath(c);
        }
        // The light on its edge, inside it.
        CGFloat line = t * 0.02;
        CGPathRef inner = mac_smooth(CGRectInset(r, line, line), t * 0.26 - line);
        CGContextAddPath(c, shape);
        CGContextAddPath(c, inner);
        CGContextEOClip(c);
        CGFloat light[] = {1, 1, 1, 0.26, 1, 1, 1, 0.03}, stops[] = {0, 0.6};
        shade(c, r, light, stops, 2);
        CGPathRelease(shape);
        CGPathRelease(inner);
        take(c, out);
        CGContextRelease(c);
    }
}

void mac_tile(const char *name, uint32_t top, uint32_t bottom, float side, float extent, mac_img *out) {
    mac_ask a = {MAC_ASK_TILE, 0, 0, side, extent, top, bottom};
    int32_t n = (int32_t)strlen(name);
    if (mac_early(&a, name, n, out) || mac_kept(&a, name, n, 0, out)) return;
    in_look(0, ^{ draw_tile(name, top, bottom, side, extent, out); });
    mac_keep(&a, name, n, 0, out);
}

static CGImageRef raster(NSImage *from, CGImageRef image, int px, CGFloat points) CF_RETURNS_RETAINED {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(0, px, px, 8, px * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextScaleCTM(c, px / points, px / points);
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = g;
    g.imageInterpolation = NSImageInterpolationHigh;
    if (from) [from drawInRect:NSMakeRect(0, 0, points, points) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    else CGContextDrawImage(c, CGRectMake(0, 0, points, points), image);
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef made = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    return made;
}

// How much of its box the painted part of an icon takes, by its longer side. Shadows fainter than 16 of 255 do not count.
static CGFloat painted(NSImage *i) {
    enum { PX = 96 };
    CGImageRef m = raster(i, 0, PX, PX);
    CFDataRef d = CGDataProviderCopyData(CGImageGetDataProvider(m));
    const uint8_t *p = CFDataGetBytePtr(d);
    size_t line = CGImageGetBytesPerRow(m);
    int l = PX, r = -1, t = PX, b = -1;
    for (int y = 0; y < PX; y++)
        for (int x = 0; x < PX; x++)
            if (p[y * line + x * 4 + 3] >= 16) {
                l = MIN(l, x);
                r = MAX(r, x);
                t = MIN(t, y);
                b = MAX(b, y);
            }
    CFRelease(d);
    CGImageRelease(m);
    return r < 0 ? 0 : MAX(r - l + 1, b - t + 1) / (CGFloat)PX;
}

static void draw_icon(const char *path, float side, BOOL fit, mac_img *out) {
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        NSImage *i = path[0] == ':' ? [NSWorkspace.sharedWorkspace iconForContentType:[UTType typeWithIdentifier:@(path + 1)] ?: UTTypeItem]
                                    : [NSWorkspace.sharedWorkspace iconForFile:@(path)];
        if (!i) return;
        out->width = out->height = side;
        // At 48 points first and from there to its size, as icons sized once for every place that shows them.
        int32_t px = (int32_t)round(side * SCALE);
        if (fit) {
            CGFloat part = painted(i), to = part > 0 ? 48 * 0.83 / part : 48;
            NSImage *whole = i;
            i = [NSImage imageWithSize:NSMakeSize(48, 48) flipped:NO drawingHandler:^BOOL(NSRect r) {
                [whole drawInRect:NSMakeRect((48 - to) / 2, (48 - to) / 2, to, to) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
                return YES;
            }];
        }
        CGImageRef big = side > 48 ? raster(i, 0, px, side) : raster(i, 0, 96, 48);
        CGContextRef c = canvas(px, px, clear(px, px));
        CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
        CGContextDrawImage(c, CGRectMake(0, 0, px, px), big);
        CGImageRelease(big);
        take(c, out);
        CGContextRelease(c);
    }
}

static void icon(const char *path, float side, BOOL fit, mac_img *out) {
    in_look(mac_dark(), ^{ draw_icon(path, side, fit, out); });
}

void mac_icon(const char *path, float side, mac_img *out) {
    mac_ask a = {MAC_ASK_ICON, 0, 0, side};
    int32_t n = (int32_t)strlen(path);
    if (mac_early(&a, path, n, out)) return;
    uint64_t app = mac_app_as_it_is(path);
    if (app && mac_kept(&a, path, n, app, out)) return;
    icon(path, side, NO, out);
    if (app) mac_keep(&a, path, n, app, out);
}

// The kind of a file or folder that looks like all others of its kind: "/" for a folder, or the ending of a file. Null when there
// is something about it that the system looks at: an app to open it with, a custom icon, a tag that colors a folder.
static const char *plain(const char *path) {
    const char *name = strrchr(path, '/'), *dot = name ? strrchr(name, '.') : 0;
    struct stat s;
    if (!name || lstat(path, &s) || s.st_flags) return 0;
    if (S_ISREG(s.st_mode)) {
        if (!dot || dot == name + 1 || !dot[1] || strlen(dot) > 16) return 0;
        if (getxattr(path, XATTR_FINDERINFO_NAME, 0, 0, 0, 0) >= 0 || getxattr(path, "com.apple.LaunchServices.OpenWith", 0, 0, 0, 0) >= 0) return 0;
        return dot + 1;
    }
    // Those with a picture of their own, such as Documents, lie in the home folder or near the root; with a dot it may be a package.
    if (!S_ISDIR(s.st_mode) || dot || !name[1]) return 0;
    int deep = 0;
    for (const char *p = path; *p; p++) deep += *p == '/';
    const char *home = getenv("HOME");
    if (deep < 4 || (home && strlen(home) == (size_t)(name - path) && !strncmp(path, home, name - path))) return 0;
    char about[64];
    ssize_t n = listxattr(path, about, sizeof about, 0);
    return n == 0 || (n == sizeof "com.apple.provenance" && !strcmp(about, "com.apple.provenance")) ? "/" : 0;
}

void mac_file_icon(const char *path, float side, mac_img *out) {
    // The last ones of files that look like others of their kind, until the panel comes again: another app may open them then.
    enum { KEPT = 24 };
    static struct {
        char kind[24];
        mac_img img;
        int settled; // the same twice: the first of a kind the system has not drawn yet may be a stand-in
    } kept[KEPT];
    static int next;
    const char *like = plain(path);
    char kind[24];
    if (!like) {
        icon(path, side, YES, out);
        return;
    }
    snprintf(kind, sizeof kind, "%d%d %s", mac_dark(), mac_shown & 1023, like);
    int i = 0;
    while (i < KEPT && (strcmp(kept[i].kind, kind) || kept[i].img.width != side)) i++;
    if (i == KEPT) {
        i = next++ % KEPT;
        mac_room_free(kept[i].img.rgba);
        memset(kept + i, 0, sizeof *kept);
        kept[i].img.width = side;
        strlcpy(kept[i].kind, kind, sizeof kept[i].kind);
    }
    mac_img *k = &kept[i].img;
    if (!kept[i].settled) icon(path, side, YES, out);
    else *out = *k;
    if (!out->rgba) return;
    size_t n = (size_t)out->w * out->h * 4;
    if (kept[i].settled) {
        out->rgba = memcpy(mac_room(n), k->rgba, n);
        return;
    }
    kept[i].settled = k->rgba && k->w == out->w && !memcmp(k->rgba, out->rgba, n);
    mac_room_free(k->rgba);
    *k = *out;
    k->rgba = memcpy(mac_room(n), out->rgba, n);
}

// Any thread may call it.
CGImageRef mac_decoded(const char *path, float w, float h) {
    CGImageRef i = 0;
    @autoreleasepool {
        CGImageSourceRef s = path[0] == ':' ? CGImageSourceCreateWithData((__bridge CFDataRef)own(path + 1), 0)
                                            : CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:@(path)], 0);
        if (!s) return 0;
        NSDictionary *about = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(s, 0, 0));
        CGFloat pw = [about[(id)kCGImagePropertyPixelWidth] doubleValue], ph = [about[(id)kCGImagePropertyPixelHeight] doubleValue];
        if ([about[(id)kCGImagePropertyOrientation] intValue] >= 5) { CGFloat t = pw; pw = ph; ph = t; }
        if (pw > 0 && ph > 0) {
            CGFloat k = MIN(1, MIN(w * SCALE / pw, h * SCALE / ph));
            NSDictionary *how = @{(id)kCGImageSourceCreateThumbnailFromImageAlways : @YES, (id)kCGImageSourceCreateThumbnailWithTransform : @YES,
                                  (id)kCGImageSourceShouldCacheImmediately : @YES,
                                  (id)kCGImageSourceThumbnailMaxPixelSize : @(ceil(MAX(pw, ph) * k))};
            i = CGImageSourceCreateThumbnailAtIndex(s, 0, (__bridge CFDictionaryRef)how);
        }
        CFRelease(s);
    }
    return i;
}

void mac_picture(const char *path, float w, float h, mac_img *out) {
    memset(out, 0, sizeof *out);
    if (path[0] == ':' && mac_guide_picture(path + 1, w, h, out)) return;
    CGImageRef i = mac_decoded(path, w, h);
    if (!i) return;
    mac_pixels(i, out);
    CGImageRelease(i);
}
