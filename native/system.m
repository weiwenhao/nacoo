// system.m: apps, the pasteboard, keys and what the system can be asked to do
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <CommonCrypto/CommonDigest.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "mac.h"
#import "mac_in.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <os/lock.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysctl.h>

// The system's pasteboard; tests name one of their own, to leave the user's alone.
static NSPasteboard *mac_board(void) {
    const char *own = getenv("NACOO_BOARD");
    return own ? [NSPasteboard pasteboardWithName:@(own)] : NSPasteboard.generalPasteboard;
}

// --- words -----------------------------------------------------------------------------------------------------------------

#define DATA(name, file)                                                                                                       \
    __asm__(".section __TEXT,__const\n.globl _" #name "\n_" #name ":\n.incbin \"" file "\"\n.globl _" #name "_end\n_" #name   \
            "_end:\n.byte 0\n");                                                                                               \
    extern const char name[], name##_end[];
DATA(mac_words, "../data/words.tsv")
DATA(mac_emoji, "../data/emoji.tsv")
DATA(mac_pinyin, "../data/pinyin")
DATA(mac_calculator, "../data/calculator.tsv")
__asm__(".text");

const char *mac_data(int32_t which, int64_t *n) {
    const char *all[][2] = {{mac_words, mac_words_end}, {mac_emoji, mac_emoji_end}, {mac_calculator, mac_calculator_end}};
    *n = all[which][1] - all[which][0];
    return all[which][0];
}

static NSString *string(const char *s, int32_t n) {
    return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @"";
}

static BOOL within(UTF32Char c, const UTF32Char *r) {
    for (; r[0]; r += 2)
        if (c >= r[0] && c <= r[1]) return YES;
    return NO;
}
static const UTF32Char HAN[] = {0x3400, 0x4DBF, 0x4E00, 0x9FFF, 0xF900, 0xFAFF, 0}, KANA[] = {0x3040, 0x309F, 0x30A0, 0x30FF, 0x31F0, 0x31FF, 0},
                       HANGUL[] = {0x1100, 0x11FF, 0x3130, 0x318F, 0xA960, 0xA97F, 0xAC00, 0xD7AF, 0}, CYRILLIC[] = {0x0400, 0x052F, 0};

static NSString *cyrillic(NSString *s) {
    static NSDictionary *d;
    if (!d)
        d = @{@"а" : @"a", @"б" : @"b", @"в" : @"v", @"г" : @"g", @"ґ" : @"g", @"д" : @"d", @"е" : @"e", @"ё" : @"yo", @"є" : @"ye", @"ж" : @"zh", @"з" : @"z",
              @"и" : @"i", @"і" : @"i", @"ї" : @"yi", @"й" : @"y", @"к" : @"k", @"л" : @"l", @"м" : @"m", @"н" : @"n", @"о" : @"o", @"п" : @"p", @"р" : @"r",
              @"с" : @"s", @"т" : @"t", @"у" : @"u", @"ў" : @"u", @"ф" : @"f", @"х" : @"kh", @"ц" : @"ts", @"ч" : @"ch", @"ш" : @"sh", @"щ" : @"shch",
              @"ъ" : @"", @"ы" : @"y", @"ь" : @"", @"э" : @"e", @"ю" : @"yu", @"я" : @"ya"};
    NSMutableString *o = [NSMutableString string];
    NSString *l = s.lowercaseString;
    for (NSUInteger i = 0; i < l.length; i++) {
        NSString *c = [l substringWithRange:NSMakeRange(i, 1)];
        BOOL word = [NSCharacterSet.alphanumericCharacterSet characterIsMember:[c characterAtIndex:0]];
        [o appendString:d[c] ?: word ? c : @" "];
    }
    return o;
}

// How the system reads a name of Chinese characters, latin letters, digits and the usual signs, folded, from a table (tools/pinyin.m) and its
// own rules for spaces: the first time it is asked itself it loads the rules of every script, 4 MB in 40 ms. Nil when there is anything else
// in the name.
static NSString *pinyin(NSString *s) {
    enum { FIRST = 0x4E00, LAST = 0x9FFF };
    enum { OTHER, LETTER, HAN, OPEN, CLOSE } before = OTHER, now;
    // Chinese signs, and what they become.
    static const unichar signs[] = u"、,。.《«》»〈‹〉›「‘」’『“』”〜~";
    uint16_t many;
    memcpy(&many, mac_pinyin, 2);
    const char *readings = mac_pinyin + 2, *of = readings + many * 6;
    NSUInteger n = s.length;
    NSMutableData *room = [NSMutableData dataWithLength:n * 7 * sizeof(unichar)];
    unichar *out = room.mutableBytes, *o = out;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        BOOL sign = NO;
        if (c > 0xFF00 && c <= 0xFF5E) c -= 0xFEE0; // the wide forms of ASCII
        for (int k = 0; signs[k]; k += 2)
            if (!sign && c == signs[k]) c = signs[k + 1], sign = YES;
        const char *read = NULL;
        if (c >= FIRST && c <= LAST) {
            uint16_t at;
            memcpy(&at, of + (c - FIRST) * 2, 2);
            if (!at) return nil;
            read = readings + (at - 1) * 6;
            // Three characters are read otherwise before some others.
            unichar next = i + 1 < n ? [s characterAtIndex:i + 1] : 0;
            if (next == ' ' && i + 2 < n) next = [s characterAtIndex:i + 2];
            if (c == u'藏' && (next == u'文' || next == u'语')) read = "zang\0";
            else if (c == u'重' && next == u'庆') read = "chong";
            else if (c == u'秘' && next == u'鲁') read = "bi\0\0\0";
            now = HAN;
        } else if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) now = LETTER;
        else if (c == '(' || c == '[' || c == '{' || c == u'“' || c == u'‘' || c == u'«' || c == u'‹') now = OPEN;
        else if (c == ')' || c == ']' || c == '}' || c == u'”' || c == u'’' || c == u'»' || c == u'›' || c == '.' || c == ',' || c == ':' || c == ';' || c == '?' || c == '!') now = CLOSE;
        else if ((c >= ' ' && c < 0x7F) || c == 0xA0 || c == u'·' || (c >= 0x2010 && c <= 0x2015) || c == u'•' || c == u'…') now = OTHER; // and dashes
        else return nil;
        if ((before == HAN || before == CLOSE) && (now == HAN || now == LETTER)) *o++ = ' ';
        else if ((before == LETTER && now == HAN) || ((before == LETTER || before == HAN) && now == OPEN && !sign)) *o++ = ' ';
        if (read) for (int k = 0; k < 6 && read[k]; k++) *o++ = (unichar)read[k];
        else *o++ = c;
        before = now;
    }
    return [NSString stringWithCharacters:out length:(NSUInteger)(o - out)];
}

static NSString *latin(NSString *s) {
    BOOL han = NO, kana = NO, hangul = NO, cyr = NO, other = NO;
    for (NSUInteger i = 0; i < s.length; i++) {
        UTF32Char c = [s characterAtIndex:i];
        if (within(c, KANA)) kana = YES;
        else if (within(c, HAN)) han = YES;
        else if (within(c, HANGUL)) hangul = YES;
        else if (within(c, CYRILLIC)) cyr = YES;
        else if (c > 0x24F && [NSCharacterSet.letterCharacterSet characterIsMember:(unichar)c]) other = YES;
    }
    NSString *r = nil;
    if (kana) {
        NSMutableString *t = [NSMutableString string];
        for (NSUInteger i = 0; i < s.length; i++)
            if (!within([s characterAtIndex:i], HAN)) [t appendString:[s substringWithRange:NSMakeRange(i, 1)]];
        r = [t stringByApplyingTransform:NSStringTransformToLatin reverse:NO];
    } else if (han) r = pinyin(s) ?: [s stringByApplyingTransform:NSStringTransformMandarinToLatin reverse:NO];
    else if (hangul || (other && !cyr)) r = [s stringByApplyingTransform:NSStringTransformToLatin reverse:NO];
    else if (cyr) r = cyrillic(s);
    if (!r) return @"";
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *w in [r componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])
        if (w.length) [words addObject:w];
    r = mac_folded([words componentsJoinedByString:@" "]);
    return [r isEqualToString:mac_folded(s)] ? @"" : r;
}

char *mac_latin(const char *s, int32_t n) {
    @autoreleasepool { return mac_give(latin(string(s, n))); }
}

