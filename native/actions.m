// actions.m: what the list of system actions does
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreAudio/CoreAudio.h>
#import <IOKit/hidsystem/ev_keymap.h>
#import <dlfcn.h>
#import "mac.h"
#import "mac_in.h"

// Ends an action badly: a line of the interface's words, then what goes in it.
@interface NacooFailure : NSException
@end
@implementation NacooFailure
@end

static void fail(NSString *words, NSString *with) {
    @throw [[NacooFailure alloc] initWithName:@"nacoo" reason:with ? [NSString stringWithFormat:@"%@\t%@", words, with] : words userInfo:nil];
}

static void run(NSString *tool, NSArray *args, BOOL strict) {
    NSTask *t = [NSTask new];
    t.executableURL = [NSURL fileURLWithPath:tool];
    t.arguments = args;
    NSPipe *err = [NSPipe pipe];
    t.standardInput = NSFileHandle.fileHandleWithNullDevice;
    t.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    t.standardError = err;
    NSError *e = nil;
    if (![t launchAndReturnError:&e]) fail(@"%@", e.localizedDescription);
    NSData *d = [err.fileHandleForReading readDataToEndOfFile];
    [t waitUntilExit];
    if (!strict || !t.terminationStatus) return;
    NSString *s = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    fail(@"%@", s.length ? s : [NSString stringWithFormat:@"%@: %d", tool.lastPathComponent, t.terminationStatus]);
}

static NSAppleEventDescriptor *script(NSString *source) {
    NSDictionary *e = nil;
    NSAppleEventDescriptor *r = [[[NSAppleScript alloc] initWithSource:source] executeAndReturnError:&e];
    if (r && !e) return r;
    if ([e[NSAppleScriptErrorNumber] intValue] == -1743) fail(@"Allow nacoo to control the requested app in Automation settings, then try again.", nil);
    fail(@"%@", e[NSAppleScriptErrorMessage] ?: @"?");
    return nil;
}

static BOOL flip(NSString *domain, NSString *key) {
    BOOL want = !CFPreferencesGetAppBooleanValue((__bridge CFStringRef)key, (__bridge CFStringRef)domain, 0);
    run(@"/usr/bin/defaults", @[ @"write", domain, key, @"-bool", want ? @"true" : @"false" ], YES);
    CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
    if (CFPreferencesGetAppBooleanValue((__bridge CFStringRef)key, (__bridge CFStringRef)domain, 0) != want) fail(@"macOS did not save the requested setting.", nil);
    return want;
}

// --- sound -----------------------------------------------------------------------------------------------------------------

static AudioObjectPropertyAddress at(AudioObjectPropertySelector s, AudioObjectPropertyScope scope, UInt32 element) {
    return (AudioObjectPropertyAddress){s, scope, element};
}

static AudioDeviceID device(BOOL input) {
    AudioObjectPropertyAddress a = at(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, 0);
    AudioDeviceID d = kAudioObjectUnknown;
    UInt32 n = sizeof d;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, 0, &n, &d) || d == kAudioObjectUnknown)
        fail(input ? @"No audio input device is available." : @"No audio output device is available.", nil);
    return d;
}

// The device's volume controls: one for all, or one for each of two channels.
static int controls(AudioDeviceID d, UInt32 *out) {
    AudioObjectPropertyAddress a = at(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, 0);
    if (AudioObjectHasProperty(d, &a)) return out[0] = 0, 1;
    UInt32 ch[2] = {1, 2}, size = sizeof ch;
    AudioObjectPropertyAddress s = at(kAudioDevicePropertyPreferredChannelsForStereo, kAudioDevicePropertyScopeOutput, 0);
    if (AudioObjectGetPropertyData(d, &s, 0, 0, &size, ch)) ch[0] = 1, ch[1] = 2;
    int n = 0;
    for (int i = 0; i < 2; i++) {
        a.mElement = ch[i];
        if (AudioObjectHasProperty(d, &a)) out[n++] = ch[i];
    }
    return n;
}

static float volume(AudioDeviceID d) {
    UInt32 c[2];
    int n = controls(d, c);
    if (!n) fail(@"The current audio output does not support software volume.", nil);
    float sum = 0;
    for (int i = 0; i < n; i++) {
        AudioObjectPropertyAddress a = at(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, c[i]);
        Float32 v = 0;
        UInt32 size = sizeof v;
        AudioObjectGetPropertyData(d, &a, 0, 0, &size, &v);
        sum += v;
    }
    return sum / n;
}

static int muted(AudioDeviceID d, AudioObjectPropertyScope scope) { // -1: it cannot be
    AudioObjectPropertyAddress a = at(kAudioDevicePropertyMute, scope, 0);
    UInt32 v = 0, size = sizeof v;
    if (!AudioObjectHasProperty(d, &a) || AudioObjectGetPropertyData(d, &a, 0, 0, &size, &v)) return -1;
    return v != 0;
}

