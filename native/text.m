// text.m: the system's text, as its own views draw it
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <mach/mach.h>
#import <sys/mman.h>
#include <pthread.h>
#import "mac.h"
#import "mac_in.h"

#define SCALE 2.0

void mac_free(void *p) { free(p); }

// Before the pixels stands how much was mapped for them, 0 for memory of malloc.
void *mac_room(size_t n) {
    size_t mapped = n + 16 > vm_page_size ? round_page(n + 16) : 0;
    size_t *p = mapped ? mmap(0, mapped, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0) : calloc(1, n + 16);
    if (!p || p == MAP_FAILED) return 0;
    *p = mapped;
    return p + 2;
}

void mac_room_free(void *p) {
    if (!p) return;
    size_t *start = (size_t *)p - 2;
    if (*start) munmap(start, *start);
    else free(start);
}

static CGFloat weight_of(int32_t w) {
    if (w <= 100) return NSFontWeightUltraLight;
    if (w <= 200) return NSFontWeightThin;
    if (w <= 300) return NSFontWeightLight;
    if (w <= 400) return NSFontWeightRegular;
    if (w <= 500) return NSFontWeightMedium;
    if (w <= 600) return NSFontWeightSemibold;
    if (w <= 700) return NSFontWeightBold;
    if (w <= 800) return NSFontWeightHeavy;
    return NSFontWeightBlack;
}

// The first pictures are drawn on several threads (early.m): until the block ends, this one has `lock` to itself.
#define ALONE(lock) __attribute__((cleanup(let_go), unused)) pthread_mutex_t *held = &lock; pthread_mutex_lock(held)
static void let_go(pthread_mutex_t **lock) { pthread_mutex_unlock(*lock); }

NSFont *mac_font(float size, int32_t weight, int32_t flags) {
    static NSMutableDictionary<NSNumber *, NSFont *> *kept;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    ALONE(lock);
    if (!kept) kept = [NSMutableDictionary new];
    NSNumber *key = @(((int64_t)(size * 16) << 32) | ((int64_t)weight << 8) | (flags & (MAC_MONO | MAC_ROUNDED | MAC_DIGITS | MAC_SERIF | MAC_FIXED)));
    NSFont *f = kept[key];
    if (f) return f;
    CGFloat w = weight_of(weight);
    if (flags & MAC_MONO) f = [NSFont monospacedSystemFontOfSize:size weight:w];
    else if (flags & MAC_FIXED) f = [NSFont userFixedPitchFontOfSize:size];
    else if (flags & MAC_DIGITS) f = [NSFont monospacedDigitSystemFontOfSize:size weight:w];
    else f = [NSFont systemFontOfSize:size weight:w];
    if (flags & MAC_ROUNDED) f = [NSFont fontWithDescriptor:[f.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded] size:size] ?: f;
    kept[key] = f;
    return f;
}

static NSString *string_of(const char *s, int32_t n) {
    NSString *t = [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding];
    // Bytes cut inside a character still show what can be read.
    return t ?: [[NSString alloc] initWithBytes:s length:n encoding:NSISOLatin1StringEncoding] ?: @"";
}

static CGColorRef color_of(uint32_t c) CF_RETURNS_RETAINED {
    return CGColorCreateSRGB(((c >> 16) & 255) / 255.0, ((c >> 8) & 255) / 255.0, (c & 255) / 255.0, 1);
}

// Where a text is drawn before what is painted of it is copied: clear, and always the same unless the text needs more room. The
// text goes to its lower left.
enum { WIDE = 1024, TALL = 64 };
static pthread_mutex_t g_canvas = PTHREAD_MUTEX_INITIALIZER; // held from canvas() to take()

