// kept.m: pictures that take the system long, kept on disk: the icons of apps, symbols on their own and on tiles, and emoji
//
// The program lets go of its pictures when the panel goes, and the system makes each anew in up to 2 ms: it scales the icon, or
// unpacks the picture in the font. Here they are packed one after the other in one file and are read back in some 20 µs. The file
// says which macOS and which nacoo it is from, and starts over with another one or when it is full.
#import <AppKit/AppKit.h>
#include <compression.h>
#include <fcntl.h>
#include <libproc.h>
#include <pthread.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#import "mac.h"
#import "mac_in.h"

enum { MARK = 0x316b706e, MOST = 24 << 20, NAME = 1024, APART = 10 }; // APART: seconds

typedef struct {
    char form[8], system[24];
    int64_t program, size; // when the program was made, and how large it is
} head_t;

// Before each picture; its name and its packed pixels follow. The last one of a name is the one that counts.
typedef struct {
    uint32_t mark, sum; // of all that follows
    mac_ask ask;
    int32_t n, packed;
    uint64_t of;       // the file it is the icon of, as it was then
    uint32_t when, sure; // when it was drawn, and whether it came out the same later on
    int32_t w, h;
    float x, y, width, height;
} rec_t;

typedef struct {
    uint64_t hash; // 0: nothing here
    uint32_t at, size;
} place_t;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER; // for all of these
static int g_file = -1, g_opened, g_writes;
static uint32_t g_end;
static place_t *g_places;
static uint32_t g_room, g_count;

static uint64_t mix(uint64_t h, const void *p, size_t n) {
    for (const uint8_t *b = p; n--; b++) h = (h ^ *b) * 0x100000001b3;
    return h ^ h >> 29;
}

static uint64_t hash_of(const mac_ask *a, const char *s, int32_t n) { return mix(mix(0xcbf29ce484222325, a, sizeof *a), s, n) | 1; }

static uint32_t sum_of(const rec_t *r, size_t size) {
    uint64_t h = 0x9e3779b97f4a7c15;
    const uint8_t *p = (const uint8_t *)&r->ask, *end = (const uint8_t *)r + size;
    for (uint64_t v; p + 8 <= end; p += 8) {
        memcpy(&v, p, 8);
        h = (h ^ v) * 0xff51afd7ed558ccd;
        h ^= h >> 32;
    }
    return (uint32_t)mix(h, p, end - p);
}

static size_t size_of(const rec_t *r) { return sizeof *r + (size_t)r->n + (size_t)r->packed; }

static BOOL sound(const rec_t *r, size_t left) {
    return left >= sizeof *r && r->mark == MARK && r->n >= 0 && r->n <= NAME && r->packed > 0 && r->packed < MOST && size_of(r) <= left && r->w > 0 &&
           r->h > 0 && r->w <= 4096 && r->h <= 4096;
}

static place_t *place(uint64_t hash) {
    uint32_t i = (uint32_t)(hash >> 20) & (g_room - 1);
    while (g_places[i].hash && g_places[i].hash != hash) i = (i + 1) & (g_room - 1);
    return g_places + i;
}

static void put(uint64_t hash, uint32_t at, uint32_t size) {
    if ((g_count + 1) * 2 > g_room) {
        place_t *old = g_places;
        uint32_t n = g_room;
        g_room = n ? n * 2 : 1024;
        g_places = calloc(g_room, sizeof *g_places);
        for (uint32_t i = 0; i < n; i++)
            if (old[i].hash) *place(old[i].hash) = old[i];
        free(old);
    }
    place_t *p = place(hash);
    g_count += !p->hash;
    *p = (place_t){hash, at, size};
}

// Opens the file and finds what is in it. Only one process writes; the settings read what the launcher has written.
static void open_file(void) {
    g_opened = 1;
    char *folder = mac_folder(0), path[1024];
    snprintf(path, sizeof path, "%s/drawn", folder);
    mac_free(folder);
    head_t now = {"nkpic 1"}, was = {0};
    size_t len = sizeof now.system - 1;
    char program[PROC_PIDPATHINFO_MAXSIZE];
    struct stat s;
    if (sysctlbyname("kern.osversion", now.system, &len, 0, 0) || proc_pidpath(getpid(), program, sizeof program) <= 0 || stat(program, &s)) return;
    now.program = s.st_mtime;
    now.size = s.st_size;
    int f = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (f < 0) return;
    g_writes = !flock(f, LOCK_EX | LOCK_NB);
    fstat(f, &s);
    BOOL good = pread(f, &was, sizeof was, 0) == sizeof was && !memcmp(&was, &now, sizeof now);
    if (!good || s.st_size > MOST - (1 << 20)) {
        if (!g_writes || ftruncate(f, 0) || pwrite(f, &now, sizeof now, 0) != sizeof now) {
            close(f);
            return;
        }
        s.st_size = sizeof now;
    }
    g_file = f;
    g_end = sizeof now;
    if (s.st_size == g_end) return;
    const char *all = mmap(0, s.st_size, PROT_READ, MAP_SHARED, f, 0);
    if (all == MAP_FAILED) return;
    for (rec_t r; s.st_size - g_end >= (off_t)sizeof r; g_end += size_of(&r)) {
        memcpy(&r, all + g_end, sizeof r);
        if (!sound(&r, s.st_size - g_end)) break; // cut off while it was written: the next one goes here
        put(hash_of(&r.ask, all + g_end + sizeof r, r.n), g_end, (uint32_t)size_of(&r));
    }
    munmap((void *)all, s.st_size);
    if (g_writes) ftruncate(f, g_end);
}