// What the user prefers for the system, whatever the program itself was set to.
static NSArray<NSString *> *languages(void) {
    CFArrayRef a = CFPreferencesCopyValue(CFSTR("AppleLanguages"), kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSArray *l = CFBridgingRelease(a);
    return l.count ? l : NSLocale.preferredLanguages;
}

// The one the settings ask for, nil for the system's, and what the system's texts are asked for with. The process keeps the language it was
// started with, so after a change they have to be told.
static NSString *g_language;
static NSLocale *g_locale;
static BOOL g_changed;
static os_unfair_lock g_speaks = OS_UNFAIR_LOCK_INIT;

void mac_language(const char *name) {
    @autoreleasepool {
        os_unfair_lock_lock(&g_speaks);
        g_language = *name && strcmp(name, "system") ? @(name) : nil;
        g_locale = nil;
        os_unfair_lock_unlock(&g_speaks);
    }
}

NSLocale *mac_locale(void) {
    os_unfair_lock_lock(&g_speaks);
    if (!g_locale) {
        g_locale = NSLocale.currentLocale;
        NSString *name = g_language ?: [NSBundle preferredLocalizationsFromArray:@[ @"en", @"zh-Hans" ] forPreferences:languages()].firstObject, *land = g_locale.countryCode;
        g_changed = ![name hasPrefix:g_locale.languageCode ?: @""];
        if (g_changed) {
            // A locale of one's own forgets whether the user has 12 or 24 hours.
            BOOL whole = [[NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:g_locale] containsString:@"H"];
            g_locale = [NSLocale localeWithLocaleIdentifier:[NSString stringWithFormat:@"%@%@%@@hours=%@", name, land ? @"_" : @"", land ?: @"", whole ? @"h23" : @"h12"]];
        }
    }
    NSLocale *l = g_locale;
    os_unfair_lock_unlock(&g_speaks);
    return l;
}

// What a type is called; in a language it was not started with from macOS 15.4 on.
static NSString *called(UTType *t) {
    NSLocale *l = mac_locale();
    if (g_changed && t && [NSBundle instancesRespondToSelector:@selector(localizedStringForKey:value:table:localizations:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        NSString *id = t.identifier;
        NSString *key = ((NSDictionary *)CFBridgingRelease(UTTypeCopyDeclaration((__bridge CFStringRef)id)))[@"UTTypeDescription"];
        NSURL *by = CFBridgingRelease(UTTypeCopyDeclaringBundleURL((__bridge CFStringRef)id));
#pragma clang diagnostic pop
        NSString *name = by && [key isKindOfClass:NSString.class] ? [[NSBundle bundleWithURL:by] localizedStringForKey:key value:nil table:@"InfoPlist" localizations:@[ [l.languageCode isEqual:@"zh"] ? @"zh-Hans" : l.languageCode ]] : nil;
        if (name.length) return name;
    }
    return t.localizedDescription ?: @"";
}

// As localizedStandardCompare and localizedCaseInsensitiveCompare.
static int32_t compare(NSString *a, NSString *b, NSStringCompareOptions how) { return (int32_t)[a compare:b options:how range:NSMakeRange(0, a.length) locale:mac_locale()]; }

int32_t mac_compare(const char *a, int32_t na, const char *b, int32_t nb) {
    @autoreleasepool { return compare(string(a, na), string(b, nb), NSCaseInsensitiveSearch | NSNumericSearch | NSWidthInsensitiveSearch | NSForcedOrderingSearch); }
}

int32_t mac_compare_plain(const char *a, int32_t na, const char *b, int32_t nb) {
    @autoreleasepool { return compare(string(a, na), string(b, nb), NSCaseInsensitiveSearch); }
}

void mac_speak(void) {
    @autoreleasepool {
        char *folder = mac_folder(0);
        NSString *all = [NSString stringWithContentsOfFile:[@(folder) stringByAppendingPathComponent:@"settings"] encoding:NSUTF8StringEncoding error:nil], *key = @"language=";
        mac_free(folder);
        for (NSString *line in [all componentsSeparatedByString:@"\n"]) {
            if (![line hasPrefix:key]) continue;
            NSString *name = [line substringFromIndex:key.length];
            if (!name.length || [name isEqual:@"system"] || [languages().firstObject hasPrefix:name]) return;
            // As if it had been started with -AppleLanguages.
            NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
            NSMutableDictionary *a = [[d volatileDomainForName:NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
            a[@"AppleLanguages"] = @[ name ];
            [d setVolatileDomain:a forName:NSArgumentDomain];
            return;
        }
    }
}

char *mac_languages(void) {
    @autoreleasepool { return mac_give([languages() componentsJoinedByString:@"\n"]); }
}

// --- events ----------------------------------------------------------------------------------------------------------------

static NSMutableArray<NSArray *> *g_events;
// Posted to by any thread, from before there is an NSApp on.
static os_unfair_lock g_events_lock = OS_UNFAIR_LOCK_INIT;

void mac_wake(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSEvent *e = [NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                                         subtype:0 data1:0 data2:0];
        [NSApp postEvent:e atStart:NO];
    });
}

void mac_post(int32_t kind, int32_t value, NSString *text) {
    NSArray *e = @[ @(kind), @(value), text ?: (id)NSNull.null ];
    os_unfair_lock_lock(&g_events_lock);
    if (!g_events) g_events = [NSMutableArray array];
    [g_events addObject:e];
    os_unfair_lock_unlock(&g_events_lock);
    mac_wake();
}

int32_t mac_next(int32_t *value, char **text) {
    *text = 0;
    os_unfair_lock_lock(&g_events_lock);
    NSArray *e = g_events.firstObject;
    if (e) [g_events removeObjectAtIndex:0];
    os_unfair_lock_unlock(&g_events_lock);
    if (!e) return 0;
    *value = [e[1] intValue];
    if (e[2] != NSNull.null) *text = mac_give(e[2]);
    return [e[0] intValue];
}

void mac_tick(int32_t ms) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ mac_wake(); });
}

// Only those with the same files hear each other.
static NSString *told_name(void) {
    static NSString *name;
    if (!name) {
        char *folder = mac_folder(0);
        name = [@"nacoo.told." stringByAppendingString:@(folder)];
        free(folder);
    }
    return name;
}

void mac_tell(const char *what) {
    @autoreleasepool {
        [NSDistributedNotificationCenter.defaultCenter postNotificationName:told_name() object:@(what)
            userInfo:@{@"from" : @(getpid())} deliverImmediately:YES];
    }
}

// What a second launcher says to the first.
static NSString *const AGAIN = @"again";

int mac_second(void) {
    @autoreleasepool {
        char *folder = mac_folder(0);
        // The lock goes with the process, however that ends; those it starts do not get it.
        int f = open([@(folder) stringByAppendingPathComponent:@"lock"].fileSystemRepresentation, O_RDONLY | O_CREAT | O_CLOEXEC, 0600);
        mac_free(folder);
        // Where there can be no lock it starts all the same.
        if (f < 0 || !flock(f, LOCK_EX | LOCK_NB) || errno != EWOULDBLOCK) return 0;
        mac_tell(AGAIN.UTF8String);
        return 1;
    }
}

static void look_running(void);

// What the process that records a shortcut says to the launcher, and its answer.
static NSString *const HOLD = @"hold", *const LET = @"let", *const HELD = @"held";
static void hold_keys(pid_t by);
static void let_keys(pid_t by);

@interface NacooDelegate : NSObject
@end
@implementation NacooDelegate
- (void)told:(NSNotification *)n {
    pid_t from = [n.userInfo[@"from"] intValue];
    if (from == getpid()) return;
    if ([n.object isEqual:AGAIN]) mac_post(MAC_OPEN, 0, @"");
    else if ([n.object isEqual:HOLD]) hold_keys(from);
    else if ([n.object isEqual:LET]) let_keys(from);
    else mac_post(MAC_TOLD, 0, n.object);
}
- (void)look:(NSNotification *)n {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        mac_recolor();
        mac_post(MAC_LOOK, 0, nil);
    });
}
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x { look_running(); }
- (void)link:(NSAppleEventDescriptor *)e with:(NSAppleEventDescriptor *)r {
    mac_post(MAC_OPEN, 1, [e paramDescriptorForKeyword:keyDirectObject].stringValue ?: @"");
}
- (void)again:(NSAppleEventDescriptor *)e with:(NSAppleEventDescriptor *)r { mac_post(MAC_OPEN, 0, @""); }
// Opened by the user it shows itself, at login not. The event is there only until this returns.
- (void)launched:(NSNotification *)n {
    NSAppleEventDescriptor *e = NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    if (e.eventClass == kCoreEventClass && e.eventID == kAEOpenApplication && [e paramDescriptorForKeyword:keyAEPropData].enumCodeValue != keyAELaunchedAsLogInItem) mac_post(MAC_OPEN, 0, @"");
}
@end

static NacooDelegate *g_listens;