static OSStatus mute(AudioDeviceID d, AudioObjectPropertyScope scope, UInt32 v) {
    AudioObjectPropertyAddress a = at(kAudioDevicePropertyMute, scope, 0);
    return AudioObjectSetPropertyData(d, &a, 0, 0, sizeof v, &v);
}

static void set_volume(float v) {
    AudioDeviceID d = device(NO);
    UInt32 c[2];
    int n = controls(d, c);
    if (!n) fail(@"The current audio output does not support software volume.", nil);
    Float32 to = v < 0 ? 0 : v > 1 ? 1 : v;
    for (int i = 0; i < n; i++) {
        AudioObjectPropertyAddress a = at(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, c[i]);
        Boolean can = 0;
        if (AudioObjectIsPropertySettable(d, &a, &can) || !can) fail(@"The current audio output volume is controlled externally.", nil);
        OSStatus s = AudioObjectSetPropertyData(d, &a, 0, 0, sizeof to, &to);
        if (s) fail(@"macOS could not change the output volume (error %@).", @(s).stringValue);
    }
    if (to > 0 && muted(d, kAudioDevicePropertyScopeOutput) == 1) mute(d, kAudioDevicePropertyScopeOutput, 0);
}

int32_t mac_volume(float *level) {
    *level = 0;
    @try {
        AudioDeviceID d = device(NO);
        *level = volume(d);
        int m = muted(d, kAudioDevicePropertyScopeOutput);
        return m < 0 ? *level == 0 : m;
    } @catch (NacooFailure *) { return 0; }
}

static void toggle_mute(void) {
    static float last = 0.5;
    AudioDeviceID d = device(NO);
    int m = muted(d, kAudioDevicePropertyScopeOutput);
    if (m >= 0) {
        OSStatus s = mute(d, kAudioDevicePropertyScopeOutput, !m);
        if (s) fail(@"macOS could not change mute state (error %@).", @(s).stringValue);
        return;
    }
    float v = volume(d);
    if (v > 0) last = v;
    set_volume(v > 0 ? 0 : last);
}

// A sixteenth up or down, onto the steps the keys of a Mac take.
static float step(float v, BOOL up) {
    float s = v * 16, r = roundf(s);
    if (fabsf(s - r) < 0.01f) s = r;
    return (up ? floorf(s) + 1 : ceilf(s) - 1) / 16;
}

// --- others ----------------------------------------------------------------------------------------------------------------

static void media(int key) {
    if (!mac_allowed(0, 1)) fail(@"Allow nacoo in Accessibility settings, then try again.", nil);
    for (int state = 0xA; state <= 0xB; state++) {
        NSEvent *e = [NSEvent otherEventWithType:NSEventTypeSystemDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:8
                                           data1:(key << 16) | (state << 8) data2:-1];
        CGEventPost(kCGHIDEventTap, e.CGEvent);
    }
}

static int eject(void) {
    NSArray *keys = @[ NSURLVolumeIsEjectableKey, NSURLVolumeIsInternalKey, NSURLVolumeIsLocalKey, NSURLVolumeIsRootFileSystemKey ];
    int n = 0;
    NSMutableArray *left = [NSMutableArray array];
    for (NSURL *u in [NSFileManager.defaultManager mountedVolumeURLsIncludingResourceValuesForKeys:keys options:NSVolumeEnumerationSkipHiddenVolumes]) {
        NSDictionary *v = [u resourceValuesForKeys:keys error:0];
        id local = v[NSURLVolumeIsLocalKey], inside = v[NSURLVolumeIsInternalKey];
        if ([local isEqual:@NO] || [inside isEqual:@YES] || [v[NSURLVolumeIsRootFileSystemKey] isEqual:@YES]) continue;
        if (![v[NSURLVolumeIsEjectableKey] isEqual:@YES] && ![inside isEqual:@NO]) continue;
        NSError *e = nil;
        if ([NSWorkspace.sharedWorkspace unmountAndEjectDeviceAtURL:u error:&e] || ![NSFileManager.defaultManager fileExistsAtPath:u.path]) n++;
        else [left addObject:[NSString stringWithFormat:@"%@: %@", u.lastPathComponent, e.localizedDescription]];
    }
    if (left.count) fail(@"Some disks could not be ejected:\n\n%@", [left componentsJoinedByString:@"\n"]);
    return n;
}

