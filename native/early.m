// early.m: the pictures of the first frame, made on other threads while the system makes the window
//
// The launcher shows nearly the same at every start. What it asks for until its panel comes is written down, and the next start
// makes these pictures before they are asked for. What does not fit any more is made when it is asked for, as always.
// The glyphs that the engine draws stand among them, as an entry of a kind that is not made here (own_text.x).
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#include <pthread.h>
#import "mac.h"
#import "mac_in.h"

@interface NacooAsk : NSObject
@end
@implementation NacooAsk
- (void)shown:(CADisplayLink *)link {
}
@end

void mac_warm(void) {
    dispatch_queue_t aside = dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0);
    // What NSApplication waits for on its way: the connection to the window server, the program's entry in the list of those that run,
    // the modes of the display, the system's look. Each is made once in a process, by whoever asks first.
    dispatch_async(aside, ^{
        ProcessSerialNumber me;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        GetCurrentProcess(&me);
#pragma clang diagnostic pop
        CFArrayRef modes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), NULL);
        if (modes) CFRelease(modes);
    });
    dispatch_async(aside, ^{ [NSAppearance appearanceNamed:NSAppearanceNameAqua]; });
    dispatch_async(aside, ^{ (void)MTLCopyAllDevices(); });
    // The main thread would wait for the connection in a moment. What AppKit finds out for the first view of all needs none.
    (void)[[NSView alloc] initWithFrame:NSZeroRect];
    // The glass asks this of the display; AppKit answers once there is an application.
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        dispatch_async(aside, ^{ [NSScreen.screens.firstObject displayLinkWithTarget:[NacooAsk new] selector:@selector(shown:)]; });
    }];
}

enum { MOST = 400, FORM = 0x6e6b3031 }; // the form changes with mac_ask
enum { WAITING, MAKING, MADE, GONE };

typedef struct {
    mac_ask ask;
    const char *s;
    int32_t n, state;
    mac_img img;
} early_t;

static early_t *g_all;
static int g_n, g_next;
static NSData *g_read;       // what the start before wrote down; the texts of g_all are in it
static NSMutableData *g_now; // what this one asks for; none before the start and after the panel came
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_made = PTHREAD_COND_INITIALIZER;

static NSString *file(void) {
    char *folder = mac_folder(0);
    NSString *p = [@(folder) stringByAppendingPathComponent:@"early"];
    mac_free(folder);
    return p;
}

void mac_early_read(void) {
    int32_t form = FORM;
    g_now = [NSMutableData dataWithBytes:&form length:sizeof form];
    g_read = [NSData dataWithContentsOfFile:file()];
    const char *p = g_read.bytes, *end = p + g_read.length;
    if (g_read.length < sizeof form || memcmp(p, &form, sizeof form)) return;
    p += sizeof form;
    g_all = calloc(MOST, sizeof *g_all);
    while (g_n < MOST && end - p >= (ptrdiff_t)(sizeof(mac_ask) + 4)) {
        early_t *e = g_all + g_n;
        memcpy(&e->ask, p, sizeof e->ask);
        memcpy(&e->n, p + sizeof e->ask, 4);
        p += sizeof e->ask + 4;
        if (e->n < 0 || end - p <= e->n || p[e->n]) break; // each text ends with a 0
        e->s = p;
        p += e->n + 1;
        g_n++;
    }
}

static void make(early_t *e) {
    const mac_ask *a = &e->ask;
    if (a->kind == MAC_ASK_TEXT) mac_text(e->s, e->n, a->size, a->weight, a->flags, a->more, a->color, &e->img);
    else if (a->kind == MAC_ASK_SYMBOL) mac_symbol(e->s, a->size, a->weight, a->flags, a->more, a->color, &e->img);
    else if (a->kind == MAC_ASK_TILE) mac_tile(e->s, a->color, a->other, a->size, a->more, &e->img);
    else if (a->kind == MAC_ASK_ICON) mac_icon(e->s, a->size, &e->img);
}

static void make_all(void) {
    pthread_mutex_lock(&g_lock);
    while (g_next < g_n) {
        early_t *e = g_all + g_next++;
        if (e->state != WAITING) continue;
        e->state = MAKING;
        pthread_mutex_unlock(&g_lock);
        make(e);
        pthread_mutex_lock(&g_lock);
        e->state = g_now ? MADE : GONE;
        if (!g_now) mac_room_free(e->img.rgba);
        pthread_cond_broadcast(&g_made);
    }
    pthread_mutex_unlock(&g_lock);
}

void mac_early_start(void) {
    static BOOL started;
    if (started || !g_n) return;
    started = YES;
    for (int i = 0; i < 3; i++) dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{ make_all(); });
}

int mac_early(const mac_ask *a, const char *s, int32_t n, mac_img *out) {
    if (!pthread_main_np() || !g_now) return 0;
    if (g_now.length < 65536) { // it may be days until the panel comes, and there is the HUD
        [g_now appendBytes:a length:sizeof *a];
        [g_now appendBytes:&n length:4];
        [g_now appendBytes:s length:n];
        [g_now appendBytes:"" length:1];
    }
    int got = 0;
    pthread_mutex_lock(&g_lock);
    for (int i = 0; i < g_n; i++) {
        early_t *e = g_all + i;
        if (e->state == GONE || e->n != n || memcmp(&e->ask, a, sizeof *a) || memcmp(e->s, s, n)) continue;
        while (e->state == MAKING) pthread_cond_wait(&g_made, &g_lock);
        got = e->state == MADE;
        if (got) *out = e->img;
        e->state = GONE;
        break;
    }
    pthread_mutex_unlock(&g_lock);
    return got;
}

void mac_early_end(void) {
    if (!g_now) return;
    NSData *now = g_now, *before = g_read;
    pthread_mutex_lock(&g_lock);
    g_now = nil;
    g_next = g_n;
    for (int i = 0; i < g_n; i++)
        if (g_all[i].state == MADE) mac_room_free(g_all[i].img.rgba);
    pthread_mutex_unlock(&g_lock);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        if (![now isEqualToData:before]) [now writeToFile:file() atomically:YES];
    });
}