void mac_listen(void) {
    if (g_listens) return;
    NacooDelegate *d = g_listens = [NacooDelegate new];
    NSDistributedNotificationCenter *c = NSDistributedNotificationCenter.defaultCenter;
    [c addObserver:d selector:@selector(told:) name:told_name() object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [c addObserver:d selector:@selector(look:) name:@"AppleInterfaceThemeChangedNotification" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:d selector:@selector(look:) name:NSSystemColorsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:d selector:@selector(launched:) name:NSApplicationDidFinishLaunchingNotification object:nil];
    // The notifications of launches and ends leave out the apps without a Dock icon.
    [NSWorkspace.sharedWorkspace addObserver:d forKeyPath:@"runningApplications" options:0 context:0];
    [NSAppleEventManager.sharedAppleEventManager setEventHandler:d andSelector:@selector(link:with:) forEventClass:kInternetEventClass andEventID:kAEGetURL];
}

void mac_listen_again(void) {
    [NSAppleEventManager.sharedAppleEventManager setEventHandler:g_listens andSelector:@selector(again:with:) forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
}

// --- apps ------------------------------------------------------------------------------------------------------------------

static NSString *g_apps;

static NSString *trimmed(id v) {
    if (![v isKindOfClass:NSString.class]) return nil;
    NSString *t = [v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

// A property list that is asked for a few of its values. The system makes objects of all that is in one, which for the names of an app is
// every name in forty languages: 12 MB for the apps of a new Mac. So the binary form, which nearly all have, is read here: objects of a
// kind and a length each, a table of where they start, and the sizes at the end. Every number is checked, as anyone can put an app there.
typedef struct {
    uint8_t *at;      // one of g_rooms; null when there is no such file or it is of another form
    uint64_t n, count, top, table;
    int offset, ref;  // bytes of a place and of an object's number
    NSDictionary *other;
} list_t;

static uint64_t big(const uint8_t *p, int n) {
    uint64_t v = 0;
    while (n--) v = v << 8 | *p++;
    return v;
}

// Where files are read to, two at a time, from the system and back to it after a scan: what malloc is given back stays with the program.
// Only the scan's queue comes here.
static struct { uint8_t *at; size_t size; BOOL taken; } g_rooms[2];

static uint8_t *room(size_t n) {
    int k = g_rooms[0].taken;
    if (g_rooms[k].size < n) {
        if (g_rooms[k].at) munmap(g_rooms[k].at, g_rooms[k].size);
        size_t size = MAX(n, 1 << 20);
        void *p = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        g_rooms[k].at = p == MAP_FAILED ? NULL : p;
        g_rooms[k].size = p == MAP_FAILED ? 0 : size;
    }
    g_rooms[k].taken = g_rooms[k].at != NULL;
    return g_rooms[k].at;
}

static void leave(uint8_t *at) {
    for (int k = 0; k < 2; k++)
        if (at && g_rooms[k].at == at) g_rooms[k].taken = NO;
}

static void empty(void) {
    for (int k = 0; k < 2; k++)
        if (g_rooms[k].at) munmap(g_rooms[k].at, g_rooms[k].size), g_rooms[k].at = NULL, g_rooms[k].size = 0;
}

static list_t list(int folder, const char *path) {
    list_t l = {0};
    int f = openat(folder, path, O_RDONLY | O_CLOEXEC);
    if (f < 0) return l;
    struct stat s;
    if (fstat(f, &s) == 0 && s.st_size > 0 && s.st_size < 1 << 26 && (l.at = room((size_t)s.st_size)) && read(f, l.at, (size_t)s.st_size) == s.st_size) l.n = (uint64_t)s.st_size;
    close(f);
    if (l.n >= 40 && !memcmp(l.at, "bplist00", 8)) {
        const uint8_t *e = l.at + l.n - 32;
        l.offset = e[6];
        l.ref = e[7];
        l.count = big(e + 8, 8);
        l.top = big(e + 16, 8);
        l.table = big(e + 24, 8);
        if (l.offset >= 1 && l.offset <= 8 && l.ref >= 1 && l.ref <= 8 && l.table <= l.n - 32 && l.count <= (l.n - 32 - l.table) / l.offset && l.top < l.count) return l;
    }
    if (l.n) {
        id v = [NSPropertyListSerialization propertyListWithData:[NSData dataWithBytesNoCopy:l.at length:l.n freeWhenDone:NO] options:0 format:0 error:0];
        if ([v isKindOfClass:NSDictionary.class]) l.other = v;
    }
    leave(l.at);
    l.at = NULL;
    return l;
}

static list_t list_at(NSString *path) { return list(AT_FDCWD, path.fileSystemRepresentation); }

static void done(list_t *l) {
    leave(l->at);
    *l = (list_t){0};
}

// Object `i`: what comes after its kind and length, which are told; null when it is not all there. `each` is the size of a part of it.
static const uint8_t *object(const list_t *l, uint64_t i, int kind, int each, uint64_t *n) {
    if (i >= l->count) return NULL;
    uint64_t at = big(l->at + l->table + i * l->offset, l->offset), end = l->table;
    if (at < 8 || at >= end || l->at[at] >> 4 != kind) return NULL;
    *n = l->at[at++] & 15;
    if (*n == 15) {
        // A longer one has its length in a number after it.
        if (at >= end || l->at[at] >> 4 != 1) return NULL;
        int w = 1 << (l->at[at++] & 15);
        if (w > 8 || end - at < (uint64_t)w) return NULL;
        *n = big(l->at + at, w);
        at += w;
    }
    return *n <= (end - at) / each ? l->at + at : NULL;
}

static id text_of(const list_t *l, uint64_t i) {
    uint64_t n;
    const uint8_t *p = object(l, i, 5, 1, &n);
    if (p) return [[NSString alloc] initWithBytes:p length:n encoding:NSASCIIStringEncoding];
    p = object(l, i, 6, 2, &n);
    return p ? [[NSString alloc] initWithBytes:p length:n * 2 encoding:NSUTF16BigEndianStringEncoding] : nil;
}

// The number of what is under `key` in the dictionary `i`, or the count when there is none.
static uint64_t under(const list_t *l, uint64_t i, NSString *key) {
    uint64_t n, w;
    const uint8_t *p = object(l, i, 13, l->ref * 2, &n);
    const char *k = key.UTF8String;
    size_t wide = strlen(k);
    for (uint64_t j = 0; p && j < n; j++) {
        const uint8_t *s = object(l, big(p + j * l->ref, l->ref), 5, 1, &w);
        if (s && w == wide && !memcmp(s, k, w)) return big(p + (n + j) * l->ref, l->ref);
    }
    return l->count;
}

// A text, or an array of what texts there are in one, under `key`, in the dictionary under `in` unless that is nil.
static id value(const list_t *l, NSString *in, NSString *key) {
    if (l->other) {
        id d = in ? l->other[in] : l->other;
        return [d isKindOfClass:NSDictionary.class] ? d[key] : nil;
    }
    if (!l->at) return nil;
    uint64_t i = under(l, in ? under(l, l->top, in) : l->top, key), n;
    NSString *s = text_of(l, i);
    const uint8_t *p = s ? NULL : object(l, i, 10, l->ref, &n);
    if (!p) return s;
    NSMutableArray *a = [NSMutableArray array];
    for (uint64_t j = 0; j < n; j++) {
        id v = text_of(l, big(p + j * l->ref, l->ref));
        if (v) [a addObject:v];
    }
    return a;
}

static NSString *name_in(const list_t *l, NSString *in) { return trimmed(value(l, in, @"CFBundleDisplayName")) ?: trimmed(value(l, in, @"CFBundleName")); }

// Every file and folder a scan looked at, with its time of change, 0 when it is not there: when all are as they were, so is what the
// scan found. Those of the system are not among them, as its volume is sealed: they change only with a restart. Only the scan's queue
// comes here.
static struct { char *path; struct timespec at; } *g_looked;
static int g_looks, g_room;

static struct timespec changed(const char *path) {
    struct stat s;
    return stat(path, &s) ? (struct timespec){0} : s.st_mtimespec;
}

static void looked(const char *path, struct timespec at) {
    if (g_looks == g_room) g_looked = realloc(g_looked, (g_room = g_room * 2 + 256) * sizeof *g_looked);
    g_looked[g_looks].path = strdup(path);
    g_looked[g_looks++].at = at;
}

static struct timespec look(NSString *path) {
    const char *p = path.fileSystemRepresentation;
    struct timespec t = changed(p);
    if (strncmp(p, "/System/", 8) || !strncmp(p, "/System/Volumes/", 16)) looked(p, t);
    return t;
}

static void forget_looks(void) {
    while (g_looks) free(g_looked[--g_looks].path);
}

static BOOL as_it_was(void) {
    for (int i = 0; i < g_looks; i++) {
        struct timespec t = changed(g_looked[i].path);
        if (t.tv_sec != g_looked[i].at.tv_sec || t.tv_nsec != g_looked[i].at.tv_nsec) return NO;
    }
    return YES;
}

// What is kept of a bundle from one scan to the next: it is read again only when it or its Info.plist has changed. Only the
// scan's queue comes here.
static NSMutableDictionary<NSString *, NSMutableDictionary *> *g_kept, *g_met;

static NSMutableDictionary *about(NSString *bundle) {
    NSMutableDictionary *k = g_met[bundle];
    if (k) return k;
    NSString *file = [bundle stringByAppendingPathComponent:@"Contents/Info.plist"];
    struct timespec a = look(bundle), b = look(file);
    NSArray *stamp = @[ @(a.tv_sec), @(a.tv_nsec), @(b.tv_sec), @(b.tv_nsec) ];
    k = g_kept[bundle];
    if (![k[@"stamp"] isEqual:stamp]) @autoreleasepool {
        k = [NSMutableDictionary dictionaryWithObject:stamp forKey:@"stamp"];
        list_t info = list_at(file);
        for (NSString *w in @[ @"CFBundleIdentifier", @"CFBundleShortVersionString", @"CFBundleDevelopmentRegion", @"CFBundleDisplayName", @"CFBundleName", @"CFBundleAlternateNames" ])
            k[w] = value(&info, nil, w);
        done(&info);
    }
    return g_met[bundle] = k;
}

// The languages names are kept in: the user's, then English; as language tags and as the folders spell them.
static NSArray<NSString *> *codes(void) {
    NSMutableOrderedSet *o = [NSMutableOrderedSet orderedSet];
    for (NSString *tag in [languages() arrayByAddingObject:@"en"]) {
        NSMutableArray *forms = [NSMutableArray arrayWithObject:tag];
        NSArray *parts = [tag componentsSeparatedByString:@"-"];
        if (parts.count > 1 && [parts[1] length] == 4) {
            NSString *script = [NSString stringWithFormat:@"%@-%@", parts[0], parts[1]];
            [forms addObject:script];
            if (parts.count > 2) [forms addObject:[NSString stringWithFormat:@"%@-%@", parts[0], parts[2]]];
            if ([script isEqualToString:@"zh-Hans"]) [forms addObject:@"zh-CN"];
            if ([script isEqualToString:@"zh-Hant"]) [forms addObject:@"zh-TW"];
        }
        [forms addObject:parts[0]];
        if ([parts[0] isEqualToString:@"nb"]) [forms addObject:@"no"];
        for (NSString *f in forms) {
            [o addObject:f];
            [o addObject:[f stringByReplacingOccurrencesOfString:@"-" withString:@"_"]];
        }
    }
    return o.array;
}

static NSArray<NSString *> *names(NSString *bundle, NSString *base, NSString *region, NSArray<NSString *> *codes) {
    int res = open([bundle stringByAppendingPathComponent:@"Contents/Resources"].fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    list_t table = list(res, "InfoPlist.loctable");
    NSString *dev = region.length ? [NSLocale canonicalLanguageIdentifierFromString:region] : nil;
    NSString *last = nil;
    for (NSString *c in codes)
        if (dev && [c caseInsensitiveCompare:dev] == NSOrderedSame) last = c;
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    void (^add)(NSString *) = ^(NSString *n) {
        NSString *k = mac_folded(n);
        if ([seen containsObject:k]) return;
        [seen addObject:k];
        [out addObject:n];
    };
    BOOL renamed = NO;
    for (NSString *c in codes) @autoreleasepool {
        BOOL any = NO;
        list_t alone = list(res, [c stringByAppendingString:@".lproj/InfoPlist.strings"].UTF8String);
        NSString *a = name_in(&table, c), *b = name_in(&alone, nil);
        done(&alone);
        if (a) { add(a); any = YES; }
        if (b) { add(b); any = YES; }
        if (dev && [c caseInsensitiveCompare:dev] == NSOrderedSame) {
            if (any) renamed = YES;
            if ([c isEqualToString:last] && !renamed) add(base);
        }
    }
    add(base);
    done(&table);
    if (res >= 0) close(res);
    return out;
}

static void bundles(NSString *folder, int depth, NSSet *above, NSMutableArray *out);

static void with_embedded(NSString *app, NSSet *above, NSMutableArray *out) {
    [out addObject:app];
    bundles([app stringByAppendingPathComponent:@"Contents/Applications"], 0, above, out);
    bundles([app stringByAppendingPathComponent:@"Contents/Developer/Applications"], 0, above, out);
}

static void bundles(NSString *folder, int depth, NSSet *above, NSMutableArray *out) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *real = folder.stringByResolvingSymlinksInPath;
    if ([above containsObject:real]) return;
    look(real);
    NSArray *items = [fm contentsOfDirectoryAtPath:real error:0];
    if (!items) return;
    above = [above setByAddingObject:real];
    NSMutableDictionary *versions = [NSMutableDictionary dictionary];
    NSMutableArray *kept = [NSMutableArray array];
    for (NSString *i in items) {
        if ([i hasPrefix:@"."]) continue;
        [kept addObject:i];
        if ([i.pathExtension isEqualToString:@"app"])
            versions[i] = trimmed(about([folder stringByAppendingPathComponent:i])[@"CFBundleShortVersionString"]) ?: @"";
    }
    [kept sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult r = [versions[b] ?: @"" compare:versions[a] ?: @"" options:NSNumericSearch];
        return r ?: [a.stringByDeletingPathExtension localizedStandardCompare:b.stringByDeletingPathExtension];
    }];
    for (NSString *i in kept) @autoreleasepool {
        NSString *p = [folder stringByAppendingPathComponent:i];
        BOOL dir = NO;
        if ([i.pathExtension isEqualToString:@"app"]) with_embedded(p, above, out);
        else if (depth > 0 && [fm fileExistsAtPath:p isDirectory:&dir] && dir) bundles(p, depth - 1, above, out);
    }
}

static NSString *joined(NSArray *a) {
    return [[a componentsJoinedByString:@"\x1f"] stringByReplacingOccurrencesOfString:@"\t" withString:@" "];
}

// The panes of System Settings. They change only with the system, so the folder's date says whether to look again.
static NSArray<NSMutableDictionary *> *panes(NSArray<NSString *> *lang, BOOL again) {
    static NSArray *kept;
    static NSDate *when;
    NSString *ext = @"/System/Library/ExtensionKit/Extensions";
    look(ext);
    NSDate *now = [NSFileManager.defaultManager attributesOfItemAtPath:ext error:0].fileModificationDate;
    if (kept && !again && [now isEqual:when]) return kept;
    NSMutableArray<NSMutableDictionary *> *found = [NSMutableArray array];
    for (NSString *i in [NSFileManager.defaultManager contentsOfDirectoryAtPath:ext error:0]) @autoreleasepool {
        if (![i.pathExtension isEqualToString:@"appex"]) continue;
        NSString *p = [ext stringByAppendingPathComponent:i];
        list_t info = list_at([p stringByAppendingPathComponent:@"Contents/Info.plist"]);
        NSString *ui = @"com.apple.Settings.extension.ui";
        BOOL ours = [value(&info, @"EXAppExtensionAttributes", @"EXExtensionPointIdentifier") isEqual:ui] || [value(&info, @"NSExtension", @"NSExtensionPointIdentifier") isEqual:ui];
        NSString *id_ = ours ? trimmed(value(&info, nil, @"CFBundleIdentifier")) : nil, *base = ours ? name_in(&info, nil) : nil;
        NSString *region = trimmed(value(&info, nil, @"CFBundleDevelopmentRegion"));
        done(&info);
        if (!id_ || !base) continue;
        NSArray *n;
        if ([id_ isEqualToString:@"com.apple.Battery-Settings.extension"]) n = @[ @"Battery" ];
        else if ([id_ isEqualToString:@"com.apple.HeadphoneSettings"]) n = @[ @"Headphones" ];
        else n = names(p, base, region, lang);
        [found addObject:[@{@"pane" : @1, @"path" : p, @"name" : n[0], @"id" : id_, @"also" : n} mutableCopy]];
    }
    [found sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
    when = now;
    return kept = found;
}

static NSArray<NSString *> *g_spoken, *g_asked; // what the last scan was made with

// Null when nothing has changed since the last time.
static NSString *scan(NSArray<NSString *> *folders) {
    NSArray *lang = codes();
    BOOL again = ![lang isEqual:g_spoken];
    if (!again && [folders isEqual:g_asked] && as_it_was()) return nil;
    forget_looks();
    g_spoken = lang;
    g_asked = folders;
    if (again) g_kept = nil;
    g_met = [NSMutableDictionary dictionary];
    NSMutableArray *paths = [NSMutableArray array];
    for (NSString *f in folders) {
        NSString *p = f.stringByExpandingTildeInPath;
        if (!p.length) continue;
        if ([p.pathExtension isEqualToString:@"app"]) {
            look(p);
            if ([NSFileManager.defaultManager fileExistsAtPath:p]) with_embedded(p, [NSSet set], paths);
        } else bundles(p, 1, [NSSet set], paths);
    }
    NSMutableArray<NSMutableDictionary *> *found = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableDictionary *first = [NSMutableDictionary dictionary], *same = [NSMutableDictionary dictionary];
    for (NSString *p in paths) @autoreleasepool {
        NSString *real = p.stringByResolvingSymlinksInPath.stringByStandardizingPath;
        if ([seen containsObject:real]) continue;
        [seen addObject:real];
        NSMutableDictionary *info = about(p);
        NSString *file = p.lastPathComponent.stringByDeletingPathExtension;
        NSArray *n = info[@"names"] ?: (info[@"names"] = names(p, file, trimmed(info[@"CFBundleDevelopmentRegion"]), lang));
        NSMutableArray *also = [[n subarrayWithRange:NSMakeRange(1, n.count - 1)] mutableCopy];
        for (id a in [info[@"CFBundleAlternateNames"] isKindOfClass:NSArray.class] ? info[@"CFBundleAlternateNames"] : @[])
            if (trimmed(a)) [also addObject:a];
        [also addObject:file];
        NSMutableDictionary *e = [NSMutableDictionary dictionary];
        e[@"path"] = real;
        e[@"name"] = n[0];
        e[@"also"] = also;
        NSString *id_ = trimmed(info[@"CFBundleIdentifier"]);
        if (id_) e[@"id"] = id_;
        NSString *v = trimmed(info[@"CFBundleShortVersionString"]);
        if (v) e[@"sub"] = v;
        NSString *own = trimmed(info[@"CFBundleDisplayName"]) ?: trimmed(info[@"CFBundleName"]);
        if (own) e[@"words"] = @[ own ];
        NSDate *put = nil;
        [[NSURL fileURLWithPath:p] getResourceValue:&put forKey:NSURLAddedToDirectoryDateKey error:0];
        if (put) e[@"put"] = @(put.timeIntervalSince1970);
        if (id_) {
            if (first[id_]) e[@"first"] = first[id_][@"first"] = first[id_][@"path"];
            else first[id_] = e;
        }
        [found addObject:e];
        NSString *k = mac_folded(n[0]);
        if (!same[k]) same[k] = [NSMutableArray array];
        [same[k] addObject:e];
    }
    for (NSArray<NSMutableDictionary *> *group in same.allValues) {
        NSCountedSet *v = [NSCountedSet set];
        for (NSDictionary *e in group) [v addObject:e[@"sub"] ?: @""];
        for (NSMutableDictionary *e in group) {
            if (group.count < 2 && !e[@"first"]) {
                [e removeObjectForKey:@"sub"];
                continue;
            }
            if (e[@"sub"] && [v countForObject:e[@"sub"]] < 2) continue;
            NSString *folder = [e[@"path"] stringByDeletingLastPathComponent].stringByAbbreviatingWithTildeInPath;
            e[@"sub"] = e[@"sub"] ? [NSString stringWithFormat:@"%@ · %@", e[@"sub"], folder] : folder;
        }
    }
    [found sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r = [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        if (r) return r;
        BOOL fa = !a[@"first"] || [a[@"first"] isEqual:a[@"path"]], fb = !b[@"first"] || [b[@"first"] isEqual:b[@"path"]];
        if (fa != fb) return fa ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"path"] compare:b[@"path"]];
    }];
    g_kept = g_met;
    g_met = nil;
    NSMutableString *out = [NSMutableString string];
    for (NSDictionary *e in [found arrayByAddingObjectsFromArray:panes(lang, again)])
        [out appendFormat:@"%@\t%@\t%@\t%@\t%@\t%@\t%@\t%.0f\t%@\n", e[@"pane"] ? @"p" : @"a", e[@"path"], e[@"name"], e[@"id"] ?: @"", e[@"sub"] ?: @"", joined(e[@"also"]),
                          joined(e[@"words"] ?: @[]), [e[@"put"] doubleValue], e[@"first"] ?: @""];
    return out;
}

// What a scan found is kept with what it looked at, so that the next start has it at once when all of that is as it was: a line for what it
// was made with, one for each file and folder, an empty one, and what was found.
static NSString *found_file(void) {
    char *folder = mac_folder(0);
    NSString *p = [@(folder) stringByAppendingPathComponent:@"apps"];
    mac_free(folder);
    return p;
}

static NSString *made_with(void) {
    char system[64] = "";
    size_t n = sizeof system - 1;
    sysctlbyname("kern.osversion", system, &n, 0, 0);
    // The first number changes with what is written for an app.
    return [NSString stringWithFormat:@"1\t%s\t%@\t%@\n", system, joined(g_asked), joined(g_spoken)];
}

static void keep_found(NSString *found) {
    NSMutableData *o = [[made_with() dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    for (int i = 0; i < g_looks; i++) {
        char at[64];
        [o appendBytes:at length:snprintf(at, sizeof at, "%ld %ld ", g_looked[i].at.tv_sec, g_looked[i].at.tv_nsec)];
        [o appendBytes:g_looked[i].path length:strlen(g_looked[i].path)];
        [o appendBytes:"\n" length:1];
    }
    [o appendBytes:"\n" length:1];
    [o appendData:[found dataUsingEncoding:NSUTF8StringEncoding]];
    [o writeToFile:found_file() atomically:YES];
}

static NSString *found_before(NSArray<NSString *> *folders) {
    int f = open(found_file().fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (f < 0) return nil;
    struct stat s;
    char *all = fstat(f, &s) ? NULL : (char *)room((size_t)s.st_size + 1), *p = all;
    BOOL same = p && read(f, p, (size_t)s.st_size) == s.st_size;
    close(f);
    if (same) p[s.st_size] = 0;
    g_asked = folders;
    g_spoken = codes();
    const char *head = made_with().UTF8String;
    same = same && !strncmp(p, head, strlen(head));
    if (same) p += strlen(head);
    while (same && *p != '\n') {
        struct timespec at;
        at.tv_sec = strtol(p, &p, 10);
        at.tv_nsec = strtol(p, &p, 10);
        char *end = strchr(p, '\n');
        same = *p == ' ' && end;
        if (!same) break;
        *end = 0;
        looked(p + 1, at);
        p = end + 1;
    }
    NSString *found = same && as_it_was() ? @(p + 1) : nil;
    leave((uint8_t *)all);
    empty();
    if (found) return found;
    forget_looks();
    g_spoken = g_asked = nil;
    return nil;
}

static dispatch_group_t g_first_running;

void mac_running_known(void) {
    if (g_first_running) dispatch_group_wait(g_first_running, DISPATCH_TIME_FOREVER);
}

int32_t mac_scan(const char *folders) {
    NSArray *f = [@(folders) componentsSeparatedByString:@"\n"];
    static dispatch_queue_t q;
    qos_class_t how = QOS_CLASS_UTILITY;
    if (!q) {
        q = dispatch_queue_create("nacoo.scan", dispatch_queue_attr_make_with_qos_class(0, QOS_CLASS_UTILITY, 0));
        // The first one is waited for before there is anything to show.
        how = QOS_CLASS_USER_INTERACTIVE;
        g_first_running = dispatch_group_create();
        dispatch_group_async(g_first_running, dispatch_get_global_queue(how, 0), ^{ @autoreleasepool { look_running(); } });
        @autoreleasepool { g_apps = found_before(f); }
        if (g_apps) return 1;
    }
    dispatch_async(q, dispatch_block_create_with_qos_class(DISPATCH_BLOCK_ENFORCE_QOS_CLASS, how, 0, ^{
        @autoreleasepool {
            NSString *s = scan(f);
            empty();
            if (s) keep_found(s);
            @synchronized(NacooDelegate.class) {
                if (!s || [s isEqualToString:g_apps]) return;
                g_apps = s;
            }
            // Which of them run is told before them, so that they come up with it.
            mac_running_known();
            mac_post(MAC_APPS, 0, nil);
        }
    }));
    return 0;
}

char *mac_apps(void) {
    @synchronized(NacooDelegate.class) { return mac_give(g_apps ?: @""); }
}

static NSString *g_running;
static os_unfair_lock g_running_lock = OS_UNFAIR_LOCK_INIT;

// Helpers and agents come and go as well: told only when the list is another.
static void look_running(void) {
    NSMutableSet *had = [NSMutableSet set];
    NSMutableString *o = [NSMutableString string];
    for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications) {
        NSString *p = a.bundleURL.path.stringByResolvingSymlinksInPath;
        if (!p || [had containsObject:p]) continue;
        [had addObject:p];
        [o appendFormat:@"%@\n", p];
    }
    os_unfair_lock_lock(&g_running_lock);
    BOOL other = ![o isEqualToString:g_running];
    g_running = o;
    os_unfair_lock_unlock(&g_running_lock);
    if (other) mac_post(MAC_RUNNING, 0, nil);
}

char *mac_running(void) {
    os_unfair_lock_lock(&g_running_lock);
    NSString *o = g_running;
    os_unfair_lock_unlock(&g_running_lock);
    return mac_give(o ?: @"");
}

char *mac_target(void) {
    @autoreleasepool {
        NSRunningApplication *a = mac_before();
        if (!a || a.terminated) return mac_give(@"");
        return mac_give([NSString stringWithFormat:@"%@\t%@", a.localizedName ?: @"", a.bundleURL.path ?: @""]);
    }
}

static NSArray<NSRunningApplication *> *running_at(const char *path) {
    NSMutableArray *o = [NSMutableArray array];
    NSString *p = @(path).stringByResolvingSymlinksInPath;
    for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications)
        if ([a.bundleURL.path.stringByResolvingSymlinksInPath isEqualToString:p]) [o addObject:a];
    return o;
}

int32_t mac_open(const char *what) {
    @autoreleasepool {
        NSString *w = @(what);
        NSURL *u = [w hasPrefix:@"/"] ? [NSURL fileURLWithPath:w] : [NSURL URLWithString:w];
        if (!u) return 0;
        if (u.fileURL && [w.pathExtension isEqualToString:@"app"]) {
            if (![NSFileManager.defaultManager fileExistsAtPath:w]) return 0;
            // This program itself, or a copy, for which the system would take this one. The system's word would come before the panel has gone,
            // which then stays away. So it is told here, in the next turn: after the MAC_RESIGN of the panel that goes in this one.
            NSDictionary *info = CFBridgingRelease(CFBundleCopyInfoDictionaryInDirectory((__bridge CFURLRef)u));
            if ([info[@"CFBundleIdentifier"] isEqual:NSBundle.mainBundle.bundleIdentifier]) {
                dispatch_async(dispatch_get_main_queue(), ^{ mac_post(MAC_OPEN, 0, @""); });
                return 1;
            }
            NSWorkspaceOpenConfiguration *c = [NSWorkspaceOpenConfiguration configuration];
            [NSWorkspace.sharedWorkspace openApplicationAtURL:u configuration:c completionHandler:nil];
            return 1;
        }
        if (!u.fileURL) return [NSWorkspace.sharedWorkspace openURL:u];
        [NSWorkspace.sharedWorkspace openURL:u configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:^(NSRunningApplication *a, NSError *e) {
            if (e) dispatch_async(dispatch_get_main_queue(), ^{ mac_post(MAC_UNOPENED, 0, [NSString stringWithFormat:@"%@\t%@", w, e.localizedDescription]); });
        }];
        return 1;
    }
}

void mac_toggle(const char *path) {
    @autoreleasepool {
        NSRunningApplication *a = running_at(path).firstObject;
        if (a.active) [a hide];
        else mac_open(path);
    }
}

void mac_reveal(const char *path) { [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ [NSURL fileURLWithPath:@(path)] ]]; }

void mac_quit(const char *path, int32_t force) {
    for (NSRunningApplication *a in running_at(path)) force ? [a forceTerminate] : [a terminate];
}

void mac_restart(const char *path) {
    NSRunningApplication *a = running_at(path).firstObject;
    if (!a) return;
    NSURL *u = a.bundleURL;
    [a terminate];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        for (int i = 0; i < 200 && !a.terminated; i++) usleep(50000);
        if (a.terminated) [NSWorkspace.sharedWorkspace openApplicationAtURL:u configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
    });
}

static NSString *g_why;

int32_t mac_trash(const char *path) {
    @autoreleasepool {
        NSError *e;
        BOOL done = [NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:@(path)] resultingItemURL:0 error:&e];
        g_why = done ? nil : e.localizedDescription;
        return done;
    }
}

