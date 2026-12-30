// floats.m: the windows beside the launcher: dialogs, messages, the system's menus and its window to choose files
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "mac.h"
#import "mac_in.h"

@interface NacooFloat : NSPanel
@property int dialog;
@end

@interface NacooFloatView : NSView
@end

static struct { NacooFloat *panel; NSView *glass, *scrim; CALayer *picture; int leaving; } g_floats[3];
static NSScrollView *g_field;

static BOOL composing(NSWindow *w) {
    NSResponder *r = w.firstResponder;
    return [r isKindOfClass:NSTextView.class] && ((NSTextView *)r).hasMarkedText;
}

@implementation NacooFloat
- (BOOL)canBecomeKeyWindow { return self.dialog; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)resignKeyWindow {
    [super resignKeyWindow];
    if (self.dialog && !g_floats[MAC_DIALOG].leaving) mac_post(MAC_PRESS, 0, nil);
}
- (void)sendEvent:(NSEvent *)e {
    if (e.type != NSEventTypeKeyDown || !self.dialog) return [super sendEvent:e];
    BOOL typing = [self.firstResponder isKindOfClass:NSTextView.class], command = (e.modifierFlags & NSEventModifierFlagCommand) != 0;
    switch (e.keyCode) {
        case kVK_Escape: return mac_post(MAC_PRESS, 0, nil);
        case kVK_Return: case kVK_ANSI_KeypadEnter:
            if (typing && (composing(self) || !command)) break;
            return mac_post(MAC_PRESS, 1, nil);
        case kVK_Tab: return mac_post(MAC_PRESS, e.modifierFlags & NSEventModifierFlagShift ? 3 : 2, nil);
        case kVK_LeftArrow: case kVK_DownArrow: if (typing) break; return mac_post(MAC_PRESS, 4, nil);
        case kVK_RightArrow: case kVK_UpArrow: if (typing) break; return mac_post(MAC_PRESS, 5, nil);
    }
    if (typing) [super sendEvent:e];
}
@end

@implementation NacooFloatView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)updateTrackingAreas {
    for (NSTrackingArea *t in self.trackingAreas) [self removeTrackingArea:t];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                         owner:self userInfo:nil]];
}
- (void)tell:(int)what at:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    mac_post(MAC_POINT, what, [NSString stringWithFormat:@"%g %g", p.x, p.y]);
}
- (void)mouseMoved:(NSEvent *)e { [self tell:0 at:e]; }
- (void)mouseDown:(NSEvent *)e { [self tell:1 at:e]; }
- (void)mouseDragged:(NSEvent *)e { [self tell:2 at:e]; }
- (void)mouseUp:(NSEvent *)e { [self tell:3 at:e]; }
- (void)mouseExited:(NSEvent *)e { [self tell:4 at:e]; }
@end

static void place_float(int which, NSSize s) {
    NSScreen *screen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    for (NSScreen *each in NSScreen.screens)
        if (NSMouseInRect(NSEvent.mouseLocation, each.frame, NO)) screen = each;
    NSRect v = screen.visibleFrame;
    CGFloat y = which == MAC_DIALOG ? NSMidY(v) - s.height / 2 + v.size.height * 0.08 : NSMinY(v) + (which == MAC_NOTE ? 48 : v.size.height * 0.12);
    [g_floats[which].panel setFrame:NSMakeRect(NSMidX(v) - s.width / 2, y, s.width, s.height) display:YES];
}

static void fade(NSWindow *w, CGFloat to, CGFloat seconds, CAMediaTimingFunctionName how, void (^then)(void)) {
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = mac_moves ? seconds : 0;
        c.timingFunction = [CAMediaTimingFunction functionWithName:how];
        w.animator.alphaValue = to;
    } completionHandler:^{
        if (then) then();
        else [w invalidateShadow];
    }];
}

void mac_floats_motion(void) { mac_follow_motion(g_floats[MAC_DIALOG].panel); }

