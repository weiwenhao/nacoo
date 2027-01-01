// probe.dylib: drives an app from inside and photographs its own windows, so that three programs can be compared
// under the same conditions. Loaded with DYLD_INSERT_LIBRARIES; takes one command a line from the FIFO $PROBE_IN and
// answers in $PROBE_OUT. Needs no screen recording permission: the picture holds this app's windows and the desktop.
//
//   wins | tree [class] | shot file [class] [margin] | only file [class] | front [class]
//   key code [char] [cmd,shift,alt,ctrl] | text string | move x y | click x y | rclick x y | wheel x y dy
//   wheel goes to the view under it, or with PROBE_QUEUE=1 through the queue of events, which cpui-x reads itself
//   mods [cmd,shift,alt,ctrl]   (those keys are held, and nothing else)
//   copy text | copy -f file | copy -i picture   (to the pasteboard $NACOO_BOARD, \n for a line end)
//   burst n ms command…   (the same n times, ms apart)
//   time class x,y,w,h command…   (ms from the command to the first change in that part of the window, or in all of it with
//   "-", once that rests; a window that is not there is looked for where it stood last)
//   born [class]   (ms from the start of the process to the end of the launch, and to that window on the screen)
//   now   (the clock, in seconds)
//   With $PROBE_FIRST that command is given at the end of the launch.
//   look dark|light|auto | back gray 0..255 | back ramp | back off | place x y | size w h | open url | mem | quit
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <libproc.h>
#include <pthread.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>

static FILE *out;
static const char *in_file;
static NSWindow *backdrop;
static NSWindow *target;
static double ready;
static NSMutableDictionary<NSString *, NSNumber *> *born;
static NSMutableDictionary<NSString *, NSValue *> *stood;   // where each kind of window came up last

static void say(NSString *s) { fprintf(out, "%s\n", s.UTF8String); fflush(out); }

static BOOL named(NSWindow *w, NSString *name) {
    return !name.length || [name isEqual:@"-"] || [NSStringFromClass(w.class) containsString:name] || [w.title isEqual:name];
}

// The front window of the app of that class; the largest one when no class is given.
static NSWindow *window(NSString *name) {
    NSWindow *best = nil;
    for (NSWindow *w in NSApp.windows) {
        if (!w.isVisible || w == backdrop || !named(w, name) || w.frame.size.width < 40) continue;
        if (!best || w.frame.size.width * w.frame.size.height > best.frame.size.width * best.frame.size.height) best = w;
    }
    return best;
}

typedef CGImageRef (*list_image)(CGRect, uint32_t, uint32_t, uint32_t);

static void save(CGImageRef img, NSString *file) {
    if (!img) { say(@"no image"); return; }
    size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(0, w, h, 8, w * 4, srgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), img);
    CGImageRef flat = CGBitmapContextCreateImage(c);
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:flat];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
    say([NSString stringWithFormat:@"saved %@ %zux%zu", file, w, h]);
    CGImageRelease(flat); CGContextRelease(c); CGColorSpaceRelease(srgb); CGImageRelease(img);
}

static CGRect top_left(NSRect r) {
    CGFloat h = NSScreen.screens[0].frame.size.height;
    return CGRectMake(r.origin.x, h - r.origin.y - r.size.height, r.size.width, r.size.height);
}