char *mac_why(void) { return mac_give(g_why); }

char *mac_app_named(const char *bundle) {
    @autoreleasepool {
        NSURL *u = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@(bundle)];
        return mac_give(u ? [NSString stringWithFormat:@"%@\t%@", u.lastPathComponent.stringByDeletingPathExtension, u.path] : @"");
    }
}

// --- the pasteboard ----------------------------------------------------------------------------------------------------------

static NSString *const OURS = @"com.nacoo.internal";
static NSInteger g_seen;
static NSTimer *g_clip;
static NSString *g_clip_folder;
static NSSet *g_clip_except;

// The digest names the file, so that the same picture copied twice is one.
static NSString *keep_png(NSData *png) {
    unsigned char d[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(png.bytes, (CC_LONG)png.length, d);
    NSMutableString *n = [NSMutableString string];
    for (int i = 0; i < 16; i++) [n appendFormat:@"%02x", d[i]];
    NSString *p = [g_clip_folder stringByAppendingPathComponent:[n stringByAppendingString:@".png"]];
    if (![NSFileManager.defaultManager fileExistsAtPath:p] && ![png writeToFile:p atomically:YES]) return nil;
    return p;
}

static BOOL lasts(NSString *p) {
    if (![NSFileManager.defaultManager fileExistsAtPath:p]) return NO;
    NSString *r = p.stringByResolvingSymlinksInPath;
    if ([r hasPrefix:@"/private/"]) r = [r substringFromIndex:8];
    for (NSString *v in @[ @"/tmp/", @"/var/tmp/", @"/var/folders/", [NSHomeDirectory() stringByAppendingString:@"/Library/Caches/"] ])
        if ([r hasPrefix:v]) return NO;
    return YES;
}

static void clip_look(void) {
    NSPasteboard *pb = mac_board();
    if (pb.changeCount == g_seen) return;
    g_seen = pb.changeCount;
    NSArray *types = pb.types;
    for (NSString *t in @[ OURS, @"org.nspasteboard.ConcealedType", @"org.nspasteboard.TransientType", @"com.apple.is-sensitive" ])
        if ([types containsObject:t]) return;
    NSString *from = NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier ?: @"";
    if ([g_clip_except containsObject:from]) return;
    NSMutableArray *files = [NSMutableArray array];
    for (NSURL *u in [pb readObjectsForClasses:@[ NSURL.class ] options:@{NSPasteboardURLReadingFileURLsOnlyKey : @YES}] ?: @[])
        if (files.count < 32 && lasts(u.path)) [files insertObject:u.path.stringByStandardizingPath atIndex:0];
    if (files.count) return mac_post(MAC_CLIP, 0, [NSString stringWithFormat:@"F%@\n%@", from, [files componentsJoinedByString:@"\n"]]);
    NSString *text = [pb stringForType:NSPasteboardTypeString];
    if (![text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) text = nil;
    if (!text) {
        NSString *t = [pb availableTypeFromArray:@[ NSPasteboardTypePNG, NSPasteboardTypeTIFF ]];
        NSData *d = t ? [pb dataForType:t] : nil;
        if (d) {
            BOOL png = [t isEqualToString:NSPasteboardTypePNG];
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                @autoreleasepool {
                    NSData *p = png ? d : [[NSBitmapImageRep imageRepWithData:d] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                    NSString *path = p ? keep_png(p) : nil;
                    if (path) mac_post(MAC_CLIP, 0, [NSString stringWithFormat:@"I%@\n%@", from, path]);
                }
            });
            return;
        }
        NSData *rtf = [pb dataForType:NSPasteboardTypeRTF], *html = [pb dataForType:NSPasteboardTypeHTML];
        if (rtf) text = [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:0].string;
        else if (html && html.length <= 256 * 1024) text = [[NSAttributedString alloc] initWithHTML:html documentAttributes:0].string;
        if (![text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return;
    }
    if (text.length > 1000000) return;
    mac_post(MAC_CLIP, 0, [NSString stringWithFormat:@"T%@\n%@", from, text]);
}

void mac_clip_watch(int32_t on, const char *folder, const char *except) {
    @autoreleasepool {
        [g_clip invalidate];
        g_clip = nil;
        if (!on) return;
        g_clip_folder = @(folder);
        g_clip_except = [NSSet setWithArray:[@(except) componentsSeparatedByString:@"\n"]];
        [NSFileManager.defaultManager createDirectoryAtPath:g_clip_folder withIntermediateDirectories:YES attributes:nil error:0];
        g_seen = mac_board().changeCount;
        g_clip = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) { clip_look(); }];
        g_clip.tolerance = 0.1;
        [NSRunLoop.mainRunLoop addTimer:g_clip forMode:NSRunLoopCommonModes];
    }
}

static void put(NSArray *objects) {
    if (g_clip) clip_look();
    NSPasteboard *pb = mac_board();
    [pb clearContents];
    [pb writeObjects:objects];
    [pb addTypes:@[ OURS ] owner:nil];
    [pb setData:NSData.data forType:OURS];
    g_seen = pb.changeCount;
}

void mac_clip_text(const char *s, int32_t n) {
    @autoreleasepool { put(@[ string(s, n) ]); }
}

int32_t mac_clip_files(const char *paths) {
    @autoreleasepool {
        NSMutableArray *u = [NSMutableArray array];
        for (NSString *p in [@(paths) componentsSeparatedByString:@"\n"])
            if ([NSFileManager.defaultManager fileExistsAtPath:p]) [u addObject:[NSURL fileURLWithPath:p]];
        if (u.count) put(u);
        return u.count > 0;
    }
}

int32_t mac_clip_image(const char *path) {
    @autoreleasepool {
        NSData *d = [NSData dataWithContentsOfFile:@(path)];
        if (!d) return 0;
        NSPasteboardItem *i = [NSPasteboardItem new];
        [i setData:d forType:NSPasteboardTypePNG];
        put(@[ i ]);
        return 1;
    }
}

int32_t mac_paste(int32_t delay) {
    // In a field for a password the system lets nobody press keys.
    if (IsSecureEventInputEnabled()) return 0;
    if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef) @{(__bridge id)kAXTrustedCheckOptionPrompt : @YES})) return 0;
    NSRunningApplication *to = mac_before();
    pid_t pid = to.processIdentifier;
    NSInteger what = mac_board().changeCount;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        // Not into what came in front in between, and not what was copied since.
        if (mac_board().changeCount != what || to.terminated || IsSecureEventInputEnabled()) return;
        if (to && !mac_panel_visible() && ![NSWorkspace.sharedWorkspace.frontmostApplication isEqual:to]) return;
        CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateCombinedSessionState);
        for (int down = 1; down >= 0; down--) {
            CGEventRef e = CGEventCreateKeyboardEvent(src, kVK_ANSI_V, down);
            CGEventSetFlags(e, kCGEventFlagMaskCommand);
            if (pid && mac_panel_visible()) CGEventPostToPid(pid, e);
            else CGEventPost(kCGHIDEventTap, e);
            CFRelease(e);
        }
        CFRelease(src);
    });
    return 1;
}