static AXUIElementRef notification(AXUIElementRef e, int depth) {
    if (depth >= 20) return 0;
    CFTypeRef v = 0;
    if (!AXUIElementCopyAttributeValue(e, kAXSubroleAttribute, &v)) {
        BOOL hit = [[(__bridge id)v description].lowercaseString containsString:@"notificationcenter"];
        CFRelease(v);
        if (hit) return (AXUIElementRef)CFRetain(e);
    }
    v = 0;
    if (AXUIElementCopyAttributeValue(e, kAXChildrenAttribute, &v)) return 0;
    AXUIElementRef found = 0;
    for (id c in (__bridge NSArray *)v)
        if ((found = notification((__bridge AXUIElementRef)c, depth + 1))) break;
    CFRelease(v);
    return found;
}

static int dismiss(void) {
    NSRunningApplication *a = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.notificationcenterui"].firstObject;
    if (!a) return 0;
    if (!mac_allowed(0, 1)) fail(@"Allow nacoo in Accessibility settings, then try again.", nil);
    AXUIElementRef root = AXUIElementCreateApplication(a.processIdentifier);
    int n = 0;
    for (; n < 100; n++) {
        AXUIElementRef e = notification(root, 0);
        if (!e) break;
        CFArrayRef names = 0;
        AXUIElementCopyActionNames(e, &names);
        NSString *act = nil;
        for (NSString *s in CFBridgingRelease(names))
            if (!act && ([s hasPrefix:@"Name:Close\n"] || [s hasPrefix:@"Name:Clear All\n"])) act = s;
        if (act) AXUIElementPerformAction(e, (__bridge CFStringRef)act);
        CFRelease(e);
        if (!act) fail(@"This version of Notification Center exposes no dismiss control nacoo can use.", nil);
        usleep(150000);
    }
    CFRelease(root);
    return n;
}

static BOOL bluetooth(void) {
    void *h = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW);
    int (*has)(void) = h ? dlsym(h, "IOBluetoothPreferencesAvailable") : 0;
    int (*get)(void) = h ? dlsym(h, "IOBluetoothPreferenceGetControllerPowerState") : 0;
    void (*set)(int) = h ? dlsym(h, "IOBluetoothPreferenceSetControllerPowerState") : 0;
    if (!has || !get || !set) fail(@"This macOS version does not expose Bluetooth power control.", nil);
    if (!has()) fail(@"No Bluetooth controller is available.", nil);
    int want = !get();
    set(want);
    for (int i = 0; i < 20; i++) {
        usleep(100000);
        if (get() == want) return want;
    }
    fail(@"Bluetooth did not change state. Check nacoo’s Bluetooth permission.", nil);
    return NO;
}

static void open_app(NSString *path, NSArray *args) {
    NSWorkspaceOpenConfiguration *c = [NSWorkspaceOpenConfiguration configuration];
    if (args) c.arguments = args;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:path] configuration:c completionHandler:nil];
}

static NSArray<NSRunningApplication *> *regular(void) {
    NSMutableArray *o = [NSMutableArray array];
    for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications)
        if (a.activationPolicy == NSApplicationActivationPolicyRegular && a.processIdentifier != getpid()) [o addObject:a];
    return o;
}

static NSArray<NSRunningApplication *> *quits(void) {
    return [regular() filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"bundleIdentifier != 'com.apple.finder'"]];
}

int32_t mac_quits(void) {
    @autoreleasepool { return (int32_t)quits().count; }
}