void mac_float(int32_t which, int32_t shown, float w, float h, float radius) {
    if (which < 0 || which > 2) return;
    @autoreleasepool {
        NacooFloat *p = g_floats[which].panel;
        if (!shown) {
            if (!p.isVisible || g_floats[which].leaving) return;
            BOOL key = p.isKeyWindow;
            if (which == MAC_DIALOG) {
                g_floats[which].leaving = 1; // not an Esc: the next dialog may be up when the program reads that
                [p orderOut:nil];            // AppKit's animation, see mac_follow_motion
            } else {
                g_floats[which].leaving = 1;
                fade(p, 0, 0.12, kCAMediaTimingFunctionEaseIn, ^{
                    if (!g_floats[which].leaving) return;
                    g_floats[which].leaving = 0;
                    [p orderOut:nil];
                });
            }
            // The keyboard goes back at once, not when the picture is gone.
            if (key) {
                if (mac_panel_visible()) [mac_window_of makeKeyWindow];
                else [p resignKeyWindow];
            }
            if (which == MAC_DIALOG) g_floats[which].leaving = 0;
            return;
        }
        NSRect r = NSMakeRect(0, 0, w, h);
        if (!p) {
            p = [[NacooFloat alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel | (which == MAC_DIALOG ? NSWindowStyleMaskFullSizeContentView : 0)
                                                backing:NSBackingStoreBuffered defer:NO];
            p.dialog = which == MAC_DIALOG;
            p.floatingPanel = YES;
            p.hidesOnDeactivate = NO;
            p.opaque = NO;
            p.backgroundColor = NSColor.clearColor;
            p.hasShadow = YES;
            p.level = NSModalPanelWindowLevel + (which == MAC_DIALOG ? 2 : 1);
            if (which == MAC_DIALOG) mac_follow_motion(p);
            else p.animationBehavior = NSWindowAnimationBehaviorNone;
            p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
            p.releasedWhenClosed = NO;
            NSView *view = [[NacooFloatView alloc] initWithFrame:r];
            view.wantsLayer = YES;
            NSView *glass = mac_glass_view(r, which == MAC_DIALOG ? radius : 0), *scrim = [[NSView alloc] initWithFrame:r];
            scrim.wantsLayer = YES;
            CALayer *l = [CALayer layer];
            l.contentsScale = 2;
            NSView *top = [[NSView alloc] initWithFrame:r];
            top.wantsLayer = YES;
            [top.layer addSublayer:l];
            for (NSView *v in @[ glass, scrim, top ]) {
                v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
                [view addSubview:v];
            }
            p.contentView = view;
            g_floats[which].panel = p;
            g_floats[which].glass = glass;
            g_floats[which].scrim = scrim;
            g_floats[which].picture = l;
        }
        [CATransaction begin];
        CATransaction.disableActions = YES;
        if (which == MAC_DIALOG) [g_floats[which].glass setValue:@(radius) forKey:@"cornerRadius"];
        CALayer *l = p.contentView.layer;
        l.cornerRadius = radius;
        l.cornerCurve = kCACornerCurveContinuous;
        l.masksToBounds = YES;
        g_floats[which].scrim.layer.backgroundColor = mac_scrim();
        g_floats[which].picture.frame = r;
        [CATransaction commit];
        BOOL up = p.isVisible && !g_floats[which].leaving;
        g_floats[which].leaving = 0;
        p.ignoresMouseEvents = which != MAC_DIALOG;
        if (!up || p.frame.size.width != w || p.frame.size.height != h) place_float(which, r.size);
        if (!up) {
            BOOL back = p.isVisible; // on its way out: it comes back at once
            if (which == MAC_DIALOG) [p makeKeyAndOrderFront:nil];
            else if (!back) p.alphaValue = 0;
            [p orderFrontRegardless];
            if (which != MAC_DIALOG) fade(p, 1, back ? 0 : 0.18, kCAMediaTimingFunctionEaseOut, nil);
            if (which == MAC_LEVEL && !back && mac_moves) {
                // It grows into its place as it fades in.
                CATransform3D small = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(w / 2, h / 2, 0), 0.94, 0.94, 1), -w / 2, -h / 2, 0);
                CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"transform"];
                grow.fromValue = [NSValue valueWithCATransform3D:small];
                grow.duration = 0.18;
                grow.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
                [l addAnimation:grow forKey:@"grow"];
            }
        }
        [p invalidateShadow];
    }
}

void mac_float_pixels(int32_t which, const uint32_t *px, int32_t w, int32_t h) {
    if (which < 0 || which > 2 || !g_floats[which].picture) return;
    mac_layer_pixels(g_floats[which].picture, px, w, h);
}