// --- keys ------------------------------------------------------------------------------------------------------------------

static NSMutableDictionary<NSNumber *, NSArray<NSNumber *> *> *g_keys; // of each id: key code and modifiers
static NSMutableDictionary<NSNumber *, NSValue *> *g_hot;               // what the system has of them
static pid_t g_held_by;                                                 // the process that records a shortcut: none of them answers

static OSStatus hot(EventHandlerCallRef next, EventRef e, void *data) {
    EventHotKeyID id_;
    GetEventParameter(e, kEventParamDirectObject, typeEventHotKeyID, 0, sizeof id_, 0, &id_);
    mac_post(MAC_HOTKEY, (int32_t)id_.id, nil);
    return noErr;
}

static UInt32 carbon(int32_t mods) {
    return (mods & MAC_CMD ? cmdKey : 0) | (mods & MAC_SHIFT ? shiftKey : 0) | (mods & MAC_OPT ? optionKey : 0) | (mods & MAC_CTRL ? controlKey : 0);
}

static void unbind(NSNumber *id_) {
    NSValue *old = g_hot[id_];
    if (old) UnregisterEventHotKey(old.pointerValue);
    [g_hot removeObjectForKey:id_];
}

static BOOL bind_key(NSNumber *id_) {
    NSArray<NSNumber *> *key = g_keys[id_];
    EventHotKeyRef ref = 0;
    OSStatus no = RegisterEventHotKey(key[0].unsignedIntValue, carbon(key[1].intValue), (EventHotKeyID){'naco', id_.unsignedIntValue}, GetApplicationEventTarget(), 0, &ref);
    if (no || !ref) return NO;
    g_hot[id_] = [NSValue valueWithPointer:ref];
    return YES;
}

