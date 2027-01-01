// windows.m: the launcher's panel, and the glass under and over the engine's picture
#import <AppKit/AppKit.h>
#import <ColorSync/ColorSync.h>
#import <IOSurface/IOSurface.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "mac.h"
#import "mac_in.h"

#define SCALE 2.0
#define SLOTS 8

static int g_look;

// The engine opens an NSWindow of a class of its own; NSPanel adds only behavior to that, so the window becomes one.
@interface NacooPanel : NSPanel
@end

@implementation NacooPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (NSRect)constrainFrameRect:(NSRect)r toScreen:(NSScreen *)s { return r; }
@end

// The model's menu takes the keyboard, ours leaves it to the engine; its glass shall not look like that of a window aside.
@interface NacooMenuPanel : NSPanel
@end

@implementation NacooMenuPanel
- (BOOL)hasKeyAppearance { return YES; }
- (BOOL)_hasActiveAppearance { return YES; }
- (BOOL)_hasKeyAppearance { return YES; }
@end

// Lets the pointer through to the engine's view under it.
@interface NacooGlassHost : NSView
@end

@implementation NacooGlassHost
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (BOOL)isFlipped { return YES; }
@end

static NSWindow *g_panel; // the launcher or, in the settings' process and the guide's, their window
NSWindow *mac_window_of;
static BOOL g_settings; // it is theirs
static BOOL g_guide;    // it is the guide's
static NSView *g_under, *g_scrim, *g_back, *g_bar;
static NSRunningApplication *g_before;
static float g_width, g_height, g_full, g_radius; // g_full: its height when it is not folded
static struct { NSView *host, *glass; CALayer *picture; uint32_t tint; } g_slots[SLOTS];
static NSPanel *g_menu;

NSView *mac_glass_view(NSRect r, CGFloat radius) {
    Class k = NSClassFromString(@"NSGlassEffectView");
    if (!k) {
        NSVisualEffectView *v = [[NSVisualEffectView alloc] initWithFrame:r];
        v.material = NSVisualEffectMaterialHUDWindow;
        v.state = NSVisualEffectStateActive;
        v.wantsLayer = YES;
        v.layer.cornerRadius = radius;
        return v;
    }
    NSView *v = [[k alloc] initWithFrame:r];
    [v setValue:@(radius) forKey:@"cornerRadius"];
    return v;
}

BOOL mac_moves = YES;

void mac_follow_motion(NSWindow *w) { w.animationBehavior = mac_moves ? NSWindowAnimationBehaviorDocumentWindow : NSWindowAnimationBehaviorNone; }

void mac_motion(int32_t on) {
    mac_moves = on != 0;
    if (!g_settings) mac_follow_motion(g_panel);
    mac_follow_motion(g_menu);
    mac_floats_motion();
}

int32_t mac_dark(void) {
    if (g_look) return g_look == 2;
    @autoreleasepool {
        return [[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
            isEqual:NSAppearanceNameDarkAqua];
    }
}

uint32_t mac_color(const char *name) {
    @autoreleasepool {
        SEL s = NSSelectorFromString(@(name));
        if (![NSColor respondsToSelector:s]) return 0;
        NSColor *c = ((NSColor *(*)(id, SEL))[NSColor methodForSelector:s])(NSColor.class, s);
        __block uint32_t v = 0;
        [[NSAppearance appearanceNamed:mac_dark() ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
            NSColor *in = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            uint32_t (^byte)(CGFloat) = ^(CGFloat x) { return (uint32_t)(MIN(MAX(x, 0), 1) * 255 + 0.5); };
            v = byte(in.alphaComponent) << 24 | byte(in.redComponent) << 16 | byte(in.greenComponent) << 8 | byte(in.blueComponent);
        }];
        return v;
    }
}

CGColorRef mac_scrim(void) {
    static CGColorRef colors[2];
    int dark = mac_dark();
    if (!colors[dark]) colors[dark] = CGColorCreateSRGB(!dark, !dark, !dark, dark ? 0.40 : 0.55);
    return colors[dark];
}

void mac_recolor(void) {
    [CATransaction begin];
    CATransaction.disableActions = YES;
    g_scrim.layer.backgroundColor = mac_scrim();
    if (g_guide) g_under.layer.contents = CFBridgingRelease(mac_atmosphere(g_under.bounds.size.width, g_under.bounds.size.height));
    [CATransaction commit];
}

void mac_look(int32_t look) {
    g_look = look;
    NSApp.appearance = look == 0 ? nil : [NSAppearance appearanceNamed:look == 2 ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    mac_recolor();
    mac_early_start();
}

static NSRunningApplication *in_front(void) {
    NSRunningApplication *a = NSWorkspace.sharedWorkspace.frontmostApplication;
    return [a isEqual:NSRunningApplication.currentApplication] ? nil : a;
}

NSRunningApplication *mac_before(void) { return g_panel.isVisible ? g_before : in_front(); }

// cpui-x keeps every key for its own view and sends none on. Those for another window, and all while mac_record listens,
// go their usual way here, before the engine sees them.
@interface NacooApp : NSApplication
@end
@implementation NacooApp
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)until inMode:(NSRunLoopMode)mode dequeue:(BOOL)take {
    for (;;) {
        NSEvent *e = [super nextEventMatchingMask:mask untilDate:until inMode:mode dequeue:take];
        BOOL key = e.type == NSEventTypeKeyDown || (mac_recording && e.type == NSEventTypeFlagsChanged);
        if (!take || !key || !e.window || (e.window == mac_window_of && !mac_recording)) return e;
        [self sendEvent:e];
    }
}
@end

// Every app that this one opens gets its environment. Started from a shell that is the shell's, and an Electron app that finds
// ELECTRON_RUN_AS_NODE there ends at once without a word. So of a shell's only what an app has from the Dock stays.
static void leave_shell(void) {
    if (!getenv("SHLVL")) return;
    NSSet *stay = [NSSet setWithObjects:@"HOME", @"USER", @"LOGNAME", @"SHELL", @"TMPDIR", @"SSH_AUTH_SOCK", @"COMMAND_MODE", nil];
    for (NSString *name in NSProcessInfo.processInfo.environment)
        if (![stay containsObject:name] && ![name hasPrefix:@"NACOO_"] && ![name hasPrefix:@"XPC_"] && ![name hasPrefix:@"__CF"]) unsetenv(name.UTF8String);
    setenv("PATH", "/usr/bin:/bin:/usr/sbin:/sbin", 1);
}

void mac_app(int32_t role) {
    leave_shell();
    [NSApplication sharedApplication];
    // Not NSApp.class: that does not tell of the class the system puts there when it observes the object, which must stay.
    if (object_getClass(NSApp) == NSApplication.class) object_setClass(NSApp, NacooApp.class);
    mac_listen();
    [NSApp setActivationPolicy:role == MAC_SETTINGS ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory];
    // The engine does this with its first window on the screen, which for the launcher comes late.
    if (role == MAC_LAUNCHER) [NSApp finishLaunching];
    if (role == MAC_LAUNCHER) mac_listen_again();
    if (role == MAC_LAUNCHER) mac_early_read();
    if (role == MAC_LAUNCHER) return;
    // The settings and the guide go with the launcher that started them, however that ends.
    static dispatch_source_t launcher;
    launcher = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, getppid(), DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    dispatch_source_set_event_handler(launcher, ^{ mac_post(MAC_TOLD, 0, @"quit"); });
    dispatch_resume(launcher);
}

static void round_off(CALayer *l, CGFloat radius) {
    l.cornerRadius = radius;
    l.cornerCurve = kCACornerCurveContinuous;
    l.masksToBounds = YES;
}

// --- where the panel stands (PalettePlacement.swift; a place is that of the panel's top left)

enum { NEAR = 8, GRASP = 44, BAR = 56, FAST = 600 }; // paletteSnapDistance, paletteMinimumVisible, compactHeight, maxSnapEntrySpeedPointsPerSecond
enum { FREE, HOME, MIDDLE };                         // the heights it snaps to, on the center line only

static BOOL g_follow = YES;
static NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *g_places; // of a display: right of its left edge, down from its top, 1 in its middle

static NSString *key_of(NSScreen *s) {
    CGDirectDisplayID id = [s.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
    CFUUIDRef u = id ? CGDisplayCreateUUIDFromDisplayID(id) : NULL;
    if (!u) return id ? @(id).stringValue : @"primary";
    NSString *name = CFBridgingRelease(CFUUIDCreateString(NULL, u));
    CFRelease(u);
    return name.lowercaseString;
}

static NSPoint home_of(NSRect v) { return NSMakePoint(round(NSMidX(v) - g_width / 2), NSMaxY(v) - round(v.size.height * 0.18)); }
static CGFloat middle_of(NSRect v) { return NSMidY(v) + g_full / 2; }

static NSRect place(float h) {
    NSScreen *s = NSScreen.screens.firstObject;
    for (NSScreen *each in NSScreen.screens)
        if (g_follow ? NSMouseInRect(NSEvent.mouseLocation, each.frame, NO) : NSEqualPoints(each.frame.origin, NSZeroPoint)) s = each;
    NSRect v = s.visibleFrame;
    NSPoint at = home_of(v);
    NSArray<NSNumber *> *kept = g_places[key_of(s)];
    if (kept) {
        NSPoint to = kept[2].intValue ? NSMakePoint(at.x, middle_of(v)) : NSMakePoint(NSMinX(v) + kept[0].doubleValue, NSMaxY(v) - kept[1].doubleValue);
        NSRect seen = NSIntersectionRect(v, NSMakeRect(to.x, to.y - BAR, g_width, BAR));
        if (seen.size.width >= GRASP && seen.size.height >= GRASP) at = to;
    }
    return NSMakeRect(at.x, at.y - h, g_width, h);
}

void mac_panel_follow(int32_t on) { g_follow = on != 0; }

void mac_panel_at(const char *display, float x, float y, int32_t middle) {
    @autoreleasepool {
        if (!g_places) g_places = [NSMutableDictionary dictionary];
        if (display) g_places[@(display)] = @[ @(x), @(y), @(middle) ];
        else [g_places removeAllObjects];
    }
}

// The window's shadow is that of what the screen shows, which comes later than what is told here.
static void new_shadow(NSWindow *of) {
    [of invalidateShadow];
    for (int i = 1; i < 3; i++)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [of invalidateShadow]; });
}

