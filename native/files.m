// files.m: the list of all files, made by a process of its own, and what the system knows of one file
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <Quartz/Quartz.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <fnmatch.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <sys/attr.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>
#import "mac.h"
#import "mac_in.h"

// --- what is listed -------------------------------------------------------------------------------------------------------

typedef struct { char *text; const char *last; size_t n; int path, glob; } rule_t; // last: the name a path must end in, if it is a plain one

typedef struct {
    rule_t *rules;
    int count, hidden, root_count;
    char **roots; // as the disk names them, none inside another
    char *home;
    size_t home_n;
    uint32_t hash; // of all of it: an index made with another is of no use
} rules_t;

static char **lines(const char *s, int *count) {
    char **out = calloc(1, sizeof *out);
    int n = 0;
    while (s && *s) {
        const char *e = strchr(s, '\n') ?: s + strlen(s);
        if (e > s) {
            out = realloc(out, (n + 2) * sizeof *out);
            out[n++] = strndup(s, e - s);
        }
        s = *e ? e + 1 : e;
    }
    *count = n;
    return out;
}

static char *at_home(const char *home, const char *s) {
    char *out;
    if (s[0] == '~' && (s[1] == '/' || !s[1])) asprintf(&out, "%s%s", home, s + 1);
    else out = strdup(s);
    return out;
}

static int under(const char *root, size_t n, const char *path) { return (n == 1 && *root == '/') || (!strncmp(root, path, n) && (path[n] == '/' || !path[n])); }

static rules_t rules_for(const char *roots, const char *ignores, int hidden) {
    rules_t p = {0};
    p.hidden = hidden;
    p.home = realpath(getenv("HOME") ?: "/", 0) ?: strdup("/");
    p.home_n = strlen(p.home);
    p.hash = 2166136261u ^ (uint32_t)hidden;
    for (const char *s = roots; s && *s; s++) p.hash = (p.hash ^ (uint8_t)*s) * 16777619u;
    p.hash = (p.hash ^ 1) * 16777619u;
    for (const char *s = ignores; s && *s; s++) p.hash = (p.hash ^ (uint8_t)*s) * 16777619u;
    char **each = lines(ignores, &p.count);
    p.rules = calloc(p.count + 1, sizeof *p.rules);
    for (int i = 0; i < p.count; i++) {
        rule_t *r = &p.rules[i];
        r->path = strchr(each[i], '/') != 0;
        r->text = at_home(p.home, each[i]);
        r->n = strlen(r->text);
        r->glob = strpbrk(r->text, "*?[") != 0;
        const char *last = strrchr(r->text, '/');
        if (last && last[1] && !strpbrk(last + 1, "*?[\\") && !strpbrk(r->text, "[\\")) r->last = last + 1;
        free(each[i]);
    }
    free(each);
    p.roots = lines(roots, &p.root_count);
    int n = 0;
    for (int i = 0; i < p.root_count; i++) {
        char *full = at_home(p.home, p.roots[i]), *path = realpath(full, 0);
        free(full);
        free(p.roots[i]);
        for (int k = 0; path && k < n; k++) {
            if (under(p.roots[k], strlen(p.roots[k]), path)) { free(path); path = 0; }
            else if (under(path, strlen(path), p.roots[k])) { free(p.roots[k]); p.roots[k--] = p.roots[--n]; }
        }
        if (path) p.roots[n++] = path;
    }
    p.root_count = n;
    return p;
}

// Whether `name` in `folder` is left out.
static int left_out(const rules_t *p, const char *folder, const char *name, size_t n) {
    if (name[0] == '.' && !p->hidden) return 1;
    for (int i = 0; i < p->count; i++) {
        const rule_t *r = &p->rules[i];
        if (!r->path) {
            if (r->glob ? !fnmatch(r->text, name, FNM_CASEFOLD) : r->n == n && !strcasecmp(r->text, name)) return 1;
            continue;
        }
        if (r->last && strcasecmp(r->last, name)) continue;
        char path[PATH_MAX];
        snprintf(path, sizeof path, "%s/%s", folder[1] ? folder : "", name);
        if (!fnmatch(r->text, path, FNM_CASEFOLD)) return 1;
    }
    return 0;
}