int32_t mac_hotkey(int32_t id_, int32_t code, int32_t mods) {
    if (!g_hot) {
        g_keys = [NSMutableDictionary dictionary];
        g_hot = [NSMutableDictionary dictionary];
        EventTypeSpec t = {kEventClassKeyboard, kEventHotKeyPressed};
        InstallApplicationEventHandler(hot, 1, &t, 0, 0);
    }
    unbind(@(id_));
    [g_keys removeObjectForKey:@(id_)];
    if (code < 0) return 1;
    g_keys[@(id_)] = @[ @(code), @(mods) ];
    return g_held_by || bind_key(@(id_));
}

static dispatch_source_t g_holder;

static void hold_keys(pid_t by) {
    if (!g_keys) return; // not the launcher
    if (g_holder) dispatch_source_cancel(g_holder);
    g_held_by = by;
    for (NSNumber *id_ in g_keys) unbind(id_);
    g_holder = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, by, DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    dispatch_source_set_event_handler(g_holder, ^{ let_keys(by); });
    dispatch_resume(g_holder);
    mac_tell(HELD.UTF8String);
}

static void let_keys(pid_t by) {
    if (!by || g_held_by != by) return;
    dispatch_source_cancel(g_holder);
    g_holder = nil;
    g_held_by = 0;
    for (NSNumber *id_ in g_keys)
        if (!g_hot[id_]) bind_key(id_);
}