int32_t mac_panel(const char *title, float w, float h, float radius) {
    @autoreleasepool {
        // The engine's is the only one yet. It has no title: for one that nobody sees AppKit would load all that it has for fonts.
        NSWindow *win = NSApp.windows.firstObject;
        if (!win) return 0;
        win.accessibilityTitle = @(title);
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        mac_window_of = g_panel = win;
        g_width = w;
        g_height = g_full = h;
        g_radius = radius;
        // Who watches a property of the window does so through a class of its own that Foundation made from the window's, and is looked for
        // under that when it stops: the engine's (winit) would throw at the end of the program. It starts again after the change.
        id watcher = win.delegate;
        BOOL watched = NO;
        @try {
            [win removeObserver:watcher forKeyPath:@"effectiveAppearance"];
            watched = YES;
        } @catch (NSException *none) {}
        object_setClass(win, NacooPanel.class);
        if (watched) [win addObserver:watcher forKeyPath:@"effectiveAppearance" options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld context:NULL];
        NSPanel *panel = (NSPanel *)win;
        panel.styleMask = NSWindowStyleMaskBorderless | NSWindowStyleMaskFullSizeContentView | NSWindowStyleMaskNonactivatingPanel;
        // The window server learns of this only when a window is made so.
        SEL prevent = NSSelectorFromString(@"_setPreventsActivation:");
        if ([win respondsToSelector:prevent]) ((void (*)(id, SEL, BOOL))[win methodForSelector:prevent])(win, prevent, YES);
        panel.floatingPanel = YES;
        panel.hidesOnDeactivate = NO;
        win.level = 9;
        win.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        win.opaque = NO;
        win.backgroundColor = NSColor.clearColor;
        win.hasShadow = YES;
        mac_follow_motion(win);
        win.releasedWhenClosed = NO;
        win.movable = NO;
        win.acceptsMouseMovedEvents = YES;
        NSView *view = win.contentView, *frame = view.superview;
        frame.wantsLayer = YES;
        NSRect r = NSMakeRect(0, 0, w, h);
        g_under = [[NSView alloc] initWithFrame:r];
        g_under.wantsLayer = YES;
        round_off(g_under.layer, radius);
        g_back = mac_glass_view(r, 0);
        g_back.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [g_under addSubview:g_back];
        g_scrim = [[NSView alloc] initWithFrame:r];
        g_scrim.wantsLayer = YES;
        round_off(g_scrim.layer, radius);
        g_under.autoresizingMask = g_scrim.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [frame addSubview:g_under positioned:NSWindowBelow relativeTo:view];
        [frame addSubview:g_scrim positioned:NSWindowBelow relativeTo:view];
        view.wantsLayer = YES;
        round_off(view.layer, radius);
        mac_recolor();
        mac_running_known();
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification object:win queue:nil usingBlock:^(NSNotification *n) {
            mac_post(MAC_RESIGN, 0, nil);
        }];
        // A window over it dims it for a moment, and the shadow would stay that of then.
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:win queue:nil usingBlock:^(NSNotification *n) { new_shadow(g_panel); }];
        return 1;
    }
}