// How likely something in this folder is meant: 2 the user's own, 1 elsewhere or hidden, 0 the system's and inside of bundles.
static int likely(const rules_t *p, const char *path) {
    static const char *system[] = {"System", "Library", "usr", "private", "bin", "sbin", "opt", "cores", "dev", "var", "etc", "tmp", "Volumes"};
    static const char *bundles[] = {"app", "appex", "framework", "bundle", "plugin", "kext", "xpc", "photoslibrary"};
    int best = 1;
    const char *rest = path;
    if (under(p->home, p->home_n, path)) {
        best = 2;
        rest = path + p->home_n;
        static const char *clouds[] = {"/Library/CloudStorage", "/Library/Mobile Documents/com~apple~CloudDocs"};
        int cloud = 0;
        for (int i = 0; i < 2; i++)
            if (under(clouds[i], strlen(clouds[i]), rest)) { rest += strlen(clouds[i]); cloud = 1; break; }
        if (!cloud && under("/Library", 8, rest)) return 0;
    } else {
        size_t n = strcspn(path + 1, "/");
        for (size_t i = 0; i < sizeof system / sizeof *system; i++)
            if (strlen(system[i]) == n && !strncmp(system[i], path + 1, n)) return 0;
    }
    while (*rest) {
        while (*rest == '/') rest++;
        size_t n = strcspn(rest, "/");
        if (!n) break;
        if (*rest == '.' && best > 1) best = 1;
        const char *dot = rest + n;
        while (dot > rest && dot[-1] != '.') dot--;
        size_t e = rest + n - dot;
        if (dot > rest)
            for (size_t i = 0; i < sizeof bundles / sizeof *bundles; i++)
                if (strlen(bundles[i]) == e && !strncasecmp(bundles[i], dot, e)) return 0;
        rest += n;
    }
    return best;
}

// --- the list -------------------------------------------------------------------------------------------------------------

enum { FOLDER = 1, DEAD = 128, NOBODY = 0xffffffffu };

static struct {
    uint32_t *name, *parent, *mtime;
    uint8_t *flags;
    uint32_t n, room;
    char *text; // every name once, each with a zero after it
    uint32_t text_n, text_room;
    uint32_t *at; // of each name in `text`
    uint32_t names, names_room;
    uint32_t *slots, slot_mask; // name + 1 by its hash
} g;

static uint32_t hash_of(const char *s, size_t n) {
    uint64_t h = 14695981039346656037ull;
    for (size_t i = 0; i < n; i++) h = (h ^ (uint8_t)s[i]) * 1099511628211ull;
    return (uint32_t)(h ^ h >> 32);
}

static uint32_t name_of(const char *s, size_t n) {
    if (g.names * 2 >= g.slot_mask) {
        uint32_t size = g.slot_mask ? (g.slot_mask + 1) * 2 : 1 << 16;
        free(g.slots);
        g.slots = calloc(size, 4);
        g.slot_mask = size - 1;
        for (uint32_t i = 0; i < g.names; i++) {
            uint32_t h = hash_of(g.text + g.at[i], strlen(g.text + g.at[i])) & g.slot_mask;
            while (g.slots[h]) h = (h + 1) & g.slot_mask;
            g.slots[h] = i + 1;
        }
    }
    uint32_t h = hash_of(s, n) & g.slot_mask;
    for (; g.slots[h]; h = (h + 1) & g.slot_mask) {
        const char *t = g.text + g.at[g.slots[h] - 1];
        if (!strncmp(t, s, n) && !t[n]) return g.slots[h] - 1;
    }
    if (g.text_n + n + 1 > g.text_room) g.text = realloc(g.text, g.text_room = (g.text_room + (uint32_t)n) * 2 + 65536);
    if (g.names == g.names_room) g.at = realloc(g.at, 4 * (size_t)(g.names_room = g.names_room * 2 + 4096));
    memcpy(g.text + g.text_n, s, n);
    g.text[g.text_n + n] = 0;
    g.at[g.names] = g.text_n;
    g.text_n += n + 1;
    g.slots[h] = ++g.names;
    return g.names - 1;
}

static uint32_t entry(uint32_t name, uint32_t parent, uint32_t mtime, uint8_t flags) {
    if (g.n == g.room) {
        g.room = g.room * 2 + 65536;
        g.name = realloc(g.name, 4 * (size_t)g.room);
        g.parent = realloc(g.parent, 4 * (size_t)g.room);
        g.mtime = realloc(g.mtime, 4 * (size_t)g.room);
        g.flags = realloc(g.flags, g.room);
    }
    g.name[g.n] = name;
    g.parent[g.n] = parent == NOBODY ? g.n : parent;
    g.mtime[g.n] = mtime;
    g.flags[g.n] = flags;
    return g.n++;
}

// What kind a name is, by its extension: 1 document, 2 image, 3 audio, 4 video, 5 archive; 8 more for a folder that is a package.
static int kind_of(const char *name, int folder) {
    static struct { char ext[14]; uint8_t folder, kind; } seen[4096];
    static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER;
    const char *dot = strrchr(name, '.');
    if (!dot || dot == name || !dot[1] || strlen(dot + 1) > 13) return 0;
    char ext[14] = {0};
    for (int i = 0; dot[1 + i]; i++) ext[i] = (char)tolower((uint8_t)dot[1 + i]);
    pthread_mutex_lock(&m);
    uint32_t h = (hash_of(ext, strlen(ext)) + folder) & 4095;
    for (int tries = 0; seen[h].ext[0] && tries < 64; tries++, h = (h + 1) & 4095)
        if (seen[h].folder == folder && !strcmp(seen[h].ext, ext)) {
            int k = seen[h].kind;
            pthread_mutex_unlock(&m);
            return k;
        }
    int k = 0;
    @autoreleasepool {
        UTType *t = folder ? [UTType typeWithFilenameExtension:@(ext) conformingToType:UTTypePackage] : [UTType typeWithFilenameExtension:@(ext)];
        if (folder && !t.declared) t = nil;
        if (folder && t) k = 8;
        if ([t conformsToType:UTTypeText] || [t conformsToType:UTTypeCompositeContent] || [t conformsToType:UTTypeSpreadsheet] ||
            [t conformsToType:UTTypePresentation] || [t conformsToType:UTTypePDF]) k |= 1;
        else if ([t conformsToType:UTTypeImage]) k |= 2;
        else if ([t conformsToType:UTTypeAudio]) k |= 3;
        else if ([t conformsToType:UTTypeMovie]) k |= 4;
        else if ([t conformsToType:UTTypeArchive]) k |= 5;
    }
    memcpy(seen[h].ext, ext, sizeof ext);
    seen[h].folder = (uint8_t)folder;
    seen[h].kind = (uint8_t)k;
    pthread_mutex_unlock(&m);
    return k;
}