static void layers(CALayer *l, CALayer *root, int depth) {
    if (l.hidden || l.opacity == 0) return;
    CGRect r = [l convertRect:l.bounds toLayer:root];
    CGFloat y = root.geometryFlipped || root.contentsAreFlipped ? r.origin.y : root.bounds.size.height - r.origin.y - r.size.height;
    NSMutableString *s = [NSMutableString stringWithFormat:@"%*s%@ %.2f %.2f %.2f %.2f", depth * 2, "", NSStringFromClass(l.class), r.origin.x, y, r.size.width, r.size.height];
    if (l.cornerRadius) [s appendFormat:@" r%.1f %@", l.cornerRadius, l.cornerCurve];
    if (l.opacity != 1) [s appendFormat:@" o%.2f", l.opacity];
    if (l.contents) [s appendString:@" img"];
    if (l.compositingFilter) [s appendFormat:@" cf=%@", l.compositingFilter];
    if (l.filters.count) [s appendFormat:@" f=%@", [[l.filters valueForKey:@"name"] componentsJoinedByString:@","]];
    if (l.mask) [s appendString:@" mask"];
    if (l.masksToBounds) [s appendString:@" clip"];
    if (l.backgroundColor) { const CGFloat *c = CGColorGetComponents(l.backgroundColor); size_t n = CGColorGetNumberOfComponents(l.backgroundColor); [s appendString:@" bg"]; for (size_t i = 0; i < n; i++) [s appendFormat:@" %.3f", c[i]]; }
    say(s);
    for (CALayer *k in [l.sublayers copy]) layers(k, root, depth + 1);
}

static void mouse(NSWindow *w, NSEventType t, CGFloat x, CGFloat y) {
    NSPoint p = NSMakePoint(x, w.contentView.frame.size.height - y);
    NSEvent *e = [NSEvent mouseEventWithType:t location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:t == NSEventTypeLeftMouseDown];
    [NSApp postEvent:e atStart:NO];
}

// Seconds since the process was started.
static double age(void) {
    struct kinfo_proc p; size_t size = sizeof p; int what[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()}; sysctl(what, 4, &p, &size, 0, 0);
    struct timeval now; gettimeofday(&now, 0);
    return now.tv_sec - p.kp_proc.p_starttime.tv_sec + (now.tv_usec - p.kp_proc.p_starttime.tv_usec) / 1e6;
}

static void run(NSArray<NSString *> *a);

static CFDataRef pixels(CGRect r) {
    static list_image f; if (!f) f = (list_image)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef img = f(r, kCGWindowListOptionOnScreenOnly, 0, kCGWindowImageNominalResolution); if (!img) return NULL;
    CFDataRef d = CGDataProviderCopyData(CGImageGetDataProvider(img)); CGImageRelease(img);
    return d;
}

static double clock_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }

// Not on the main thread, which has the work to do.
static void timed(NSArray<NSString *> *a) {
    __block CGRect r = CGRectNull; NSString *name = a[1];
    dispatch_sync(dispatch_get_main_queue(), ^{
        NSWindow *w = window(name);
        if (w) r = top_left(w.frame); else for (NSString *k in stood) if ([k containsString:name]) r = NSRectToCGRect(stood[k].rectValue);
    });
    if (CGRectIsNull(r)) { say(@"no window"); return; }
    NSArray<NSString *> *part = [a[2] componentsSeparatedByString:@","];
    if (part.count == 4) r = CGRectMake(r.origin.x + part[0].doubleValue, r.origin.y + part[1].doubleValue, part[2].doubleValue, part[3].doubleValue);
    NSArray *what = [a subarrayWithRange:NSMakeRange(3, a.count - 3)];
    CFDataRef last = pixels(r); if (!last) { say(@"no image"); return; }
    // From a picture that rests, a caret that fades among it, and at any moment of the display's step: asked for at the same one each time,
    // a program would be up to a step better or worse than it is.
    for (int i = 0; i < 40; i++) {
        usleep(50000);
        CFDataRef d = pixels(r); if (!d) break;
        BOOL rests = CFEqual(d, last); CFRelease(last); last = d;
        if (rests) break;
    }
    usleep(arc4random_uniform(16667));
    double from = clock_ms(), first = -1;
    dispatch_async(dispatch_get_main_queue(), ^{ @autoreleasepool { run(what); } });
    while (first < 0 && clock_ms() < from + 1500) {
        CFDataRef d = pixels(r); if (!d) break;
        if (!CFEqual(d, last)) first = clock_ms();
        CFRelease(last); last = d; usleep(500);
    }
    CFRelease(last);
    say(first < 0 ? @"time none" : [NSString stringWithFormat:@"time %.1f", first - from]);
}