// The record of that name, to be freed, or null.
static rec_t *read_rec(const mac_ask *a, const char *s, int32_t n) {
    uint64_t hash = hash_of(a, s, n);
    pthread_mutex_lock(&g_lock);
    if (!g_opened) open_file();
    place_t p = g_room && g_file >= 0 ? *place(hash) : (place_t){0};
    pthread_mutex_unlock(&g_lock);
    if (!p.hash) return 0;
    rec_t *r = malloc(p.size);
    if (r && pread(g_file, r, p.size, p.at) == p.size && sound(r, p.size) && size_of(r) == p.size && r->sum == sum_of(r, p.size) && r->n == n &&
        !memcmp(&r->ask, a, sizeof *a) && !memcmp(r + 1, s, n))
        return r;
    free(r);
    return 0;
}

static uint8_t *unpacked(const rec_t *r) {
    size_t n = (size_t)r->w * r->h * 4;
    uint8_t *px = mac_room(n);
    if (px && compression_decode_buffer(px, n, (const uint8_t *)(r + 1) + r->n, r->packed, 0, COMPRESSION_LZ4) == n) return px;
    mac_room_free(px);
    return 0;
}

int mac_kept(const mac_ask *a, const char *s, int32_t n, uint64_t of, mac_img *out) {
    if (n > NAME) return 0;
    rec_t *r = read_rec(a, s, n);
    uint8_t *px = r && r->sure && r->of == of ? unpacked(r) : 0;
    if (px) *out = (mac_img){px, r->w, r->h, r->x, r->y, r->width, r->height};
    free(r);
    return px != 0;
}

static void write_rec(const mac_ask *a, const char *s, int32_t n, uint64_t of, const mac_img *i) {
    uint32_t now = (uint32_t)time(0);
    size_t bytes = (size_t)i->w * i->h * 4;
    BOOL sure = !of;
    if (of) {
        rec_t *was = read_rec(a, s, n);
        uint8_t *px = was && was->of == of && was->w == i->w && was->h == i->h ? unpacked(was) : 0;
        BOOL same = px && !memcmp(px, i->rgba, bytes), done = same && (was->sure || now - was->when < APART);
        mac_room_free(px);
        free(was);
        if (done) return;
        sure = same;
    }
    size_t most = bytes + bytes / 128 + 256;
    rec_t *r = calloc(1, sizeof *r + n + most);
    if (!r) return;
    *r = (rec_t){MARK, 0, *a, n, 0, of, now, sure, i->w, i->h, i->x, i->y, i->width, i->height};
    memcpy(r + 1, s, n);
    r->packed = (int32_t)compression_encode_buffer((uint8_t *)(r + 1) + n, most, i->rgba, bytes, 0, COMPRESSION_LZ4);
    if (r->packed) {
        size_t size = size_of(r);
        r->sum = sum_of(r, size);
        // Only this queue writes, and moves the end.
        if (g_end + size <= MOST && pwrite(g_file, r, size, g_end) == (ssize_t)size) {
            pthread_mutex_lock(&g_lock);
            put(hash_of(a, s, n), g_end, (uint32_t)size);
            g_end += size;
            pthread_mutex_unlock(&g_lock);
        }
    }
    free(r);
}

void mac_keep(const mac_ask *a, const char *s, int32_t n, uint64_t of, const mac_img *made) {
    if (!g_writes || g_file < 0 || n > NAME || !made->rgba || made->w <= 0 || made->h <= 0) return;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("kept", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    size_t bytes = (size_t)made->w * made->h * 4;
    mac_ask ask = *a;
    mac_img i = *made;
    char *name = malloc(n + 1);
    i.rgba = mac_room(bytes);
    if (name && i.rgba) {
        memcpy(name, s, n);
        memcpy(i.rgba, made->rgba, bytes);
        dispatch_async(queue, ^{
            write_rec(&ask, name, n, of, &i);
            mac_room_free(i.rgba);
            free(name);
        });
        return;
    }
    mac_room_free(i.rgba);
    free(name);
}

uint64_t mac_app_as_it_is(const char *path) {
    size_t len = strlen(path);
    if (len < 5 || len > 900 || strcmp(path + len - 4, ".app")) return 0;
    uint64_t h = 0xcbf29ce484222325;
    static const char *const parts[] = {"", "/Contents/Info.plist", "/Contents/Resources"};
    for (int i = 0; i < 3; i++) {
        char part[1024];
        struct stat s;
        snprintf(part, sizeof part, "%s%s", path, parts[i]);
        if (stat(part, &s)) {
            if (!i) return 0;
            memset(&s, 0, sizeof s);
        }
        h = mix(h, &s.st_ino, sizeof s.st_ino);
        h = mix(h, &s.st_mtimespec, sizeof s.st_mtimespec);
    }
    // The style of icons that is set for all apps.
    @autoreleasepool {
        for (NSString *key in @[ @"AppleIconAppearanceTheme", @"AppleIconAppearanceTintColor", @"AppleIconAppearanceCustomTintColor", @"AppleAccentColor" ]) {
            id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, kCFPreferencesAnyApplication));
            const char *t = [v description].UTF8String ?: "";
            h = mix(h, t, strlen(t) + 1);
        }
    }
    int32_t dark = mac_dark();
    return mix(h, &dark, sizeof dark) | 1;
}