static uint8_t flags_of(const char *name, int folder, int prior) {
    int k = kind_of(name, folder);
    return (uint8_t)((folder && !(k & 8) ? FOLDER : 0) | prior << 1 | (k & 7) << 3);
}

// --- reading the disk -----------------------------------------------------------------------------------------------------

typedef struct { uint32_t at, mtime; uint8_t folder; } item_t;
typedef struct { char *text; size_t text_n, text_room; item_t *items; int n, room; } listing_t;

static int list(const rules_t *p, const char *folder, char *buf, size_t size, listing_t *out) {
    out->text_n = 0;
    out->n = 0;
    int fd = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return 0;
    struct attrlist want = {.bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_ERROR | ATTR_CMN_OBJTYPE | ATTR_CMN_MODTIME, .dirattr = ATTR_DIR_MOUNTSTATUS};
    int ok = 1;
    for (;;) {
        int count = getattrlistbulk(fd, &want, buf, size, 0);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) ok = 0;
        if (count <= 0) break;
        for (char *r = buf; count--; r += *(uint32_t *)r) {
            attribute_set_t got;
            memcpy(&got, r + 4, sizeof got);
            char *f = r + 4 + sizeof got;
            if (got.commonattr & ATTR_CMN_ERROR) f += 4;
            if (!(got.commonattr & ATTR_CMN_NAME)) continue;
            attrreference_t ref;
            memcpy(&ref, f, sizeof ref);
            const char *name = f + ref.attr_dataoffset;
            size_t n = ref.attr_length - 1;
            f += sizeof ref;
            uint32_t type = 0;
            if (got.commonattr & ATTR_CMN_OBJTYPE) { memcpy(&type, f, 4); f += 4; }
            struct timespec t = {0};
            if (got.commonattr & ATTR_CMN_MODTIME) { memcpy(&t, f, sizeof t); f += sizeof t; }
            // Another disk, or /System/Volumes/Data, which has all there is a second time.
            if (got.dirattr & ATTR_DIR_MOUNTSTATUS) {
                uint32_t status;
                memcpy(&status, f, 4);
                if (status & (DIR_MNTSTATUS_MNTPOINT | DIR_MNTSTATUS_TRIGGER)) continue;
            }
            if (!n || left_out(p, folder, name, n)) continue;
            if (out->text_n + n + 1 > out->text_room) out->text = realloc(out->text, out->text_room = (out->text_room + n) * 2 + 4096);
            if (out->n == out->room) out->items = realloc(out->items, sizeof(item_t) * (out->room = out->room * 2 + 64));
            memcpy(out->text + out->text_n, name, n + 1);
            out->items[out->n++] = (item_t){(uint32_t)out->text_n, t.tv_sec < 0 ? 0 : (uint32_t)MIN(t.tv_sec, UINT32_MAX), type == VDIR};
            out->text_n += n + 1;
        }
    }
    close(fd);
    return ok;
}

typedef struct { uint32_t id; char *path; } todo_t;
static todo_t *g_todo;
static int g_todo_n, g_todo_room, g_busy;
static pthread_mutex_t g_m = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_more = PTHREAD_COND_INITIALIZER;

static void todo(uint32_t id, char *path) {
    if (g_todo_n == g_todo_room) g_todo = realloc(g_todo, sizeof *g_todo * (g_todo_room = g_todo_room * 2 + 1024));
    g_todo[g_todo_n++] = (todo_t){id, path};
}

static char *join(const char *folder, const char *name) {
    char *s;
    asprintf(&s, "%s/%s", folder[1] ? folder : "", name);
    return s;
}