void mac_panel_height(float h) {
    if (!g_panel || h == g_height) return;
    NSRect f = g_panel.frame;
    g_height = h;
    [g_panel setFrame:NSMakeRect(f.origin.x, NSMaxY(f) - h, g_width, h) display:YES];
    new_shadow(g_panel);
}

int mac_shown;

void mac_panel_show(void) {
    if (!g_panel) return;
    mac_shown++;
    if (g_settings) { // asked for again
        [g_panel deminiaturize:nil];
        [NSApp activateIgnoringOtherApps:YES];
        [g_panel makeKeyAndOrderFront:nil];
        return;
    }
    if (!g_panel.isVisible) {
        g_before = in_front();
        [g_panel setFrame:place(g_height) display:YES];
    }
    [g_panel makeKeyAndOrderFront:nil];
    [g_panel orderFrontRegardless];
    [g_panel makeFirstResponder:g_panel.contentView];
    new_shadow(g_panel);
    mac_early_end();
    mac_index_open(1);
}

void mac_flush(void) { [CATransaction flush]; }

@interface NacooBeat : NSObject
@end
@implementation NacooBeat
- (void)beat:(CADisplayLink *)link {
    link.paused = YES;
    mac_post(MAC_PICTURE, 0, nil);
}
@end

void mac_next_picture(void) {
    static CADisplayLink *link;
    if (!link) {
        link = [g_panel.contentView displayLinkWithTarget:[NacooBeat new] selector:@selector(beat:)];
        link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
        [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    link.paused = NO;
}

// Any setter opens the transaction that a flush ends. Those of begin and commit then are parts of it; alone each goes to the screen when it
// ends. The turn of the run loop would end it too, but in the Rust version a letter came 8 ms later that way.
void mac_together(int32_t later) {
    CATransaction.disableActions = NO;
    if (later) dispatch_async(dispatch_get_main_queue(), ^{ [CATransaction flush]; });
}

static void menu_away(void) {
    if (!g_menu.parentWindow) return;
    [g_panel removeChildWindow:g_menu];
    [g_menu orderOut:nil];
}

void mac_panel_hide(int32_t give_back) {
    if (!g_panel.isVisible) return;
    menu_away();
    [g_panel orderOut:nil];
    mac_index_open(0);
    if (give_back) [g_before activateWithOptions:0];
}

int32_t mac_panel_visible(void) { return g_panel.isVisible; }

// --- moving the panel (PaletteWindowController.swift, PaletteDropGuide….swift): two lines down the screen beside its place and one
// over it show where it belongs, and it snaps to them

static const CGFloat WIDE = 2, DASH = 8, HOLE = 12, DIM_FROM = 36, DIM_OVER = 180, GUIDE = 0.24; // Theme.Size.dropGuide…, Theme.Duration.dropGuide
static NSPanel *g_guides;
static CAShapeLayer *g_lines[2]; // down, across
static int g_flash;              // the last flash, so that an older one does not end it

static CGFloat nearness(CGFloat d) { return MAX(0, 1 - MAX(0, d - DIM_FROM) / DIM_OVER); }

static void guide_color(int which, BOOL armed) {
    [CATransaction begin];
    CATransaction.animationDuration = mac_moves ? GUIDE : 0;
    CATransaction.animationTimingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    __block CGColorRef c;
    [[NSAppearance appearanceNamed:mac_dark() ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
        c = CGColorRetain(armed ? NSColor.systemBlueColor.CGColor : [NSColor colorWithSRGBRed:mac_dark() green:mac_dark() blue:mac_dark() alpha:0.35].CGColor);
    }];
    g_lines[which].strokeColor = c;
    CGColorRelease(c);
    [CATransaction commit];
}

static void guide_flash(BOOL down, BOOL across) {
    int mine = ++g_flash;
    guide_color(0, down);
    guide_color(1, across);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(GUIDE * 2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != g_flash) return;
        guide_color(0, NO);
        guide_color(1, NO);
    });
}

static void guides(NSScreen *s, NSPoint home, NSPoint at) {
    NSRect f = s.frame;
    if (!g_guides) {
        g_guides = [[NSPanel alloc] initWithContentRect:f styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        g_guides.opaque = NO;
        g_guides.backgroundColor = NSColor.clearColor;
        g_guides.hasShadow = NO;
        g_guides.level = g_panel.level - 1;
        g_guides.ignoresMouseEvents = YES;
        g_guides.hidesOnDeactivate = NO;
        g_guides.animationBehavior = NSWindowAnimationBehaviorNone;
        g_guides.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        g_guides.releasedWhenClosed = NO;
        g_guides.contentView.wantsLayer = YES;
        for (int i = 0; i < 2; i++) {
            g_lines[i] = [CAShapeLayer layer];
            g_lines[i].lineWidth = WIDE;
            g_lines[i].fillColor = NULL;
            [g_guides.contentView.layer addSublayer:g_lines[i]];
        }
    }
    if (!NSEqualRects(g_guides.frame, f)) [g_guides setFrame:f display:NO];
    if (!g_guides.isVisible) {
        g_guides.alphaValue = 0;
        guide_color(0, NO);
        guide_color(1, NO);
        [g_guides orderFrontRegardless];
    }
    if (g_guides.alphaValue < 1)
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
            c.duration = mac_moves ? GUIDE : 0;
            g_guides.animator.alphaValue = 1;
        }];
    [CATransaction begin];
    CATransaction.disableActions = YES;
    // From the top left, as the dashes count; the layer's own coordinates run up.
    CGFloat x = home.x - NSMinX(f) - WIDE, y = NSMaxY(f) - home.y - WIDE / 2, w = g_width + WIDE * 2;
    CGMutablePathRef down = CGPathCreateMutable(), across = CGPathCreateMutable();
    for (int i = 0; i < 2; i++) {
        CGPathMoveToPoint(down, NULL, x + i * w, f.size.height);
        CGPathAddLineToPoint(down, NULL, x + i * w, 0);
    }
    CGPathMoveToPoint(across, NULL, 0, f.size.height - y);
    CGPathAddLineToPoint(across, NULL, f.size.width, f.size.height - y);
    CGFloat dash[2] = {DASH, w / MAX(1, round(w / (DASH + HOLE))) - HOLE}, cross[2] = {y, x};
    for (int i = 0; i < 2; i++) {
        g_lines[i].frame = CGRectMake(0, 0, f.size.width, f.size.height);
        g_lines[i].path = i ? across : down;
        g_lines[i].lineDashPattern = @[ @(dash[i]), @(HOLE) ];
        CGFloat phase = fmod(dash[i] + HOLE / 2 - cross[i], dash[i] + HOLE);
        g_lines[i].lineDashPhase = phase < 0 ? phase + dash[i] + HOLE : phase;
    }
    CGPathRelease(down);
    CGPathRelease(across);
    CGFloat beside = nearness(fabs(at.x - home.x));
    g_lines[0].opacity = beside;
    g_lines[1].opacity = MIN(beside, nearness(fabs(at.y - home.y)));
    [CATransaction commit];
}