int32_t mac_spotlight(int32_t set) {
    enum { SPOTLIGHT = 64 }; // its number among the system's shortcuts
    static bool (*on)(uint32_t);
    static CGError (*value)(uint32_t, uint16_t *, uint16_t *, uint32_t *), (*turn)(uint32_t, bool);
    if (!on) {
        void *lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
        if (!lib) return -1;
        value = dlsym(lib, "SLSGetSymbolicHotKeyValue");
        turn = dlsym(lib, "SLSSetSymbolicHotKeyEnabled");
        on = dlsym(lib, "SLSIsSymbolicHotKeyEnabled");
    }
    if (!on || !value || !turn) return -1;
    if (set >= 0 && !turn(SPOTLIGHT, set)) {
        // What it is at the next login.
        CFStringRef domain = CFSTR("com.apple.symbolichotkeys"), key = CFSTR("AppleSymbolicHotKeys");
        NSDictionary *old = CFBridgingRelease(CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:old], *one = [NSMutableDictionary dictionaryWithDictionary:all[@"64"]];
        one[@"enabled"] = set ? @YES : @NO;
        all[@"64"] = one;
        CFPreferencesSetValue(key, (__bridge CFDictionaryRef)all, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        if (!CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) turn(SPOTLIGHT, !set);
    }
    uint16_t letter, code;
    uint32_t f;
    if (!on(SPOTLIGHT) || value(SPOTLIGHT, &letter, &code, &f)) return -1;
    int32_t mods = (f & NSEventModifierFlagCommand ? MAC_CMD : 0) | (f & NSEventModifierFlagShift ? MAC_SHIFT : 0) | (f & NSEventModifierFlagOption ? MAC_OPT : 0) |
                   (f & NSEventModifierFlagControl ? MAC_CTRL : 0);
    return code | mods << 16;
}

int32_t mac_key_taken(int32_t code, int32_t mods) {
    @autoreleasepool {
        if (mac_spotlight(-1) == (code | mods << 16)) return 2;
        CFArrayRef systems = 0;
        BOOL off = NO;
        if (CopySymbolicHotKeys(&systems) == noErr)
            for (NSDictionary *k in (NSArray *)CFBridgingRelease(systems))
                if ([k[(__bridge NSString *)kHISymbolicHotKeyCode] intValue] == code && [k[(__bridge NSString *)kHISymbolicHotKeyModifiers] unsignedIntValue] == carbon(mods)) {
                    if ([k[(__bridge NSString *)kHISymbolicHotKeyEnabled] boolValue]) return 1;
                    off = YES;
                }
        // One that is turned off is free to use, but nobody gets it for itself alone.
        if (off) return 0;
        EventHotKeyRef ref = 0;
        OSStatus no = RegisterEventHotKey((UInt32)code, carbon(mods), (EventHotKeyID){'naco', 0}, GetEventDispatcherTarget(), kEventHotKeyExclusive, &ref);
        if (ref) UnregisterEventHotKey(ref);
        return no == eventHotKeyExistsErr;
    }
}

static NSString *key_name(int code) {
    static NSDictionary *d;
    if (!d)
        d = @{@(kVK_Return) : @"↵", @(kVK_ANSI_KeypadEnter) : @"⌤", @(kVK_Tab) : @"⇥", @(kVK_Space) : @"Space", @(kVK_Delete) : @"⌫", @(kVK_ForwardDelete) : @"⌦",
              @(kVK_Escape) : @"⎋", @(kVK_LeftArrow) : @"←", @(kVK_RightArrow) : @"→", @(kVK_UpArrow) : @"↑", @(kVK_DownArrow) : @"↓", @(kVK_Home) : @"↖",
              @(kVK_End) : @"↘", @(kVK_PageUp) : @"⇞", @(kVK_PageDown) : @"⇟", @(kVK_F1) : @"F1", @(kVK_F2) : @"F2", @(kVK_F3) : @"F3", @(kVK_F4) : @"F4",
              @(kVK_F5) : @"F5", @(kVK_F6) : @"F6", @(kVK_F7) : @"F7", @(kVK_F8) : @"F8", @(kVK_F9) : @"F9", @(kVK_F10) : @"F10", @(kVK_F11) : @"F11",
              @(kVK_F12) : @"F12", @(kVK_F13) : @"F13", @(kVK_F14) : @"F14", @(kVK_F15) : @"F15", @(kVK_F16) : @"F16", @(kVK_F17) : @"F17", @(kVK_F18) : @"F18",
              @(kVK_F19) : @"F19", @(kVK_F20) : @"F20"};
    if (d[@(code)]) return d[@(code)];
    TISInputSourceRef src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    CFDataRef data = src ? TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) : 0;
    UniChar c[4];
    UniCharCount n = 0;
    UInt32 dead = 0;
    if (data)
        UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(data), (UInt16)code, kUCKeyActionDisplay, 0, LMGetKbdType(), kUCKeyTranslateNoDeadKeysBit, &dead, 4, &n, c);
    if (src) CFRelease(src);
    return n ? [NSString stringWithCharacters:c length:n].uppercaseString : @"?";
}