static void *reader(void *arg) {
    const rules_t *p = arg;
    enum { SIZE = 256 * 1024 };
    char *buf = malloc(SIZE);
    listing_t l = {0};
    uint8_t *flags = 0;
    char **paths = 0;
    int room = 0;
    // Files that are only in the cloud are listed, not fetched.
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
    pthread_mutex_lock(&g_m);
    for (;;) {
        while (!g_todo_n && g_busy) pthread_cond_wait(&g_more, &g_m);
        if (!g_todo_n) break;
        todo_t t = g_todo[--g_todo_n];
        g_busy++;
        pthread_mutex_unlock(&g_m);
        list(p, t.path, buf, SIZE, &l);
        if (l.n > room) {
            room = l.n * 2;
            flags = realloc(flags, room);
            paths = realloc(paths, sizeof *paths * room);
        }
        int own = likely(p, t.path), folders = 0;
        for (int i = 0; i < l.n; i++) {
            const char *name = l.text + l.items[i].at;
            paths[i] = l.items[i].folder ? join(t.path, name) : 0;
            folders += l.items[i].folder;
            flags[i] = flags_of(name, l.items[i].folder, paths[i] ? likely(p, paths[i]) : name[0] == '.' ? MIN(own, 1) : own);
        }
        pthread_mutex_lock(&g_m);
        for (int i = 0; i < l.n; i++) {
            const char *name = l.text + l.items[i].at;
            uint32_t id = entry(name_of(name, strlen(name)), t.id, l.items[i].mtime, flags[i]);
            if (paths[i]) todo(id, paths[i]);
        }
        free(t.path);
        g_busy--;
        if (folders || !g_busy) pthread_cond_broadcast(&g_more);
    }
    pthread_cond_broadcast(&g_more);
    pthread_mutex_unlock(&g_m);
    free(buf);
    free(l.text);
    free(l.items);
    free(flags);
    free(paths);
    return 0;
}

static void read_all(const rules_t *p) {
    pthread_t t[6];
    for (int i = 0; i < 6; i++) pthread_create(&t[i], 0, reader, (void *)p);
    for (int i = 0; i < 6; i++) pthread_join(t[i], 0);
}

// --- the file -------------------------------------------------------------------------------------------------------------

typedef struct { char magic[4]; uint32_t names, entries, name_bytes, fold_bytes, own; double made; } head_t;

static uint64_t mask_of(const char *s, size_t n) {
    uint64_t m = 0;
    for (size_t i = 0; i < n; i++) {
        uint8_t c = (uint8_t)s[i];
        m |= 1ull << (c >= 'a' && c <= 'z' ? c - 'a' : c >= '0' && c <= '9' ? 26 + c - '0' : c < 128 ? 36 + c % 12 : 48 + c % 16);
    }
    return m;
}

// Folded as mac_fold does it, which is slow and only needed for what is not plain.
static char *folded(const char *s, size_t n, char *small, size_t room) {
    if (n < room) {
        size_t i = 0;
        for (; i < n && (uint8_t)s[i] < 128; i++) small[i] = (char)(s[i] >= 'A' && s[i] <= 'Z' ? s[i] + 32 : s[i]);
        small[i] = 0;
        if (i == n) return small;
    }
    return mac_fold(s, (int32_t)n);
}

static int save(const char *out, uint32_t own, uint64_t event) {
    for (uint32_t i = 0; i < g.n; i++)
        if (g.flags[g.parent[i]] & DEAD) g.flags[i] |= DEAD;
    uint32_t *to = malloc(4 * (size_t)g.n + 4), *name = calloc(g.names + 1, 4), n = 0, names = 0;
    for (uint32_t i = 0; i < g.n; i++) {
        if (g.flags[i] & DEAD) continue;
        to[i] = n;
        g.parent[n] = to[g.parent[i]];
        g.mtime[n] = g.mtime[i];
        g.flags[n] = g.flags[i];
        if (!name[g.name[i]]) name[g.name[i]] = ++names;
        g.name[n++] = name[g.name[i]] - 1;
    }
    uint32_t *order = malloc(4 * (size_t)names + 4), *name_at = malloc(4 * (size_t)names + 4), *fold_at = malloc(4 * (size_t)names + 4);
    uint64_t *mask = malloc(8 * (size_t)names + 8);
    for (uint32_t i = 0; i < g.names; i++) if (name[i]) order[name[i] - 1] = i;
    char *text = malloc(g.text_n + 1), *fold = malloc(g.text_n * 3 + 16);
    size_t fold_room = g.text_n * 3 + 16;
    uint32_t a = 0, b = 0;
    char small[256];
    for (uint32_t i = 0; i < names; i++) {
        const char *s = g.text + g.at[order[i]];
        size_t l = strlen(s);
        name_at[i] = a;
        fold_at[i] = b;
        memcpy(text + a, s, l);
        a += l;
        char *f = folded(s, l, small, sizeof small);
        size_t fl = strlen(f);
        if (b + fl > fold_room) fold = realloc(fold, fold_room = (b + fl) * 2);
        memcpy(fold + b, f, fl);
        mask[i] = mask_of(f, fl);
        b += fl;
        if (f != small) free(f);
    }
    name_at[names] = a;
    fold_at[names] = b;
    char part[PATH_MAX];
    snprintf(part, sizeof part, "%s.part", out);
    FILE *f = fopen(part, "w");
    if (!f) return 0;
    head_t h = {{'N', 'K', 'I', '1'}, names, n, a, b, own, CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970};
    fwrite(&h, sizeof h, 1, f);
    fwrite(name_at, 4, names + 1, f);
    fwrite(fold_at, 4, names + 1, f);
    fwrite(mask, 8, names, f);
    fwrite(g.name, 4, n, f);
    fwrite(g.parent, 4, n, f);
    fwrite(g.mtime, 4, n, f);
    fwrite(g.flags, 1, n, f);
    fwrite("\0\0\0", 1, -n & 3, f);
    fwrite(text, 1, a, f);
    fwrite(fold, 1, b, f);
    fwrite(&event, 8, 1, f);
    int ok = !ferror(f);
    ok = !fclose(f) && ok;
    return ok && !rename(part, out);
}