// The line to show after it, null for none; what begins with "~" says there was nothing to do.
static NSString *perform(NSString *what, float value, NSRunningApplication *before) {
    BOOL sound = NO;
    if ([what isEqualToString:@"lock-screen"]) {
        void *h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW);
        int (*lock)(void) = h ? dlsym(h, "SACLockScreenImmediate") : 0;
        if (!lock) fail(@"This macOS version does not expose screen locking.", nil);
        lock();
    } else if ([what isEqualToString:@"sleep"]) run(@"/usr/bin/pmset", @[ @"sleepnow" ], YES);
    else if ([what isEqualToString:@"sleep-displays"]) run(@"/usr/bin/pmset", @[ @"displaysleepnow" ], YES);
    else if ([what isEqualToString:@"restart"]) script(@"tell application \"System Events\" to restart with state saving preference");
    else if ([what isEqualToString:@"shut-down"]) script(@"tell application \"System Events\" to shut down with state saving preference");
    else if ([what isEqualToString:@"log-out"]) script(@"tell application \"System Events\" to log out");
    else if ([what isEqualToString:@"show-screen-saver"]) open_app(@"/System/Library/CoreServices/ScreenSaverEngine.app", nil);
    else if ([what isEqualToString:@"play-pause"]) media(NX_KEYTYPE_PLAY);
    else if ([what isEqualToString:@"next-track"]) media(NX_KEYTYPE_NEXT);
    else if ([what isEqualToString:@"previous-track"]) media(NX_KEYTYPE_PREVIOUS);
    else if ([what isEqualToString:@"toggle-mute"]) toggle_mute(), sound = YES;
    else if ([what isEqualToString:@"toggle-microphone-mute"]) {
        AudioDeviceID d = device(YES);
        int m = muted(d, kAudioDevicePropertyScopeInput);
        if (m < 0) fail(@"The current microphone does not support software mute.", nil);
        OSStatus s = mute(d, kAudioDevicePropertyScopeInput, !m);
        if (s) fail(@"macOS could not change microphone mute (error %@).", @(s).stringValue);
        mac_post(MAC_ACTED, 4, @(!m).stringValue);
        return @"";
    } else if ([what isEqualToString:@"volume-up"]) set_volume(step(volume(device(NO)), YES)), sound = YES;
    else if ([what isEqualToString:@"volume-down"]) set_volume(step(volume(device(NO)), NO)), sound = YES;
    else if ([what isEqualToString:@"set-volume"]) set_volume(value), sound = YES;
    else if ([what hasPrefix:@"volume-"]) set_volume([what substringFromIndex:7].floatValue / 100), sound = YES;
    else if ([what isEqualToString:@"show-desktop"]) open_app(@"/System/Applications/Mission Control.app", @[ @"1" ]);
    else if ([what isEqualToString:@"toggle-system-appearance"])
        return script(@"tell application \"System Events\" to tell appearance preferences\nset dark mode to not dark mode\nreturn dark mode\nend tell").booleanValue
                   ? @"Dark Appearance" : @"Light Appearance";
    else if ([what isEqualToString:@"toggle-stage-manager"]) return flip(@"com.apple.WindowManager", @"GloballyEnabled") ? @"Stage Manager On" : @"Stage Manager Off";
    else if ([what isEqualToString:@"open-trash"])
        [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@".Trash"]]];
    else if ([what isEqualToString:@"empty-trash"]) {
        if (script(@"tell application \"Finder\" to count items of trash").int32Value < 1) return @"~Trash Is Already Empty";
        script(@"tell application \"Finder\" to empty trash");
        return @"Trash Emptied";
    } else if ([what isEqualToString:@"eject-all-disks"]) {
        int n = eject();
        return n ? [NSString stringWithFormat:@"%%lld Disks Ejected\t%d", n] : @"~No Disks to Eject";
    } else if ([what isEqualToString:@"toggle-hidden-files"]) {
        BOOL shown = flip(@"com.apple.finder", @"AppleShowAllFiles");
        run(@"/usr/bin/killall", @[ @"Finder" ], NO);
        return shown ? @"Hidden Files Shown" : @"Hidden Files Hidden";
    } else if ([what isEqualToString:@"hide-all-apps-except-frontmost"]) {
        for (NSRunningApplication *a in regular())
            if (a.processIdentifier != before.processIdentifier) [a hide];
        [before unhide];
        [before activateWithOptions:0];
    } else if ([what isEqualToString:@"unhide-all-hidden-apps"]) {
        int n = 0;
        for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications)
            if (a.hidden) [a unhide], n++;
        return n ? @"All Apps Unhidden" : @"~Nothing Was Hidden";
    } else if ([what isEqualToString:@"quit-all-apps"]) {
        for (NSRunningApplication *a in quits()) [a terminate];
    } else if ([what isEqualToString:@"dismiss-notifications"]) return dismiss() ? @"Notifications Dismissed" : @"~No Notifications";
    else if ([what isEqualToString:@"toggle-bluetooth"]) return bluetooth() ? @"Bluetooth On" : @"Bluetooth Off";
    if (sound) {
        float level = 0;
        int m = mac_volume(&level);
        mac_post(MAC_ACTED, 3, [NSString stringWithFormat:@"%d\t%d", (int)lroundf(level * 100), m]);
        return @"";
    }
    return nil;
}

void mac_action(const char *what, float value) {
    NSString *w = @(what);
    NSRunningApplication *before = mac_before();
    static dispatch_queue_t q;
    if (!q) q = dispatch_queue_create("nacoo.action", 0);
    dispatch_async(q, ^{
        @autoreleasepool {
            @try {
                NSString *s = perform(w, value, before);
                if ([s hasPrefix:@"~"]) mac_post(MAC_ACTED, 1, [s substringFromIndex:1]);
                else if (s.length) mac_post(MAC_ACTED, 0, s);
            } @catch (NacooFailure *e) { mac_post(MAC_ACTED, 2, [NSString stringWithFormat:@"%@\t%@", w, e.reason]); }
        }
    });
}

int32_t mac_trash_asks(void) {
    Boolean there = 0;
    Boolean v = CFPreferencesGetAppBooleanValue(CFSTR("WarnOnEmptyTrash"), CFSTR("com.apple.finder"), &there);
    return !there || v;
}