static void guides_away(void) {
    g_flash++;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = mac_moves ? GUIDE : 0;
        g_guides.animator.alphaValue = 0;
    } completionHandler:^{ if (g_guides.alphaValue == 0) [g_guides orderOut:nil]; }];
}

typedef struct { NSPoint at; BOOL line; int height; } snap_t;

static snap_t snapped(NSPoint p, NSPoint home, NSRect v, snap_t was, CGFloat speed) {
    BOOL slow = speed <= FAST;
    if (fabs(p.x - home.x) > NEAR * (was.line ? 2 : 1) || !(was.line || slow)) return (snap_t){p, NO, FREE};
    CGFloat middle = middle_of(v), to_home = fabs(p.y - home.y), to_middle = fabs(p.y - middle);
    int height = to_home <= NEAR && to_home <= to_middle ? HOME : to_middle <= NEAR ? MIDDLE : FREE;
    if (!slow && height != was.height) height = FREE;
    return (snap_t){NSMakePoint(home.x, height == HOME ? home.y : height == MIDDLE ? middle : p.y), YES, height};
}

// The guide's window has no places of its own.
static void drag_guide(void) {
    NSPoint from = NSEvent.mouseLocation, origin = g_panel.frame.origin;
    [g_panel trackEventsMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp timeout:DBL_MAX mode:NSEventTrackingRunLoopMode handler:^(NSEvent *e, BOOL *stop) {
        NSPoint m = NSEvent.mouseLocation;
        *stop = !e || e.type == NSEventTypeLeftMouseUp;
        if (*stop && e) [NSApp postEvent:e atStart:YES]; // the engine waits for it
        if (!*stop) [g_panel setFrameOrigin:NSMakePoint(origin.x + m.x - from.x, origin.y + m.y - from.y)];
    }];
}

int32_t mac_panel_drag(void) {
    if (!g_panel || NSEvent.pressedMouseButtons != 1) return 0;
    if (g_guide) {
        drag_guide();
        return 1;
    }
    @autoreleasepool {
        NSPoint from = NSEvent.mouseLocation, origin = g_panel.frame.origin;
        __block BOOL dragging = NO, moved = NO;
        __block NSScreen *screen = g_panel.screen ?: NSScreen.mainScreen;
        __block NSPoint home = home_of(screen.visibleFrame), raw = NSMakePoint(origin.x, origin.y + g_height);
        __block snap_t snap = {raw, NO, FREE};
        __block NSTimeInterval then = 0;
        __block CGFloat entered = NAN; // the height at which it came to the center line
        [g_panel trackEventsMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp timeout:DBL_MAX mode:NSEventTrackingRunLoopMode handler:^(NSEvent *e, BOOL *stop) {
            if (!e || e.type == NSEventTypeLeftMouseUp) {
                *stop = YES;
                if (e) [NSApp postEvent:e atStart:YES]; // the engine waits for it
                return;
            }
            NSPoint m = NSEvent.mouseLocation, p = NSMakePoint(origin.x + m.x - from.x, origin.y + g_height + m.y - from.y);
            if (!dragging) {
                if (hypot(m.x - from.x, m.y - from.y) <= 3) return;
                dragging = YES;
                // Being near alone does not hold a fast drag before its first move.
                CGFloat pixel = 1 / screen.backingScaleFactor;
                snap_t s = snapped(raw, home, screen.visibleFrame, snap, 0);
                snap = (snap_t){raw, s.line && fabs(s.at.x - raw.x) <= pixel, fabs(s.at.y - raw.y) <= pixel ? s.height : FREE};
                [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternGeneric performanceTime:NSHapticFeedbackPerformanceTimeNow];
            }
            NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
            CGFloat speed = hypot(p.x - raw.x, p.y - raw.y) / MAX(then ? now - then : 1.0 / 60, 0.001);
            then = now;
            raw = p;
            for (NSScreen *each in NSScreen.screens)
                if (each != screen && NSPointInRect(NSMakePoint(p.x + g_width / 2, p.y - g_height / 2), each.frame)) {
                    screen = each;
                    home = home_of(screen.visibleFrame);
                    snap = (snap_t){p, NO, FREE};
                    entered = NAN;
                    break;
                }
            snap_t next = snapped(p, home, screen.visibleFrame, snap, speed);
            BOOL to_line = next.line && !snap.line, to_home = next.height == HOME && snap.height != HOME;
            if (to_line) entered = p.y;
            if (!next.line || fabs(p.y - entered) > 6) entered = NAN; // dropGuideCombinedFlashTolerance
            if (to_line || (next.height && next.height != snap.height))
                [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternAlignment performanceTime:NSHapticFeedbackPerformanceTimeDrawCompleted];
            guides(screen, home, next.at);
            if (to_home) {
                guide_flash(!isnan(entered), YES);
                entered = NAN;
            } else if (to_line) guide_flash(YES, NO);
            snap = next;
            moved = YES;
            [g_panel setFrameOrigin:NSMakePoint(next.at.x, next.at.y - g_height)];
        }];
        if (!moved) return dragging;
        guides_away();
        NSRect v = screen.visibleFrame;
        NSString *display = key_of(screen);
        float x = snap.at.x - NSMinX(v), y = NSMaxY(v) - snap.at.y;
        int what = !snap.line ? 0 : snap.height == HOME ? 1 : snap.height == MIDDLE ? 2 : 0;
        if (what == 1) [g_places removeObjectForKey:display];
        else mac_panel_at(display.UTF8String, x, y, what == 2);
        mac_post(MAC_MOVED, what, [NSString stringWithFormat:@"%@ %g %g", display, x, y]);
        return 1;
    }
}