static uint64_t event_of(const char *out, uint32_t own) {
    int64_t n;
    const uint8_t *m = mac_map(out, &n);
    uint64_t e = 0;
    if (m && n > (int64_t)sizeof(head_t) + 8 && !memcmp(m, "NKI1", 4) && ((head_t *)m)->own == own) memcpy(&e, m + n - 8, 8);
    mac_unmap(m, n);
    return e;
}

// The index that is there, to change it.
static int load(const char *out, uint32_t own) {
    int64_t n;
    const uint8_t *m = mac_map(out, &n);
    const head_t *h = (const head_t *)m;
    if (!m || n < (int64_t)sizeof *h || memcmp(h->magic, "NKI1", 4) || h->own != own) return 0;
    const uint32_t *name_at = (const uint32_t *)(h + 1), *fold_at = name_at + h->names + 1;
    const uint32_t *name = (const uint32_t *)((const uint64_t *)(fold_at + h->names + 1) + h->names), *parent = name + h->entries, *mtime = parent + h->entries;
    const uint8_t *flags = (const uint8_t *)(mtime + h->entries);
    const char *text = (const char *)flags + ((h->entries + 3) & ~3u);
    if (text + h->name_bytes + h->fold_bytes + 8 != (const char *)m + n) return 0;
    for (uint32_t i = 0; i < h->names; i++) name_of(text + name_at[i], name_at[i + 1] - name_at[i]);
    for (uint32_t i = 0; i < h->entries; i++) entry(name[i], parent[i] == i ? NOBODY : parent[i], mtime[i], flags[i]);
    mac_unmap(m, n);
    return 1;
}

// Reads the folders in `changed` again, one level each: what is new in them is read whole.
static void read_changed(const rules_t *p, char **changed, int count) {
    uint32_t n = g.n, *first = malloc(4 * (size_t)n + 4), *next = malloc(4 * (size_t)n + 4);
    memset(first, 0xff, 4 * (size_t)n);
    for (uint32_t i = n; i--;) {
        if (g.parent[i] == i) continue;
        next[i] = first[g.parent[i]];
        first[g.parent[i]] = i;
    }
    enum { SIZE = 256 * 1024 };
    char *buf = malloc(SIZE);
    listing_t l = {0};
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
    for (int c = 0; c < count; c++) {
        char *path = changed[c];
        size_t len = strlen(path);
        while (len > 1 && path[len - 1] == '/') path[--len] = 0;
        uint32_t at = NOBODY;
        const char *rest = 0;
        for (uint32_t i = 0; i < n && g.parent[i] == i; i++) { // the roots come first
            const char *root = g.text + g.at[g.name[i]];
            size_t rn = strlen(root);
            if (under(root, rn, path)) { at = i; rest = path + (rn == 1 ? 0 : rn); break; }
        }
        while (at != NOBODY && *rest) {
            while (*rest == '/') rest++;
            size_t k = strcspn(rest, "/");
            if (!k) break;
            uint32_t kid = first[at];
            for (; kid != NOBODY; kid = next[kid]) {
                const char *s = g.text + g.at[g.name[kid]];
                if (!(g.flags[kid] & DEAD) && !strncmp(s, rest, k) && !s[k]) break;
            }
            at = kid;
            rest += k;
        }
        if (at == NOBODY) continue;
        if (!list(p, path, buf, SIZE, &l)) l.n = 0;
        // What stays is found by its name; the rest is gone or new.
        uint32_t *here = malloc(4 * (size_t)l.n + 4);
        for (int i = 0; i < l.n; i++) here[i] = name_of(l.text + l.items[i].at, strlen(l.text + l.items[i].at));
        NSMutableDictionary *by = [NSMutableDictionary dictionaryWithCapacity:l.n];
        for (int i = 0; i < l.n; i++) by[@(here[i])] = @(i);
        for (uint32_t kid = first[at]; kid != NOBODY; kid = next[kid]) {
            if (g.flags[kid] & DEAD) continue;
            NSNumber *i = by[@(g.name[kid])];
            if (!i) { g.flags[kid] |= DEAD; continue; }
            g.mtime[kid] = l.items[i.intValue].mtime;
            [by removeObjectForKey:@(g.name[kid])];
        }
        int own = likely(p, path);
        for (NSNumber *key in by) {
            item_t it = l.items[[by[key] intValue]];
            const char *name = l.text + it.at;
            char *full = join(path, name);
            uint32_t id = entry(key.unsignedIntValue, at, it.mtime, flags_of(name, it.folder, it.folder ? likely(p, full) : name[0] == '.' ? MIN(own, 1) : own));
            if (it.folder) todo(id, full); else free(full);
        }
        free(here);
    }
    if (g_todo_n) read_all(p);
}