static CGContextRef canvas(int32_t w, int32_t h, uint32_t color) {
    static CGColorSpaceRef space;
    static CGContextRef kept;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    int fits = w <= WIDE && h <= TALL;
    CGContextRef c = fits ? kept : 0;
    if (!c) {
        size_t wide = fits ? WIDE : w, tall = fits ? TALL : h;
        void *px = mmap(0, wide * tall * 4, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        if (px == MAP_FAILED) return 0;
        c = CGBitmapContextCreate(px, wide, tall, 8, wide * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextScaleCTM(c, SCALE, SCALE);
        CGContextSetShouldSmoothFonts(c, true);
        if (fits) kept = c;
    }
    CGContextSaveGState(c);
    CGContextClipToRect(c, CGRectMake(0, 0, w / SCALE, h / SCALE));
    CGContextSetTextMatrix(c, CGAffineTransformIdentity);
    CGColorRef ink = color_of(color);
    CGContextSetFillColorWithColor(c, ink);
    CGColorRelease(ink);
    return c;
}

// What is painted of the w × h pixels of the text, and a clear one around it, their alpha times that of `color`; text is of one
// color but for emoji. Ends the use of the canvas.
static void take(CGContextRef c, int32_t w, int32_t h, uint32_t color, BOOL emoji, mac_img *out) {
    if (!c) return;
    CGContextRestoreGState(c);
    int32_t wide = (int32_t)CGBitmapContextGetWidth(c), tall = (int32_t)CGBitmapContextGetHeight(c);
    uint32_t *all = CGBitmapContextGetData(c), *px = all + (size_t)(tall - h) * wide;
    int32_t left = w, right = -1, top = h, bottom = -1;
    for (int32_t y = 0; y < h; y++) {
        const uint32_t *row = px + (size_t)y * wide;
        uint32_t any = 0;
        for (int32_t x = 0; x < w; x++) any |= row[x];
        if (!any) continue;
        if (top == h) top = y;
        bottom = y;
        for (int32_t x = 0; x < left; x++) if (row[x]) left = x;
        for (int32_t x = w - 1; x > right; x--) if (row[x]) right = x;
    }
    if (bottom >= 0) {
        left = MAX(0, left - 1);
        top = MAX(0, top - 1);
        out->w = MIN(w, right + 2) - left;
        out->h = MIN(h, bottom + 2) - top;
        out->x += left / SCALE;
        out->y += top / SCALE;
        out->rgba = mac_room((size_t)out->w * out->h * 4);
    }
    uint32_t a = color >> 24, r = (color >> 16) & 255, g = (color >> 8) & 255, b = color & 255;
    for (int32_t y = 0; y < out->h && out->rgba; y++) {
        const uint8_t *from = (const uint8_t *)(px + (size_t)(top + y) * wide + left);
        uint8_t *to = out->rgba + (size_t)y * out->w * 4;
        for (int32_t x = 0; x < out->w; x++, from += 4, to += 4) {
            uint32_t k = from[3];
            if (emoji && k) {
                to[0] = MIN(255, (from[0] * 255 + k / 2) / k);
                to[1] = MIN(255, (from[1] * 255 + k / 2) / k);
                to[2] = MIN(255, (from[2] * 255 + k / 2) / k);
            } else { to[0] = r; to[1] = g; to[2] = b; }
            to[3] = (k * a + 127) / 255;
        }
    }
    if (wide == WIDE && tall == TALL) {
        for (int32_t y = 0; y < h; y++) memset(px + (size_t)y * wide, 0, (size_t)w * 4);
        return;
    }
    CGContextRelease(c);
    munmap(all, (size_t)wide * tall * 4);
}

static BOOL has_emoji(CTLineRef line) {
    for (id run in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        NSDictionary *a = (__bridge NSDictionary *)CTRunGetAttributes((__bridge CTRunRef)run);
        CTFontRef f = (__bridge CTFontRef)a[(id)kCTFontAttributeName];
        if (f && (CTFontGetSymbolicTraits(f) & kCTFontTraitColorGlyphs)) return YES;
    }
    return NO;
}

static CTLineRef line_of(NSString *s, NSFont *f) CF_RETURNS_RETAINED {
    NSDictionary *a = @{NSFontAttributeName : f, (id)kCTForegroundColorFromContextAttributeName : @YES};
    return CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:s attributes:a]);
}

static CTLineRef cut(CTLineRef line, NSFont *f, float max, int32_t flags) CF_RETURNS_RETAINED {
    CTLineRef dots = line_of(@"\u2026", f);
    CTLineRef made = CTLineCreateTruncatedLine(line, max, flags & MAC_MIDDLE ? kCTLineTruncationMiddle : kCTLineTruncationEnd, dots);
    CFRelease(dots);
    return made ?: (CTLineRef)CFRetain(line);
}

static float up(double v) { return ceil(v * SCALE - 1e-6) / SCALE; }

#define PAD 3 // points around a line for what leans out of it

// The line measured last: a text is often drawn right after it was measured, and shaping it is most of the work of both.
static pthread_mutex_t g_measured = PTHREAD_MUTEX_INITIALIZER;
static NSString *g_text;
static NSFont *g_font;
static CTLineRef g_line;

static void keep_line(NSString *t, NSFont *f, CTLineRef line) {
    ALONE(g_measured);
    if (g_line) CFRelease(g_line);
    g_text = t;
    g_font = f;
    g_line = line;
}

static CTLineRef measured_line(NSString *t, NSFont *f) {
    {
        ALONE(g_measured);
        if (g_line && f == g_font && [t isEqualToString:g_text]) return (CTLineRef)CFRetain(g_line);
    }
    return line_of(t, f);
}