void mac_field(const char *text, float x, float y, float w, float h, float size) {
    NacooFloat *p = g_floats[MAC_DIALOG].panel;
    if (!text) {
        [g_field removeFromSuperview];
        g_field = nil;
        return;
    }
    if (!p) return;
    [g_field removeFromSuperview];
    g_field = [[NSScrollView alloc] initWithFrame:NSMakeRect(x, y, w, h)];
    g_field.drawsBackground = NO;
    g_field.hasVerticalScroller = YES;
    g_field.autohidesScrollers = YES;
    g_field.scrollerStyle = NSScrollerStyleOverlay;
    NSTextView *t = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
    t.drawsBackground = NO;
    t.richText = NO;
    t.allowsUndo = YES;
    t.font = [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
    // Theme.Colors.textPrimary, Color.primary: as an NSColor it is black or white with nothing of what is behind it.
    t.textColor = t.insertionPointColor = [NSColor colorWithName:nil dynamicProvider:^(NSAppearance *look) {
        return [[look bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]] isEqual:NSAppearanceNameDarkAqua] ? NSColor.whiteColor : NSColor.blackColor;
    }];
    t.textContainerInset = NSMakeSize(12, 8); // Spacing.xl, Spacing.md
    t.textContainer.lineFragmentPadding = 0;
    t.automaticQuoteSubstitutionEnabled = t.automaticDashSubstitutionEnabled = t.automaticTextReplacementEnabled = t.automaticSpellingCorrectionEnabled = NO;
    t.autoresizingMask = NSViewWidthSizable;
    t.verticallyResizable = YES;
    t.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    t.string = @(text);
    g_field.documentView = t;
    [p.contentView addSubview:g_field];
    [p makeFirstResponder:t];
    [t setSelectedRange:NSMakeRange(t.string.length, 0)];
}

char *mac_field_text(void) { return mac_give(((NSTextView *)g_field.documentView).string ?: @""); }

// --- the system's own -----------------------------------------------------------------------------------------------------

@interface NacooMenu : NSObject
@property NSInteger chosen;
@property(strong) NSArray<NSString *> *links;
@end
@implementation NacooMenu
- (void)pick:(NSMenuItem *)i { self.chosen = i.tag; }
- (void)go:(NSMenuItem *)i { mac_post(MAC_OPEN, 0, self.links[i.tag]); }
@end

int32_t mac_popup(const char *items, int32_t chosen, float x, float y) {
    @autoreleasepool {
        NSView *v = NSApp.keyWindow.contentView;
        if (!v) return -1;
        NacooMenu *target = [NacooMenu new];
        target.chosen = -1;
        NSMenu *m = [NSMenu new];
        NSMenuItem *at = nil;
        NSInteger n = 0;
        for (NSString *s in [@(items) componentsSeparatedByString:@"\n"]) {
            if (!s.length) continue;
            if ([s isEqualToString:@"-"]) [m addItem:NSMenuItem.separatorItem];
            else {
                NSMenuItem *i = [m addItemWithTitle:s action:@selector(pick:) keyEquivalent:@""];
                i.target = target;
                i.tag = n;
                if (n == chosen) { i.state = NSControlStateValueOn; at = i; }
            }
            n++;
        }
        [m popUpMenuPositioningItem:at atLocation:NSMakePoint(x, v.flipped ? y : v.bounds.size.height - y) inView:v];
        return (int32_t)target.chosen;
    }
}

char *mac_choose(int32_t kind) {
    @autoreleasepool {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.canChooseDirectories = kind == 1;
        p.canChooseFiles = kind != 1;
        p.allowsMultipleSelection = kind == 1;
        if (kind == 0) {
            p.allowedContentTypes = @[ UTTypeApplication ];
            p.directoryURL = [NSURL fileURLWithPath:@"/Applications"];
        }
        if ([p runModal] != NSModalResponseOK) return mac_give(@"");
        return mac_give([[p.URLs valueForKey:@"path"] componentsJoinedByString:@"\n"]);
    }
}

void mac_menu_bar(const char *items) {
    static NSStatusItem *item;
    static NacooMenu *target;
    @autoreleasepool {
        if (!items) {
            if (item) [NSStatusBar.systemStatusBar removeStatusItem:item];
            item = nil;
            return;
        }
        if (!item) {
            item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
            item.button.image = mac_mark("logo");
            item.button.image.template = YES;
            item.button.image.accessibilityDescription = @"Nacoo";
            target = [NacooMenu new];
        }
        NSMenu *m = [NSMenu new];
        NSMutableArray *links = [NSMutableArray array];
        for (NSString *s in [@(items) componentsSeparatedByString:@"\n"]) {
            if (!s.length) continue;
            NSArray<NSString *> *p = [s componentsSeparatedByString:@"\t"];
            if (p.count < 3) { [m addItem:NSMenuItem.separatorItem]; continue; }
            NSMenuItem *i = [m addItemWithTitle:p[0] action:@selector(go:) keyEquivalent:p[1]];
            i.target = target;
            i.tag = (NSInteger)links.count;
            [links addObject:p[2]];
        }
        target.links = links;
        item.menu = m;
    }
}