// nacoo --mac-walk out hidden roots ignores [changed]; `changed`: a file with the last event's number and folders, one on a line
int32_t mac_helper(int32_t argc, char **argv) {
    if (argc < 6 || strcmp(argv[1], "--mac-walk")) return 0;
    @autoreleasepool {
        setpriority(PRIO_PROCESS, 0, 5);
        const char *out = argv[2];
        rules_t p = rules_for(argv[4], argv[5], atoi(argv[3]));
        uint64_t event = FSEventsGetCurrentEventId();
        int count = 0;
        char **changed = 0;
        if (argc > 6) {
            NSString *s = [NSString stringWithContentsOfFile:@(argv[6]) encoding:NSUTF8StringEncoding error:nil];
            changed = lines(s.UTF8String, &count);
            unlink(argv[6]);
        }
        if (count > 0 && load(out, p.hash)) {
            event = strtoull(changed[0], 0, 10);
            read_changed(&p, changed + 1, count - 1);
        } else {
            int readable = 0;
            for (int i = 0; i < p.root_count; i++) {
                const char *path = p.roots[i];
                if (access(path, R_OK)) continue;
                readable++;
                todo(entry(name_of(path, strlen(path)), NOBODY, 0, (uint8_t)(FOLDER | likely(&p, path) << 1)), strdup(path));
            }
            if (!readable) exit(3);
            read_all(&p);
        }
        exit(save(out, p.hash, event) ? 0 : 4);
    }
    return 1;
}

// --- keeping it right -----------------------------------------------------------------------------------------------------

static dispatch_queue_t files_queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("nacoo.files", dispatch_queue_attr_make_with_qos_class(0, QOS_CLASS_UTILITY, 0)); });
    return q;
}

// All of these belong to the queue.
static NSTask *g_task;
static FSEventStreamRef g_stream;
static rules_t g_policy;
static NSMutableSet<NSString *> *g_changed;
static uint64_t g_event;
static int g_told, g_lost; // g_lost: more happened than we know, all must be read

static int matters(const char *path) {
    char at[PATH_MAX];
    strlcpy(at, path, sizeof at);
    size_t n = strlen(at), from = 0;
    while (n > 1 && at[n - 1] == '/') at[--n] = 0;
    for (int i = 0; i < g_policy.root_count; i++)
        if (under(g_policy.roots[i], strlen(g_policy.roots[i]), at)) from = strlen(g_policy.roots[i]);
    if (!from) return 0;
    if (from >= n) return 1;
    for (char *s = at + from + (from > 1); *s;) {
        char *e = strchr(s, '/');
        if (e) *e = 0;
        s[-1] = 0;
        int out = left_out(&g_policy, at[0] ? at : "/", s, strlen(s));
        s[-1] = '/';
        if (out) return 0;
        if (!e) break;
        *e = '/';
        s = e + 1;
    }
    return 1;
}

static void changed(ConstFSEventStreamRef s, void *x, size_t n, void *paths, const FSEventStreamEventFlags *flags, const FSEventStreamEventId *ids) {
    int before = (int)g_changed.count + g_lost;
    for (size_t i = 0; i < n; i++) {
        g_event = MAX(g_event, ids[i]);
        if (flags[i] & kFSEventStreamEventFlagHistoryDone) continue;
        const char *path = ((char **)paths)[i];
        if (flags[i] & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagEventIdsWrapped)) {
            if (matters(path)) g_lost = 1;
        } else if (!g_lost && matters(path)) [g_changed addObject:@(path)];
    }
    if (g_changed.count > 4000) g_lost = 1;
    if ((int)g_changed.count + g_lost > before && !g_told) {
        g_told = 1;
        mac_post(MAC_CHANGED, 0, nil);
    }
}

void mac_watch(const char *roots, const char *ignores, int32_t hidden, const char *out) {
    NSString *r = roots ? @(roots) : nil, *i = @(ignores ?: ""), *o = @(out ?: "");
    dispatch_async(files_queue(), ^{
        if (g_stream) {
            FSEventStreamStop(g_stream);
            FSEventStreamInvalidate(g_stream);
            FSEventStreamRelease(g_stream);
            g_stream = 0;
        }
        g_changed = [NSMutableSet set];
        g_told = g_lost = 0;
        if (!r) return;
        g_policy = rules_for(r.UTF8String, i.UTF8String, hidden);
        g_event = event_of(o.UTF8String, g_policy.hash) ?: FSEventsGetCurrentEventId();
        NSMutableArray *paths = [NSMutableArray array];
        for (int k = 0; k < g_policy.root_count; k++) [paths addObject:@(g_policy.roots[k])];
        g_stream = FSEventStreamCreate(0, changed, 0, (__bridge CFArrayRef)paths, g_event, 2, kFSEventStreamCreateFlagWatchRoot);
        if (!g_stream) return;
        FSEventStreamSetDispatchQueue(g_stream, files_queue());
        FSEventStreamStart(g_stream);
    });
}