char *mac_key_name(int32_t code) {
    @autoreleasepool { return mac_give(key_name(code)); }
}

BOOL mac_recording;

void mac_record(int32_t on) {
    static id monitor;
    if (!on == !mac_recording) return;
    mac_recording = on != 0;
    mac_tell((on ? HOLD : LET).UTF8String);
    if (!on) {
        [NSEvent removeMonitor:monitor];
        return;
    }
    monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown | NSEventMaskFlagsChanged handler:^NSEvent *(NSEvent *e) {
        NSEventModifierFlags f = e.modifierFlags;
        int m = (f & NSEventModifierFlagCommand ? MAC_CMD : 0) | (f & NSEventModifierFlagShift ? MAC_SHIFT : 0) | (f & NSEventModifierFlagOption ? MAC_OPT : 0) |
                (f & NSEventModifierFlagControl ? MAC_CTRL : 0);
        BOOL alone = e.type == NSEventTypeFlagsChanged;
        mac_post(MAC_KEY, (alone ? 0xffff : e.keyCode) | m << 16, alone ? @"" : key_name(e.keyCode));
        return nil;
    }];
}

// --- the system --------------------------------------------------------------------------------------------------------------

int32_t mac_allowed(int32_t what, int32_t ask) {
    if (what == 0) return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef) @{(__bridge id)kAXTrustedCheckOptionPrompt : @(ask != 0)});
    // macOS 27 has no file of the user's own there, so only the system's can tell.
    NSString *file = @"/Library/Application Support/com.apple.TCC/TCC.db";
    int fd = open([NSHomeDirectory() stringByAppendingString:file].fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) fd = open(file.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd >= 0) close(fd);
    if (fd < 0 && ask) [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"]];
    return fd >= 0;
}

int32_t mac_login_item(int32_t set) {
    if (@available(macOS 13, *)) {
        SMAppService *s = SMAppService.mainAppService;
        if (set == 1) [s registerAndReturnError:0];
        if (set == 0) [s unregisterAndReturnError:0];
        return s.status == SMAppServiceStatusEnabled;
    }
    return 0;
}

// How long before `now`, rounded as Swift's relative style does it, which the model uses: up to hours to the nearest, from days on
// by how many midnights, starts of a week, of a month or of a year lie between.
static NSString *ago(NSDate *when, NSDate *now) {
    NSCalendar *c = NSCalendar.currentCalendar;
    NSDateComponents *far = [c components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitWeekOfMonth | NSCalendarUnitDay fromDate:now toDate:when options:0];
    NSInteger (^starts)(NSCalendarUnit) = ^(NSCalendarUnit u) {
        NSDate *a, *b;
        [c rangeOfUnit:u startDate:&a interval:0 forDate:now];
        [c rangeOfUnit:u startDate:&b interval:0 forDate:when];
        if (u == NSCalendarUnitWeekOfYear) return (NSInteger)lround([b timeIntervalSinceDate:a] / 604800);
        return [[c components:u fromDate:a toDate:b options:0] valueForComponent:u];
    };
    double away = [when timeIntervalSinceDate:now];
    NSInteger minutes = lround(away / 60), hours = lround(away / 3600), months = starts(NSCalendarUnitMonth);
    NSDateComponents *o = [NSDateComponents new];
    if (far.year || (far.month && labs(months) >= 12)) o.year = starts(NSCalendarUnitYear);
    else if (far.month || (far.weekOfMonth && months && labs(starts(NSCalendarUnitWeekOfYear)) >= 4)) o.month = months;
    else if (far.weekOfMonth || (far.day && labs(starts(NSCalendarUnitDay)) >= 7)) o.weekOfMonth = starts(NSCalendarUnitWeekOfYear);
    else if (far.day || labs(hours) >= 24) o.day = starts(NSCalendarUnitDay);
    else if (labs(minutes) >= 60) o.hour = hours;
    else if (fabs(away) >= 59.5) o.minute = minutes;
    else o.second = lround(away);
    NSRelativeDateTimeFormatter *f = [NSRelativeDateTimeFormatter new];
    f.dateTimeStyle = NSRelativeDateTimeFormatterStyleNamed;
    f.locale = mac_locale();
    return [f localizedStringFromDateComponents:o];
}

char *mac_date(double when, int32_t style) {
    @autoreleasepool {
        if (style == 2) return mac_give(ago([NSDate dateWithTimeIntervalSince1970:when], NSDate.date));
        static NSDateFormatter *f[2];
        static NSLocale *of[2];
        if (!f[style] || of[style] != mac_locale()) {
            f[style] = [NSDateFormatter new];
            f[style].locale = of[style] = mac_locale();
            f[style].dateStyle = NSDateFormatterMediumStyle;
            f[style].timeStyle = style ? NSDateFormatterShortStyle : NSDateFormatterMediumStyle;
            f[style].doesRelativeDateFormatting = YES;
        }
        return mac_give([f[style] stringFromDate:[NSDate dateWithTimeIntervalSince1970:when]]);
    }
}

char *mac_bytes(int64_t n) {
    @autoreleasepool {
        // As Swift's byteCount style, which the model uses, writes it. What has words is not left to the formatter: it has no language to be told.
        BOOL zh = [mac_locale().languageCode isEqual:@"zh"];
        if (!n) return mac_give(zh ? @"0 kB" : @"Zero kB");
        if (n < 999) return mac_give([NSString stringWithFormat:zh ? @"%lld字节" : n == 1 ? @"%lld byte" : @"%lld bytes", n]);
        // The formatter rounds a half up, Swift to the even one: kB has no decimals, MB one, what is larger two.
        static const int64_t next[] = {999499, 999949999, 999994999999, 999994999999999};
        int64_t step = 1000;
        for (int i = 0; i < 4 && n >= next[i]; i++) step *= i < 2 ? 100 : 1000;
        int64_t whole = n / step, rest = n % step * 2;
        n = (whole + (rest > step || (rest == step && whole % 2))) * step;
        NSString *s = [NSByteCountFormatter stringFromByteCount:n countStyle:NSByteCountFormatterCountStyleFile];
        for (NSString *space in @[ @"\u00a0", @"\u2006" ]) s = [s stringByReplacingOccurrencesOfString:space withString:@" "];
        return mac_give([s stringByReplacingOccurrencesOfString:@"KB" withString:@"kB"]);
    }
}

char *mac_kind(const char *path) {
    @autoreleasepool {
        UTType *t = nil;
        [[NSURL fileURLWithPath:@(path)] getResourceValue:&t forKey:NSURLContentTypeKey error:0];
        NSString *d = called(t);
        if (d.length) d = [[d substringToIndex:1].localizedUppercaseString stringByAppendingString:[d substringFromIndex:1]];
        return mac_give(d);
    }
}

char *mac_folder(int32_t which) {
    @autoreleasepool {
        if (which == 1) return mac_give(NSHomeDirectory());
        const char *own = getenv("NACOO_HOME");
        NSString *p = own ? @(own) : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/nacoo"];
        [NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:0];
        return mac_give(p);
    }
}