static void run(NSArray<NSString *> *a) {
    NSString *c = a[0];
    NSString *(^arg)(NSUInteger) = ^NSString *(NSUInteger i) { return i < a.count ? a[i] : @""; };
    if ([c isEqual:@"wins"]) {
        for (NSWindow *w in NSApp.windows) say([NSString stringWithFormat:@"%@ '%@' %@ level %ld visible %d key %d opaque %d shadow %d n%ld", NSStringFromClass(w.class), w.title, NSStringFromRect(w.frame), w.level, w.isVisible, w.isKeyWindow, w.opaque, w.hasShadow, w.windowNumber]);
    } else if ([c isEqual:@"tree"]) {
        NSWindow *w = window(arg(1)); CALayer *l = w.contentView.superview.layer ?: w.contentView.layer; if (l) layers(l, l, 0); else say(@"no layer");
    } else if ([c isEqual:@"shot"] || [c isEqual:@"only"]) {
        NSWindow *w = window(arg(2)); if (!w) { say(@"no window"); return; }
        list_image f = (list_image)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
        CGFloat m = arg(3).length ? arg(3).doubleValue : 0;
        CGRect r = CGRectInset(top_left(w.frame), -m, -m);
        if ([c isEqual:@"only"]) save(f(r, kCGWindowListOptionIncludingWindow, (uint32_t)w.windowNumber, kCGWindowImageBestResolution), arg(1));
        else save(f(r, kCGWindowListOptionOnScreenOnly, 0, kCGWindowImageBestResolution), arg(1));
    } else if ([c isEqual:@"front"]) { [window(arg(1)) makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
    } else if ([c isEqual:@"key"] || [c isEqual:@"mods"]) {
        static NSDictionary *mods; mods = @{@"cmd": @(NSEventModifierFlagCommand), @"shift": @(NSEventModifierFlagShift), @"alt": @(NSEventModifierFlagOption), @"ctrl": @(NSEventModifierFlagControl), @"fn": @(NSEventModifierFlagFunction | NSEventModifierFlagNumericPad)};
        NSUInteger m = 0; for (NSString *x in [arg([c isEqual:@"key"] ? 3 : 1) componentsSeparatedByString:@","]) m |= [mods[x] unsignedIntegerValue];
        if ([c isEqual:@"mods"]) {
            [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:m timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:(NSApp.keyWindow ?: window(@"")).windowNumber context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:58] atStart:NO];
            return;
        }
        int code = arg(1).intValue; unichar ch = 0;
        switch (code) { case 125: ch = NSDownArrowFunctionKey; break; case 126: ch = NSUpArrowFunctionKey; break; case 123: ch = NSLeftArrowFunctionKey; break; case 124: ch = NSRightArrowFunctionKey; break; case 53: ch = 27; break; case 36: ch = 13; break; case 48: ch = 9; break; case 51: ch = 127; break; case 49: ch = 32; break; default: ch = arg(2).length ? [arg(2) characterAtIndex:0] : 0; }
        if (code >= 123 && code <= 126) m |= NSEventModifierFlagFunction | NSEventModifierFlagNumericPad;
        NSString *s = [NSString stringWithCharacters:&ch length:1]; NSInteger n = (NSApp.keyWindow ?: window(@"")).windowNumber;
        for (int up = 0; up < 2; up++) [NSApp postEvent:[NSEvent keyEventWithType:up ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint modifierFlags:m timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:n context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:code] atStart:NO];
    } else if ([c isEqual:@"text"]) {
        NSString *s = [[a subarrayWithRange:NSMakeRange(1, a.count - 1)] componentsJoinedByString:@" "]; NSResponder *r = NSApp.keyWindow.firstResponder;
        if ([r conformsToProtocol:@protocol(NSTextInputClient)]) [(id<NSTextInputClient>)r insertText:s replacementRange:NSMakeRange(NSNotFound, 0)]; else say([NSString stringWithFormat:@"no text client: %@", r]);
    } else if ([c isEqual:@"move"]) { NSWindow *w = window(arg(3)); NSPoint p = NSMakePoint(w.frame.origin.x + arg(1).doubleValue, NSScreen.screens[0].frame.size.height - NSMaxY(w.frame) + arg(2).doubleValue); CGWarpMouseCursorPosition(CGPointMake(p.x, p.y)); mouse(w, NSEventTypeMouseMoved, arg(1).doubleValue, arg(2).doubleValue);
    } else if ([c isEqual:@"click"]) { NSWindow *w = window(arg(3)); mouse(w, NSEventTypeLeftMouseDown, arg(1).doubleValue, arg(2).doubleValue); mouse(w, NSEventTypeLeftMouseUp, arg(1).doubleValue, arg(2).doubleValue);
    } else if ([c isEqual:@"rclick"]) { NSWindow *w = window(arg(3)); mouse(w, NSEventTypeRightMouseDown, arg(1).doubleValue, arg(2).doubleValue); mouse(w, NSEventTypeRightMouseUp, arg(1).doubleValue, arg(2).doubleValue);
    } else if ([c isEqual:@"wheel"]) { CGEventRef e = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, arg(3).intValue); NSWindow *w = window(@""); for (int k = 91; k < 93; k++) CGEventSetIntegerValueField(e, (CGEventField)k, w.windowNumber); CGEventSetLocation(e, CGPointMake(w.frame.origin.x + arg(1).doubleValue, NSScreen.screens[0].frame.size.height - NSMaxY(w.frame) + arg(2).doubleValue)); NSEvent *n = [NSEvent eventWithCGEvent:e]; NSView *v = [w.contentView hitTest:[w.contentView.superview convertPoint:[w convertPointFromScreen:NSMakePoint(w.frame.origin.x + arg(1).doubleValue, NSMaxY(w.frame) - arg(2).doubleValue)] fromView:nil]] ?: w.contentView; if (getenv("PROBE_QUEUE")) [NSApp postEvent:n atStart:NO]; else [v scrollWheel:n]; CFRelease(e);
    } else if ([c isEqual:@"look"]) { NSApp.appearance = [arg(1) isEqual:@"auto"] ? nil : [NSAppearance appearanceNamed:[arg(1) isEqual:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    } else if ([c isEqual:@"back"]) {
        if (!backdrop) { backdrop = [[NSWindow alloc] initWithContentRect:NSScreen.screens[0].frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; backdrop.releasedWhenClosed = NO; backdrop.level = NSNormalWindowLevel - 1; backdrop.ignoresMouseEvents = YES; }
        NSView *v = [[NSView alloc] initWithFrame:backdrop.frame]; v.wantsLayer = YES;
        if ([arg(1) isEqual:@"gray"]) v.layer.backgroundColor = [NSColor colorWithSRGBRed:arg(2).doubleValue / 255 green:arg(2).doubleValue / 255 blue:arg(2).doubleValue / 255 alpha:1].CGColor;
        else { CAGradientLayer *g = [CAGradientLayer layer]; g.frame = v.bounds; g.startPoint = CGPointMake(0.25, 0.7); g.endPoint = CGPointMake(0.75, 0.3); g.colors = @[(id)[NSColor colorWithSRGBRed:0.1 green:0.2 blue:0.6 alpha:1].CGColor, (id)[NSColor colorWithSRGBRed:0.9 green:0.5 blue:0.3 alpha:1].CGColor, (id)[NSColor colorWithSRGBRed:0.95 green:0.95 blue:0.9 alpha:1].CGColor]; [v.layer addSublayer:g]; }
        backdrop.contentView = v; if ([arg(1) isEqual:@"off"]) [backdrop orderOut:nil]; else [backdrop orderFrontRegardless];
    } else if ([c isEqual:@"place"]) { NSWindow *w = window(arg(3)); [w setFrameTopLeftPoint:NSMakePoint(arg(1).doubleValue, NSScreen.screens[0].frame.size.height - arg(2).doubleValue)];
    } else if ([c isEqual:@"copy"]) { const char *own = getenv("NACOO_BOARD"); if (!own) { say(@"set NACOO_BOARD"); return; }
        NSPasteboard *pb = [NSPasteboard pasteboardWithName:@(own)]; [pb clearContents];
        if ([arg(1) isEqual:@"-f"]) [pb writeObjects:@[ [NSURL fileURLWithPath:arg(2)] ]]; else if ([arg(1) isEqual:@"-i"]) [pb writeObjects:@[ [[NSImage alloc] initWithContentsOfFile:arg(2)] ]];
        else [pb setString:[[[a subarrayWithRange:NSMakeRange(1, a.count - 1)] componentsJoinedByString:@" "] stringByReplacingOccurrencesOfString:@"\\n" withString:@"\n"] forType:NSPasteboardTypeString];
    } else if ([c isEqual:@"size"]) { NSWindow *w = window(arg(3)); NSRect f = w.frame; [w setFrame:NSMakeRect(f.origin.x, NSMaxY(w.screen.visibleFrame) - arg(2).doubleValue, arg(1).doubleValue, arg(2).doubleValue) display:YES];
    } else if ([c isEqual:@"open"] && ![NSApp.delegate respondsToSelector:@selector(application:openURLs:)]) {
        NSAppleEventDescriptor *e = [NSAppleEventDescriptor appleEventWithEventClass:kInternetEventClass eventID:kAEGetURL targetDescriptor:[NSAppleEventDescriptor currentProcessDescriptor] returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
        [e setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:arg(1)] forKeyword:keyDirectObject];
        AppleEvent r = {typeNull, 0}; [NSAppleEventManager.sharedAppleEventManager dispatchRawAppleEvent:e.aeDesc withRawReply:&r handlerRefCon:(void *)1];
    } else if ([c isEqual:@"open"]) { [NSApp.delegate application:NSApp openURLs:@[[NSURL URLWithString:arg(1)]]];
    } else if ([c isEqual:@"reopen"]) { [NSApp.delegate applicationShouldHandleReopen:NSApp hasVisibleWindows:NO];
    } else if ([c isEqual:@"mem"]) { struct rusage_info_v4 r; proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&r); say([NSString stringWithFormat:@"footprint %.1f MB, peak %.1f, cpu %.1f ms", r.ri_phys_footprint / 1048576.0, r.ri_lifetime_max_phys_footprint / 1048576.0, (r.ri_user_time + r.ri_system_time) * 125.0 / 3 / 1e6]);
    } else if ([c isEqual:@"born"]) { double t = 0; for (NSString *k in born) if (!arg(1).length || [k containsString:arg(1)]) t = t ? MIN(t, born[k].doubleValue) : born[k].doubleValue;
        struct timeval now; gettimeofday(&now, 0);
        say([NSString stringWithFormat:@"ready %.1f ms, born %.1f ms, started %.4f", ready * 1000, t * 1000, now.tv_sec + now.tv_usec / 1e6 - age()]);
    } else if ([c isEqual:@"now"]) { struct timeval now; gettimeofday(&now, 0); say([NSString stringWithFormat:@"now %.4f", now.tv_sec + now.tv_usec / 1e6]); }
    else if ([c isEqual:@"quit"]) _exit(0);
    else say([NSString stringWithFormat:@"unknown %@", c]);
}

// film <folder> <ms> <x> <y> <w> <h> [gap]: that place of the screen, each time it looks different and `gap` ms have passed, beside the
// program's own work. The first name of a picture is its number, the second when it was taken, in 0.1 ms.
static void film(NSArray *a) {
    list_image f = (list_image)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGRect r = CGRectMake([a[3] doubleValue], [a[4] doubleValue], [a[5] doubleValue], [a[6] doubleValue]);
    NSMutableArray *all = [NSMutableArray new], *when = [NSMutableArray new];
    double from = CACurrentMediaTime(), now = from; NSData *last = nil;
    while ((now = CACurrentMediaTime()) - from < [a[2] doubleValue] / 1000) {
        CGImageRef i = f(r, kCGWindowListOptionOnScreenOnly, 0, kCGWindowImageBestResolution);
        if (!i) continue;
        // Only what is new.
        NSData *px = CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(i)));
        if ([px isEqual:last]) { CGImageRelease(i); usleep(500); continue; }
        last = px;
        if (a.count > 7) usleep([a[7] intValue] * 1000);
        [all addObject:CFBridgingRelease(i)]; [when addObject:@(now - from)];
    }
    for (NSUInteger n = 0; n < all.count; n++) save(CGImageRetain((__bridge CGImageRef)all[n]), [NSString stringWithFormat:@"%@/%03lu-%05.0f.png", a[1], n, [when[n] doubleValue] * 10000]);
}