void mac_text(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float max, uint32_t color, mac_img *out) {
    mac_ask ask = {MAC_ASK_TEXT, weight, flags, size, max, color};
    BOOL alone = n > 1 && n <= 40 && (uint8_t)s[0] >= 0xe2; // it may be an emoji on its own
    if (mac_early(&ask, s, n, out) || (alone && mac_kept(&ask, s, n, 0, out))) return;
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        NSFont *f = mac_font(size, weight, flags);
        CTLineRef line = measured_line(string_of(s, n), f);
        double wide = CTLineGetTypographicBounds(line, 0, 0, 0);
        if (max > 0 && up(wide) > max) {
            CTLineRef shorter = cut(line, f, max, flags);
            CFRelease(line);
            line = shorter;
            wide = CTLineGetTypographicBounds(line, 0, 0, 0);
        }
        int asc = (int)round(f.ascender), h = asc + (int)ceil(-f.descender);
        out->x = -PAD;
        out->y = -PAD;
        out->width = up(wide);
        out->height = h;
        int32_t w = (int32_t)((out->width + PAD * 2) * SCALE), tall = (h + PAD * 2) * SCALE;
        ALONE(g_canvas);
        CGContextRef c = canvas(w, tall, color);
        CGContextSetTextPosition(c, PAD, h - asc + PAD);
        CTLineDraw(line, c);
        BOOL emoji = has_emoji(line);
        take(c, w, tall, color, emoji, out);
        if (alone && emoji && CTLineGetGlyphCount(line) == 1) mac_keep(&ask, s, n, 0, out);
        CFRelease(line);
    }
}

float mac_text_width(const char *s, int32_t n, float size, int32_t weight, int32_t flags) {
    @autoreleasepool {
        NSString *t = string_of(s, n);
        NSFont *f = mac_font(size, weight, flags);
        CTLineRef line = line_of(t, f);
        double wide = CTLineGetTypographicBounds(line, 0, 0, 0);
        keep_line(t, f, line);
        return up(wide);
    }
}

void mac_text_carets(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float *out) {
    @autoreleasepool {
        NSString *t = string_of(s, n);
        CTLineRef line = line_of(t, mac_font(size, weight, flags));
        CFIndex at = 0;
        int32_t i = 0;
        float x = 0;
        while (i < n) {
            uint8_t lead = (uint8_t)s[i];
            int bytes = lead < 0x80 ? 1 : lead < 0xe0 ? 2 : lead < 0xf0 ? 3 : 4;
            x = CTLineGetOffsetForStringIndex(line, MIN(at, (CFIndex)t.length), 0);
            for (int k = 0; k < bytes && i < n; k++) out[i++] = x;
            at += bytes == 4 ? 2 : 1;
        }
        out[n] = CTLineGetTypographicBounds(line, 0, 0, 0);
        CFRelease(line);
    }
}

void mac_paragraph(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float width, int32_t lines, float leading,
                  uint32_t color, mac_img *out) {
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        NSFont *f = mac_font(size, weight, flags);
        NSDictionary *a = @{NSFontAttributeName : f, (id)kCTForegroundColorFromContextAttributeName : @YES};
        NSAttributedString *t = [[NSAttributedString alloc] initWithString:string_of(s, n) attributes:a];
        CTTypesetterRef setter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)t);
        NSMutableArray *made = [NSMutableArray new];
        CFIndex at = 0, end = t.length;
        BOOL emoji = NO;
        double widest = 0;
        while (at < end && (lines <= 0 || (int32_t)made.count < lines)) {
            CFIndex got = flags & MAC_PLAIN_BREAK ? CTTypesetterSuggestClusterBreak(setter, at, width) : CTTypesetterSuggestLineBreak(setter, at, width);
            if (got <= 0) break;
            BOOL last = lines > 0 && (int32_t)made.count == lines - 1 && at + got < end;
            CTLineRef line = CTTypesetterCreateLine(setter, CFRangeMake(at, last ? end - at : got));
            if (last) {
                // What is left goes on one line, up to its first break, and is cut there.
                CFRelease(line);
                NSString *rest = [t.string substringFromIndex:at];
                NSRange nl = [rest rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet];
                if (nl.location != NSNotFound) rest = [[rest substringToIndex:nl.location] stringByAppendingString:@"\u2026"];
                CTLineRef whole = line_of(rest, f);
                line = cut(whole, f, width, flags);
                CFRelease(whole);
            }
            emoji = emoji || has_emoji(line);
            widest = MAX(widest, CTLineGetTypographicBounds(line, 0, 0, 0) - CTLineGetTrailingWhitespaceWidth(line));
            [made addObject:CFBridgingRelease(line)];
            at += got;
        }
        CFRelease(setter);
        int asc = (int)round(f.ascender);
        if (leading <= 0) leading = asc + (int)ceil(-f.descender);
        float h = leading * MAX(1, (int)made.count);
        out->x = -PAD;
        out->y = -PAD;
        out->width = up(widest);
        out->height = h;
        float full = flags & MAC_CENTER ? width : out->width;
        int32_t w = (int32_t)ceil((full + PAD * 2) * SCALE), tall = (int32_t)ceil((h + PAD * 2) * SCALE);
        ALONE(g_canvas);
        CGContextRef c = canvas(w, tall, color);
        for (NSUInteger i = 0; i < made.count; i++) {
            CTLineRef line = (__bridge CTLineRef)made[i];
            double wide = CTLineGetTypographicBounds(line, 0, 0, 0) - CTLineGetTrailingWhitespaceWidth(line);
            double x = flags & MAC_CENTER ? round((width - wide) / 2 * SCALE) / SCALE : 0;
            CGContextSetTextPosition(c, PAD + x, h + PAD - (leading * i + asc));
            CTLineDraw(line, c);
        }
        take(c, w, tall, color, emoji, out);
    }
}