void mac_walk(const char *roots, const char *ignores, int32_t hidden, const char *out) {
    NSString *r = @(roots), *i = @(ignores ?: ""), *o = @(out);
    dispatch_async(files_queue(), ^{
        rules_t p = rules_for(r.UTF8String, i.UTF8String, hidden);
        int same = g_stream && g_policy.hash == p.hash;
        if (g_task.running) {
            // What the one that runs was told is lost with it.
            if (same && !g_changed.count && !g_lost) return;
            g_task.terminationHandler = nil;
            [g_task terminate];
            g_lost = 1;
        }
        char me[PATH_MAX];
        uint32_t size = sizeof me;
        _NSGetExecutablePath(me, &size);
        NSMutableArray *args = [@[ @"--mac-walk", o, hidden ? @"1" : @"0", r, i ] mutableCopy];
        if (same && !g_lost && event_of(o.UTF8String, p.hash)) {
            NSString *list = [o stringByAppendingString:@".changed"];
            NSString *text = [NSString stringWithFormat:@"%llu\n%@\n", g_event, [g_changed.allObjects componentsJoinedByString:@"\n"]];
            [text writeToFile:list atomically:YES encoding:NSUTF8StringEncoding error:nil];
            [args addObject:list];
        }
        [g_changed removeAllObjects];
        g_told = g_lost = 0;
        NSTask *t = [NSTask new];
        t.executableURL = [NSURL fileURLWithPath:@(me)];
        t.arguments = args;
        t.qualityOfService = NSQualityOfServiceUtility;
        t.terminationHandler = ^(NSTask *done) {
            int64_t n;
            const uint8_t *m = done.terminationStatus ? 0 : mac_map(o.UTF8String, &n);
            int count = m ? (int)((const head_t *)m)->entries : -1;
            if (m) mac_unmap(m, n);
            if (count < 0) dispatch_async(files_queue(), ^{ g_lost = 1; });
            mac_post(MAC_INDEXED, count, nil);
        };
        g_task = [t launchAndReturnError:nil] ? t : nil;
        if (!g_task) mac_post(MAC_INDEXED, -1, nil);
    });
}

const uint8_t *mac_map(const char *path, int64_t *n) {
    *n = 0;
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    struct stat st;
    if (fd < 0) return 0;
    void *m = fstat(fd, &st) || !S_ISREG(st.st_mode) || !st.st_size ? MAP_FAILED : mmap(0, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (m == MAP_FAILED) return 0;
    *n = st.st_size;
    return m;
}

void mac_unmap(const uint8_t *p, int64_t n) {
    if (p) munmap((void *)p, n);
}

// --- one file -------------------------------------------------------------------------------------------------------------

char *mac_facts(const char *path) {
    @autoreleasepool {
        NSURL *u = [NSURL fileURLWithPath:@(path)];
        NSDictionary *v = [u resourceValuesForKeys:@[ NSURLIsDirectoryKey, NSURLIsPackageKey, NSURLFileSizeKey, NSURLCreationDateKey,
            NSURLContentModificationDateKey, NSURLLocalizedTypeDescriptionKey ] error:nil];
        if (!v) return mac_give(@"-");
        BOOL folder = [v[NSURLIsDirectoryKey] boolValue], package = [v[NSURLIsPackageKey] boolValue];
        return mac_give([NSString stringWithFormat:@"%@\t%lld\t%lld\t%lld\t%@", package ? @"p" : folder ? @"d" : @"f", [v[NSURLFileSizeKey] longLongValue],
            (long long)[v[NSURLCreationDateKey] timeIntervalSince1970], (long long)[v[NSURLContentModificationDateKey] timeIntervalSince1970],
            v[NSURLLocalizedTypeDescriptionKey] ?: @""]);
    }
}

static NSMutableDictionary<NSString *, id> *g_thumbs;

// Each is taken when the program hears of it, so there are never more than it asked for.
static void thumb(NSString *p, id i) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!g_thumbs) g_thumbs = [NSMutableDictionary dictionary];
        if (i) g_thumbs[p] = i;
        mac_post(MAC_READY, i != nil, p);
    });
}