static void *serve(void *x) {
    char line[4096];
    for (;;) {
        FILE *in = fopen(in_file, "r"); if (!in) return 0;
        while (fgets(line, sizeof line, in)) {
            @autoreleasepool {
                NSString *s = [@(line) stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]; if (!s.length) continue;
                NSArray *a = [s componentsSeparatedByString:@" "];
                if ([a[0] isEqual:@"wait"]) { usleep([a[1] intValue] * 1000); continue; }
                if ([a[0] isEqual:@"time"]) { timed(a); continue; }
                if ([a[0] isEqual:@"film"]) { film(a); continue; }
                if ([a[0] isEqual:@"burst"]) {
                    NSArray *what = [a subarrayWithRange:NSMakeRange(3, a.count - 3)];
                    for (int i = [a[1] intValue]; i > 0; i--) {
                        dispatch_sync(dispatch_get_main_queue(), ^{ run(what); });
                        usleep([a[2] intValue] * 1000);
                    }
                    continue;
                }
                dispatch_sync(dispatch_get_main_queue(), ^{ @try { run(a); } @catch (NSException *e) { say(e.description); } });
                usleep(20000);
            }
        }
        fclose(in); say(@"done");
    }
}

@implementation NSPasteboard (Probe)
+ (NSPasteboard *)probe_board { return [NSPasteboard pasteboardWithName:@(getenv("NACOO_BOARD"))]; }
@end