// A menu's shadow and the line of light around its glass are the window server's, so it is a window that moves with the panel.
static void menu(float x, float y, float w, float h, float radius) {
    if (!g_menu) {
        NSRect r = NSMakeRect(0, 0, w, h);
        g_menu = [[NacooMenuPanel alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        g_menu.opaque = NO;
        g_menu.backgroundColor = NSColor.clearColor;
        g_menu.hasShadow = YES;
        g_menu.ignoresMouseEvents = YES;
        g_menu.releasedWhenClosed = NO;
        mac_follow_motion(g_menu);
        NSView *all = g_menu.contentView, *under = [[NSView alloc] initWithFrame:all.bounds], *top = [[NacooGlassHost alloc] initWithFrame:all.bounds];
        for (NSView *v in @[ under, top ]) {
            v.wantsLayer = YES;
            v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
            round_off(v.layer, radius);
            [all addSubview:v];
        }
        NSView *g = mac_glass_view(all.bounds, 0);
        g.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [under addSubview:g];
        g_slots[MAC_MENU].picture = [CALayer layer];
        g_slots[MAC_MENU].picture.contentsScale = SCALE;
        [top.layer addSublayer:g_slots[MAC_MENU].picture];
    }
    NSRect p = g_panel.frame, r = NSMakeRect(p.origin.x + x, NSMaxY(p) - y - h, w, h);
    int moved = !NSEqualRects(g_menu.frame, r);
    if (moved) [g_menu setFrame:r display:YES];
    // A window is as high as whole points; half a point is left above, as in the model.
    g_slots[MAC_MENU].picture.frame = CGRectMake(0, g_menu.frame.size.height - h, w, h);
    if (!g_menu.parentWindow) [g_panel addChildWindow:g_menu ordered:NSWindowAbove];
    else if (!moved) return;
    new_shadow(g_menu);
}

// What lies over the engine's picture.
static NSView *over(void) {
    static NSView *all;
    if (!all) {
        NSView *view = g_panel.contentView, *frame = view.superview;
        all = [[NacooGlassHost alloc] initWithFrame:view.frame];
        all.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        all.wantsLayer = YES;
        round_off(all.layer, g_radius); // the glass on it throws a shadow, which must not leave the panel
        [frame addSubview:all positioned:NSWindowAbove relativeTo:view];
    }
    return all;
}

void mac_glass(int32_t slot, int32_t shown, float x, float y, float w, float h, float radius) {
    if (!g_panel || slot < 0 || slot >= SLOTS) return;
    if (slot == MAC_MENU && shown && g_panel.isVisible) {
        [CATransaction begin];
        CATransaction.disableActions = YES;
        menu(x, y, w, h, radius);
        [CATransaction commit];
        return;
    }
    if (slot == MAC_MENU) {
        menu_away();
        return;
    }
    if (!shown) {
        g_slots[slot].host.hidden = YES;
        return;
    }
    [CATransaction begin];
    CATransaction.disableActions = YES;
    NSRect r = NSMakeRect(x, y, w, h);
    if (!g_slots[slot].host) {
        NSView *host = [[NacooGlassHost alloc] initWithFrame:r];
        host.wantsLayer = YES;
        NSView *g = mac_glass_view(NSMakeRect(0, 0, w, h), radius);
        [host addSubview:g];
        CALayer *p = [CALayer layer];
        p.contentsScale = SCALE;
        NSView *top = [[NacooGlassHost alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
        top.wantsLayer = YES;
        [host addSubview:top];
        [top.layer addSublayer:p];
        [over() addSubview:host];
        g_slots[slot].host = host;
        g_slots[slot].glass = g;
        g_slots[slot].picture = p;
    }
    NSView *host = g_slots[slot].host;
    if (!NSEqualRects(host.frame, r)) {
        host.frame = r;
        g_slots[slot].glass.frame = NSMakeRect(0, 0, w, h);
        g_slots[slot].picture.superlayer.frame = CGRectMake(0, 0, w, h);
        [g_slots[slot].glass setValue:@(radius) forKey:@"cornerRadius"];
    }
    g_slots[slot].picture.frame = CGRectMake(0, 0, w, h);
    host.hidden = NO;
    [CATransaction commit];
}

void mac_glass_pop(int32_t slot, float scale, float opacity, float x, float y) {
    if (slot < 0 || slot >= SLOTS || !g_slots[slot].host) return;
    NSView *host = g_slots[slot].host;
    CGPoint at = CGPointMake(x - host.frame.origin.x, y - host.frame.origin.y);
    [CATransaction begin];
    CATransaction.disableActions = YES;
    host.alphaValue = opacity;
    // A view's layer turns around its corner.
    host.layer.affineTransform = CGAffineTransformMake(scale, 0, 0, scale, at.x * (1 - scale), at.y * (1 - scale));
    [CATransaction commit];
}

// Through a surface, which the window server shows as it is: CoreAnimation makes a copy of a CGImage and a table to convert its colors.
void mac_layer_pixels(CALayer *to, const uint32_t *px, int32_t w, int32_t h) {
    IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef)@{
        (id)kIOSurfaceWidth : @(w), (id)kIOSurfaceHeight : @(h), (id)kIOSurfaceBytesPerElement : @4, (id)kIOSurfacePixelFormat : @((uint32_t)'BGRA')});
    if (!s) return;
    IOSurfaceSetValue(s, kIOSurfaceColorSpace, kCGColorSpaceSRGB);
    IOSurfaceLock(s, 0, 0);
    uint8_t *line = IOSurfaceGetBaseAddress(s);
    for (int32_t y = 0; y < h; y++) memcpy(line + y * IOSurfaceGetBytesPerRow(s), px + (size_t)y * w, (size_t)w * 4);
    IOSurfaceUnlock(s, 0, 0);
    [CATransaction begin];
    CATransaction.disableActions = YES;
    to.contents = (__bridge id)s;
    [CATransaction commit];
    CFRelease(s);
}

void mac_glass_pixels(int32_t slot, const uint32_t *px, int32_t w, int32_t h) {
    if (slot >= 0 && slot < SLOTS && g_slots[slot].picture) mac_layer_pixels(g_slots[slot].picture, px, w, h);
}

// --- the caret ------------------------------------------------------------------------------------------------------------

static CAGradientLayer *g_caret;
static BOOL g_aside; // another window has the keyboard

// As the system's own (NSTextInsertionIndicator, which the model's fields have) blinks, read from its layer: it goes and comes in four steps.
// The window server does it, so nothing here wakes up. Each step costs it 8 ms, as it lays a glass window together anew: 0.5 s of processor
// time in 10 s more than a caret without the fade. It is the model's look all the same.
static void blink(void) {
    [g_caret removeAllAnimations];
    if (g_aside) return;
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    a.calculationMode = kCAAnimationDiscrete;
    a.values = @[ @0, @0.25, @0.5, @0.75, @1, @0.75, @0.5, @0.25, @0 ];
    a.keyTimes = @[ @0, @0.0375, @0.075, @0.1125, @0.15, @0.6875, @0.725, @0.7625, @0.8, @1 ];
    a.duration = 1;
    a.repeatCount = HUGE_VALF;
    // The first time it does not come, it is there.
    a.timeOffset = 0.15;
    a.beginTime = CACurrentMediaTime() + a.timeOffset;
    [g_caret addAnimation:a forKey:@"blink"];
}

// Its colors from the top to the bottom, if it stands where the rows dissolve.
static void dissolve(CGColorRef c, float y, float h, float under) {
    const float HIGH = 12;
    if (y >= under) {
        g_caret.colors = nil;
        g_caret.backgroundColor = c;
        return;
    }
    NSMutableArray *colors = [NSMutableArray new], *at = [NSMutableArray new];
    float stops[] = { y, fmaxf(y, fminf(under - HIGH, y + h)), fminf(under, y + h), y + h };
    for (int i = 0; i < 4; i++) {
        CGColorRef part = CGColorCreateCopyWithAlpha(c, CGColorGetAlpha(c) * fminf(1, fmaxf(0, (stops[i] - under + HIGH) / HIGH)));
        [colors addObject:CFBridgingRelease(part)];
        [at addObject:@((stops[i] - y) / h)];
    }
    g_caret.backgroundColor = nil;
    g_caret.colors = colors;
    g_caret.locations = at;
}

void mac_caret(int32_t slot, float x, float y, float w, float h, uint32_t color, double since, float under) {
    static struct { int32_t slot; float x, y, w, h; uint32_t color; double since; float under; } was;
    if (slot == was.slot && x == was.x && y == was.y && w == was.w && h == was.h && color == was.color && since == was.since && under == was.under) return;
    CALayer *on = !g_panel ? nil : slot == MAC_MENU ? g_slots[MAC_MENU].picture : over().layer;
    if (!on) return;
    if (!g_caret) {
        g_caret = [CAGradientLayer layer];
        for (NSNotificationName name in @[ NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification ])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:g_panel queue:nil usingBlock:^(NSNotification *n) {
                [CATransaction begin];
                CATransaction.disableActions = YES;
                g_caret.hidden = g_aside = name == NSWindowDidResignKeyNotification;
                blink();
                [CATransaction commit];
            }];
    }
    BOOL anew = slot != was.slot || since != was.since || !was.color;
    was.slot = slot, was.x = x, was.y = y, was.w = w, was.h = h, was.color = color, was.since = since, was.under = under;
    [CATransaction begin];
    CATransaction.disableActions = YES;
    if (!color) [g_caret removeFromSuperlayer];
    else {
        // Over the engine's picture, but under the glass there.
        if (g_caret.superlayer != on) [on insertSublayer:g_caret atIndex:0];
        g_caret.frame = CGRectMake(x, y, w, h);
        g_caret.cornerRadius = 1.1;
        CACornerMask right = kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
        g_caret.maskedCorners = w < 2 ? right : right | kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner; // its left half cut off by the field
        CGColorRef c = CGColorCreateSRGB((color >> 16 & 255) / 255.0, (color >> 8 & 255) / 255.0, (color & 255) / 255.0, (color >> 24) / 255.0);
        dissolve(c, y, h, under);
        CGColorRelease(c);
        if (anew) blink();
    }
    [CATransaction commit];
}

// --- the compact bar ------------------------------------------------------------------------------------------------------

enum { SIDE = 54, GAP = 10, HIGH = 56 }; // of the compact bar and its buttons

static struct { int on; float wide, melt, middle[SLOTS], scale[SLOTS]; } g_shape; // mac_compact_shape's

// The search field (-1) or a button of the compact bar.
static NSRect bar_part(int i, int buttons) {
    CGFloat wide = g_width - buttons * (SIDE + GAP);
    if (i < 0) return NSMakeRect(0, 0, g_shape.on ? g_shape.wide : wide, HIGH);
    CGFloat x = wide + GAP + i * (SIDE + GAP) + SIDE / 2.0, side = SIDE;
    if (g_shape.on && i < SLOTS) {
        x = g_shape.middle[i];
        side = MAX(SIDE * g_shape.scale[i], 0);
    }
    return NSMakeRect(x - side / 2, (HIGH - side) / 2, side, side);
}

// How far a point is from the edge of a part, below 0 inside, and the way there.
static double off_part(NSRect r, double x, double y, double *dx, double *dy) {
    double round = r.size.height / 2, from = x - MIN(MAX(x, NSMinX(r) + round), NSMaxX(r) - round), far = hypot(from, y);
    *dx = far ? from / far : 0, *dy = far ? y / far : 0;
    return far - round;
}

// What the system's glass draws between two parts that come nearer than half of `melt`, the container's spacing: a smooth union, where the
// less, the more alike the ways to the two are. Measured: right to half a pixel for two circles, 0 to 20 points apart, at a spacing of 8 to 48.
static void add_neck(CGMutablePathRef to, NSRect a, NSRect b, double melt) {
    double left = NSMaxX(a) - a.size.height / 2, right = NSMidX(b);
    NSPoint edge[256];
    int n = 0;
    for (double x = left; n < 256 && x <= right + 0.5; x += MAX((right - left) / 254, 0.25)) {
        double in = 0, out = HIGH / 2.0, more = 0;
        for (int i = 0; i < 12; i++) {
            double y = (in + out) / 2, ax, ay, bx, by, d = off_part(a, x, y, &ax, &ay), e = off_part(b, x, y, &bx, &by);
            double k = MAX(melt * (1 - ax * bx - ay * by) / 2, 1e-6), h = MAX(k - fabs(d - e), 0) / k;
            more = h * h * k / 4;
            if (MIN(d, e) - more > 0) out = y; else in = y;
        }
        if (more > 0) edge[n++] = NSMakePoint(x, in); // elsewhere it is the edge of the parts themselves
    }
    for (int i = 0; i < n; i++) (i ? CGPathAddLineToPoint : CGPathMoveToPoint)(to, NULL, edge[i].x, HIGH / 2.0 - edge[i].y);
    for (int i = n - 1; i >= 0; i--) CGPathAddLineToPoint(to, NULL, edge[i].x, HIGH / 2.0 + edge[i].y);
    if (n) CGPathCloseSubpath(to);
}

// One pane of glass in pieces, as SwiftUI's container makes it: each alone would show the shadows of the others and, as small glass
// does, less of what is behind it.
static NSView *bar_glass(int buttons) {
    NSView *pieces = [[NacooGlassHost alloc] initWithFrame:g_bar.bounds];
    for (int i = -1; i < buttons; i++) {
        NSRect r = bar_part(i, buttons);
        [pieces addSubview:mac_glass_view(r, r.size.height / 2)];
    }
    NSView *v = [[NSClassFromString(@"NSGlassEffectContainerView") alloc] initWithFrame:pieces.bounds];
    [v setValue:pieces forKey:@"contentView"];
    [v setValue:@(g_shape.on ? g_shape.melt : 8) forKey:@"spacing"]; // at rest less than twice the gap: only moving ones fuse
    return v ?: pieces;
}

// The model's compactShortcutSelectionTint, black at .40 in light and .55 gray in dark, as SwiftUI's glass shows it (drawn by the system,
// measured over five backdrops): its lightness goes `part` of the way to `light`, its color stays. Neither NSGlassEffectView's own tint does
// that nor a blend with a layer above, which does not reach the glass.
static void tint(NSView *glass, float part, float light) {
    const float r = -part * 0.2126f, g = -part * 0.7152f, b = -part * 0.0722f, k = part * light;
    const float m[20] = {1 + r, g, b, 0, k, r, 1 + g, b, 0, k, r, g, 1 + b, 0, k, 0, 0, 0, 1, 0};
    id f = [NSClassFromString(@"CAFilter") performSelector:@selector(filterWithType:) withObject:@"colorMatrix"];
    [f setValue:[NSValue valueWithBytes:m objCType:"{CAColorMatrix=ffffffffffffffffffff}"] forKey:@"inputColorMatrix"];
    glass.wantsLayer = YES;
    glass.layer.filters = f ? @[ f ] : nil;
}

static struct {
    int had, was;
    CALayer *mask;              // the shapes of the search field and the buttons
    CALayer *scrim, *shapes;    // the scrim and the same shapes in it, see lay_scrim; the last layer of both is the necks between them
    CALayer *ring;              // the chosen button's edge
    NSView *picked;             // a second glass, seen only where the chosen button is: a container draws all it has at once, without the filters of one
} g_beads = {-1, -1};

// At rest each shape is a scrim of its own. Moving ones meet, and two scrims would lie there: then it is one, cut to the shapes, which
// the system blends a little darker (drawn by the system).
static void lay_scrim(BOOL moving) {
    [g_beads.shapes removeFromSuperlayer];
    g_beads.scrim.mask = moving ? g_beads.shapes : nil;
    if (!moving) [g_beads.scrim addSublayer:g_beads.shapes];
    g_beads.scrim.backgroundColor = moving ? mac_scrim() : NULL;
    for (CALayer *l in g_beads.shapes.sublayers)
        if (![l isKindOfClass:CAShapeLayer.class]) l.backgroundColor = moving ? CGColorGetConstantColor(kCGColorWhite) : mac_scrim();
}

static void glass_parts(NSView *container, int buttons) {
    BOOL old = [container isKindOfClass:NacooGlassHost.class]; // before macOS 26: nothing fuses
    NSView *pieces = old ? container : [container valueForKey:@"contentView"];
    if (!old) [container setValue:@(g_shape.on ? g_shape.melt : 8) forKey:@"spacing"];
    for (int i = -1; i < buttons && i + 1 < (int)pieces.subviews.count; i++) {
        NSRect r = bar_part(i, buttons);
        NSView *g = pieces.subviews[i + 1];
        g.frame = r;
        [g setValue:@(r.size.height / 2) forKey:@"cornerRadius"];
    }
}

void mac_compact_shape(float wide, const float *buttons, int32_t n, float melt) {
    g_shape.on = buttons != NULL;
    g_shape.wide = wide;
    g_shape.melt = melt;
    for (int i = 0; buttons && i < n && i < SLOTS; i++) {
        g_shape.middle[i] = buttons[i * 2];
        g_shape.scale[i] = buttons[i * 2 + 1];
    }
    if (!g_bar || g_bar.hidden || g_beads.had < 0) return;
    int had = g_beads.had;
    [CATransaction begin];
    CATransaction.disableActions = YES;
    glass_parts(g_bar.subviews[0].subviews[0], had);
    CGMutablePathRef necks = CGPathCreateMutable();
    for (int i = -1; i < had; i++) {
        NSRect r = bar_part(i, had);
        for (CALayer *l in @[ g_beads.mask.sublayers[i + 1], g_beads.shapes.sublayers[i + 1] ]) {
            l.frame = r;
            l.cornerRadius = r.size.height / 2;
        }
        if (g_shape.on && i >= 0) add_neck(necks, bar_part(i - 1, had), r, melt);
    }
    for (CALayer *all in @[ g_beads.mask, g_beads.shapes ]) ((CAShapeLayer *)all.sublayers.lastObject).path = necks;
    CGPathRelease(necks);
    if (g_shape.on != (g_beads.scrim.mask != nil)) lay_scrim(g_shape.on);
    [CATransaction commit];
    if (!g_shape.on) new_shadow(g_panel); // of the bar at rest
}

void mac_compact(int32_t shown, int32_t buttons, int32_t chosen) {
    static int dark = -1, now[3] = {-1, -1, -1};
    if (!g_panel) return;
    // Told with every frame, and a new shadow has the window server draw the whole window again.
    if (now[0] == shown && now[1] == buttons && now[2] == chosen && (!shown || dark == mac_dark())) return;
    now[0] = shown, now[1] = buttons, now[2] = chosen;
    [CATransaction begin];
    CATransaction.disableActions = YES;
    g_back.hidden = g_scrim.hidden = shown != 0;
    round_off(g_under.layer, shown ? 0 : g_radius);
    round_off(((NSView *)g_panel.contentView).layer, shown ? 0 : g_radius);
    if (!g_bar && shown) {
        g_bar = [[NacooGlassHost alloc] initWithFrame:NSMakeRect(0, 0, g_width, HIGH)];
        g_bar.wantsLayer = YES;
        [g_under addSubview:g_bar];
    }
    g_bar.hidden = !shown;
    if (shown && g_beads.had != buttons) {
        NSView *under = [[NacooGlassHost alloc] initWithFrame:g_bar.bounds];
        under.wantsLayer = YES;
        [under addSubview:bar_glass(buttons)];
        g_bar.subviews = @[ under ];
        // Its shadow would come between the pieces and into the window's.
        g_beads.scrim = [CALayer layer];
        g_beads.scrim.frame = g_bar.bounds;
        g_beads.shapes = [CALayer layer];
        g_beads.mask = [CALayer layer];
        for (int i = -1; i < buttons; i++) {
            NSRect r = bar_part(i, buttons);
            for (CALayer *to in @[ g_beads.mask, g_beads.shapes ]) {
                CALayer *l = [CALayer layer];
                l.frame = r;
                l.cornerRadius = r.size.height / 2;
                if (i < 0) l.cornerCurve = kCACornerCurveContinuous;
                l.backgroundColor = CGColorGetConstantColor(kCGColorWhite);
                [to addSublayer:l];
            }
        }
        for (CALayer *to in @[ g_beads.mask, g_beads.shapes ]) {
            CAShapeLayer *necks = [CAShapeLayer layer];
            necks.fillColor = CGColorGetConstantColor(kCGColorWhite);
            [to addSublayer:necks];
        }
        under.layer.mask = g_beads.mask;
        g_beads.picked = nil;
        NSView *top = [[NacooGlassHost alloc] initWithFrame:g_bar.bounds];
        top.wantsLayer = YES;
        g_beads.ring = [CALayer layer];
        g_beads.ring.borderColor = CGColorCreateSRGB(1, 1, 1, 0.4); // the glass's lit edge, which the tint leaves as it was: drawn by the system
        g_beads.ring.borderWidth = 0.5;
        [top.layer addSublayer:g_beads.scrim];
        [top.layer addSublayer:g_beads.ring];
        [g_bar addSubview:top];
    }
    if (shown && (g_beads.had != buttons || g_beads.was != chosen || dark != mac_dark())) {
        dark = mac_dark();
        g_beads.had = buttons;
        g_beads.was = chosen;
        lay_scrim(g_shape.on);
        for (int i = -1; i < buttons; i++) g_beads.mask.sublayers[i + 1].hidden = g_beads.shapes.sublayers[i + 1].hidden = i >= 0 && i == chosen;
        BOOL any = chosen >= 0 && chosen < buttons;
        if (any && !g_beads.picked) {
            g_beads.picked = [[NacooGlassHost alloc] initWithFrame:NSMakeRect(0, 0, SIDE, SIDE)];
            g_beads.picked.wantsLayer = YES;
            round_off(g_beads.picked.layer, SIDE / 2);
            g_beads.picked.layer.cornerCurve = kCACornerCurveCircular;
            [g_beads.picked addSubview:bar_glass(buttons)];
            // Above the others, whose mask leaves its place empty: below them all of their glass would be darker for it.
            [g_bar addSubview:g_beads.picked positioned:NSWindowAbove relativeTo:g_bar.subviews[0]];
        }
        g_beads.picked.hidden = g_beads.ring.hidden = !any;
        if (any) {
            NSRect r = bar_part(chosen, buttons);
            g_beads.picked.frame = g_beads.ring.frame = r;
            g_beads.ring.cornerRadius = r.size.height / 2;
            g_beads.picked.subviews[0].frameOrigin = NSMakePoint(-r.origin.x, -r.origin.y);
            tint(g_beads.picked, dark ? 0.917 : 0.4, dark ? 0.56 : 0.091);
        }
    }
    [CATransaction commit];
    new_shadow(g_panel);
}

// --- the settings and the guide -------------------------------------------------------------------------------------------

// The engine's window of that name, with the system's three buttons over its picture, and g_under below that.
static NSWindow *titled(const char *title, float w, float h, NSWindowStyleMask more) {
    NSWindow *win = nil;
    for (NSWindow *each in NSApp.windows)
        if ([each.title isEqualToString:@(title)]) win = each;
    if (!win) return nil;
    mac_window_of = g_panel = win;
    g_settings = YES;
    win.styleMask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskFullSizeContentView | more;
    win.titleVisibility = NSWindowTitleHidden;
    win.titlebarAppearsTransparent = YES;
    win.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
    win.toolbar = [[NSToolbar alloc] initWithIdentifier:@"nacoo"]; // puts the three buttons where a unified bar has them
    win.toolbarStyle = NSWindowToolbarStyleUnified;
    win.opaque = NO;
    win.hasShadow = YES;
    win.releasedWhenClosed = NO;
    [win setContentSize:NSMakeSize(w, h)];
    NSView *view = win.contentView, *frame = view.superview;
    view.wantsLayer = frame.wantsLayer = YES;
    g_under = [[NSView alloc] initWithFrame:view.frame];
    g_under.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [frame addSubview:g_under positioned:NSWindowBelow relativeTo:view];
    return win;
}

int32_t mac_window(const char *title, float w, float h, float sidebar) {
    @autoreleasepool {
        NSWindow *win = titled(title, w, h, NSWindowStyleMaskResizable);
        if (!win) return 0;
        win.backgroundColor = NSColor.windowBackgroundColor;
        win.contentMinSize = NSMakeSize(w, h);
        [win center];
        NSView *side = mac_glass_view(NSMakeRect(8, 8, sidebar, win.contentView.frame.size.height - 16), 18);
        side.autoresizingMask = NSViewHeightSizable;
        [g_under addSubview:side];
        [NSApp activateIgnoringOtherApps:YES];
        [win makeKeyAndOrderFront:nil];
        [win makeFirstResponder:win.contentView];
        return 1;
    }
}

void mac_window_name(const char *title) { g_panel.title = @(title); }

int32_t mac_guide(const char *title, float w, float h) {
    @autoreleasepool {
        NSWindow *win = titled(title, w, h, 0);
        if (!win) return 0;
        g_guide = YES;
        // Its quit item would take ⌘Q and end the guide alone, as if it were through.
        NSApp.mainMenu = nil;
        g_width = w;
        g_radius = 26;
        win.backgroundColor = NSColor.clearColor;
        win.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenAuxiliary;
        win.animationBehavior = NSWindowAnimationBehaviorNone;
        g_under.wantsLayer = YES;
        round_off(g_under.layer, g_radius);
        mac_recolor();
        [win setFrameOrigin:place(h).origin];
        return 1;
    }
}

int32_t mac_still(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

float mac_guide_open(int32_t opening, float x, float y, float side) {
    @autoreleasepool {
        [g_panel setFrameOrigin:place(g_panel.frame.size.height).origin];
        [g_panel makeFirstResponder:g_panel.contentView];
        if (!opening || mac_still()) {
            mac_panel_show();
            return 0;
        }
        g_panel.alphaValue = 0;
        return mac_opening(g_panel, CGPointMake(x, y), side);
    }
}

void mac_glass_tint(int32_t slot, uint32_t c) {
    if (slot < 0 || slot >= SLOTS || g_slots[slot].tint == c || ![g_slots[slot].glass respondsToSelector:@selector(setTintColor:)]) return;
    g_slots[slot].tint = c;
    NSColor *tint = c ? [NSColor colorWithSRGBRed:(c >> 16 & 255) / 255.0 green:(c >> 8 & 255) / 255.0 blue:(c & 255) / 255.0 alpha:(c >> 24) / 255.0] : nil;
    [g_slots[slot].glass setValue:tint forKey:@"tintColor"];
}