void mac_thumb(const char *path, float w, float h, int32_t own) {
    @autoreleasepool {
        NSString *p = @(path);
        if (own) {
            // Of the picture of a screen a small one takes 5 MB to make and a large one 18: three small ones at a time, or one large.
            enum { SMALL = 3 };
            static NSOperationQueue *queue;
            static int larges; // asked for and not there yet
            if (!queue) {
                queue = [NSOperationQueue new];
                queue.maxConcurrentOperationCount = SMALL;
                queue.qualityOfService = NSQualityOfServiceUserInitiated;
            }
            NSOperation *o = [NSBlockOperation blockOperationWithBlock:^{ thumb(p, CFBridgingRelease(mac_decoded(p.UTF8String, w, h))); }];
            if (w > 100) {
                // What is looked at first; the one before is looked at no more.
                static __weak NSOperation *before;
                before.queuePriority = NSOperationQueuePriorityLow;
                o.queuePriority = NSOperationQueuePriorityHigh;
                before = o;
                larges++;
                queue.maxConcurrentOperationCount = 1;
                o.completionBlock = ^{ dispatch_async(dispatch_get_main_queue(), ^{ if (!--larges) queue.maxConcurrentOperationCount = SMALL; }); };
            }
            [queue addOperation:o];
            return;
        }
        QLThumbnailGenerationRequest *r = [[QLThumbnailGenerationRequest alloc] initWithFileAtURL:[NSURL fileURLWithPath:p] size:CGSizeMake(w, h) scale:2
                                                                            representationTypes:QLThumbnailGenerationRequestRepresentationTypeThumbnail];
        [QLThumbnailGenerator.sharedGenerator generateBestRepresentationForRequest:r completionHandler:^(QLThumbnailRepresentation *t, NSError *e) {
            thumb(p, t ? (__bridge id)t.CGImage : nil);
        }];
    }
}

int32_t mac_thumb_take(const char *path, mac_img *out) {
    memset(out, 0, sizeof *out);
    NSString *p = @(path);
    id i = g_thumbs[p];
    if (!i) return 0;
    mac_pixels((__bridge CGImageRef)i, out);
    [g_thumbs removeObjectForKey:p];
    return 1;
}

@interface NacooLook : NSObject <QLPreviewPanelDataSource, QLPreviewPanelDelegate, NSDraggingSource, NSSharingServicePickerDelegate>
@property(strong) NSURL *file;
@end
@implementation NacooLook
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)p { return self.file ? 1 : 0; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)p previewItemAtIndex:(NSInteger)i { return self.file; }
- (BOOL)previewPanel:(QLPreviewPanel *)p handleEvent:(NSEvent *)e {
    if (e.type != NSEventTypeKeyDown || !(e.modifierFlags & NSEventModifierFlagCommand) || ![e.charactersIgnoringModifiers.lowercaseString isEqualToString:@"y"]) return NO;
    if (!e.isARepeat) [p close];
    return YES;
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)s sourceOperationMaskForDraggingContext:(NSDraggingContext)c { return NSDragOperationCopy | NSDragOperationGeneric; }
@end

static NacooLook *look(void) {
    static NacooLook *l;
    return l ?: (l = [NacooLook new]);
}

// The panel's class. Its framework brings 250 libraries with it, so it is loaded when it is first asked for.
static Class g_preview;

void mac_quick_look(const char *path) {
    @autoreleasepool {
        if (!path) {
            if (mac_quick_looking()) [[g_preview sharedPreviewPanel] close];
            return;
        }
        look().file = [NSURL fileURLWithPath:@(path)];
        if (!g_preview) {
            dlopen("/System/Library/Frameworks/Quartz.framework/Quartz", RTLD_LAZY);
            g_preview = NSClassFromString(@"QLPreviewPanel");
        }
        QLPreviewPanel *p = [g_preview sharedPreviewPanel];
        p.dataSource = look();
        p.delegate = look();
        p.level = NSModalPanelWindowLevel + 2;
        [p reloadData];
        [p makeKeyAndOrderFront:nil];
    }
}

int32_t mac_quick_looking(void) { return g_preview && [g_preview sharedPreviewPanelExists] && [g_preview sharedPreviewPanel].visible; }

void mac_share(const char *path, float x, float y, float w, float h) {
    @autoreleasepool {
        NSView *v = NSApp.keyWindow.contentView;
        if (!v) return;
        NSRect r = NSMakeRect(x, v.flipped ? y : v.bounds.size.height - y - h, w, h);
        static NSSharingServicePicker *p;
        p = [[NSSharingServicePicker alloc] initWithItems:@[ [NSURL fileURLWithPath:@(path)] ]];
        [p showRelativeToRect:r ofView:v preferredEdge:NSMaxXEdge];
    }
}

void mac_drag_out(const char *paths) {
    @autoreleasepool {
        NSEvent *e = NSApp.currentEvent;
        NSView *v = e.window.contentView;
        if (!v) return;
        NSPoint at = [v convertPoint:e.locationInWindow fromView:nil];
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *p in [@(paths) componentsSeparatedByString:@"\n"]) {
            if (!p.length) continue;
            NSDraggingItem *i = [[NSDraggingItem alloc] initWithPasteboardWriter:[NSURL fileURLWithPath:p]];
            NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:p];
            [i setDraggingFrame:NSMakeRect(at.x - 16, at.y - 16, 32, 32) contents:icon];
            [items addObject:i];
        }
        if (items.count) [v beginDraggingSessionWithItems:items event:e source:look()];
    }
}