__attribute__((constructor)) static void start(void) {
    if (!getenv("PROBE_IN") || !getenv("PROBE_OUT")) return;
    // Started from a shell nacoo throws that shell's variables away, and with them those of the tests. $PROBE_SHELL lets it.
    if (!getenv("PROBE_SHELL")) unsetenv("SHLVL");
    static char first[256]; snprintf(first, sizeof first, "%s", getenv("PROBE_FIRST") ?: "");
    // Programs it starts are left alone, but for the settings, which are the same program again, and nacoo's guide: they get a
    // pipe of their own, with ".s" and ".w" at the end.
    // With $NACOO_BOARD the program sees that pasteboard instead of the user's.
    if (getenv("NACOO_BOARD")) method_exchangeImplementations(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)), class_getClassMethod(NSPasteboard.class, @selector(probe_board)));
    static char in_path[1024], out_path[1024]; NSArray *given = NSProcessInfo.processInfo.arguments;
    const char *own = [given containsObject:@"--role=settings"] || [given containsObject:@"--settings"] ? ".s" : [given containsObject:@"--welcome"] ? ".w" : "";
    if (getenv("PROBE_OF") && !*own) return;
    snprintf(in_path, sizeof in_path, "%s%s", getenv("PROBE_IN"), own); snprintf(out_path, sizeof out_path, "%s%s", getenv("PROBE_OUT"), own);
    if (!*own) setenv("PROBE_OF", "1", 1);
    in_file = in_path; out = fopen(out_path, "a"); mkfifo(in_path, 0600);
    [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidChangeOcclusionStateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        NSWindow *w = n.object;
        if (w == backdrop || w.frame.size.width < 100 || !(w.occlusionState & NSWindowOcclusionStateVisible)) return;
        NSString *k = NSStringFromClass(w.class); if (!born) { born = [NSMutableDictionary new]; stood = [NSMutableDictionary new]; }
        stood[k] = [NSValue valueWithRect:NSRectFromCGRect(top_left(w.frame))];
        if (!born[k]) born[k] = @(age());
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        // Behind what the program itself does when it hears of it.
        dispatch_async(dispatch_get_main_queue(), ^{ ready = age(); if (!*own && first[0]) run([@(first) componentsSeparatedByString:@" "]); });
    }];
    pthread_t t; pthread_create(&t, 0, serve, 0);
}
