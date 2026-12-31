// index.m: the list of all files: how the disk is read into it, and what news of some folders comes to
#import <CoreServices/CoreServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <fnmatch.h>
#include <pthread.h>
#include <sys/attr.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>
#import "index.h"
#import "mac.h"

// --- what is listed -------------------------------------------------------------------------------------------------------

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

rules_t index_rules(const char *roots, const char *ignores, int hidden) {
    rules_t p = {0};
    p.hidden = hidden;
    p.home = realpath(getenv("HOME") ?: "/", 0) ?: strdup("/");
    p.home_n = strlen(p.home);
    p.hash = 2166136264u ^ (uint32_t)hidden; // another start than in the lists that had packages as files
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

int index_wants(const rules_t *p, const char *path) {
    char at[PATH_MAX];
    size_t n = strlcpy(at, path, sizeof at), from = 0;
    if (n >= sizeof at) return 0;
    for (int i = 0; i < p->root_count; i++) {
        if (under(at, n, p->roots[i])) return 2;
        if (under(p->roots[i], strlen(p->roots[i]), at)) from = strlen(p->roots[i]);
    }
    if (!from) return 0;
    for (char *s = at + from + (from > 1); *s;) {
        char *e = strchr(s, '/');
        if (e) *e = 0;
        s[-1] = 0;
        int out = left_out(p, at[0] ? at : "/", s, strlen(s));
        s[-1] = '/';
        if (out) return 0;
        if (!e) break;
        *e = '/';
        s = e + 1;
    }
    return 1;
}

// --- the list -------------------------------------------------------------------------------------------------------------

enum { FOLDER = 1, OWN = 4, DEAD = 64, AWAY = INDEX_AWAY, NOBODY = 0xffffffffu }; // DEAD: gone from the table, and all that is in it

static struct {
    uint32_t *name, *parent, *mtime, *first, *next; // first: what is in it, one after the other by next
    uint8_t *flags;
    uint32_t n, room, most;
    char *text; // every name once, each with a zero after it
    uint32_t text_n, text_room;
    uint32_t *at; // of each name in `text`
    uint32_t names, names_room;
    uint32_t *slots, slot_mask; // name + 1 by its hash
} g = {.most = UINT32_MAX};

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
        g.first = realloc(g.first, 4 * (size_t)g.room);
        g.next = realloc(g.next, 4 * (size_t)g.room);
        g.flags = realloc(g.flags, g.room);
    }
    g.name[g.n] = name;
    g.parent[g.n] = parent == NOBODY ? g.n : parent;
    g.mtime[g.n] = mtime;
    g.flags[g.n] = flags;
    g.first[g.n] = NOBODY;
    if (parent != NOBODY) {
        g.next[g.n] = g.first[parent];
        g.first[parent] = g.n;
    }
    return g.n++;
}

// What kind a name is, by its extension: 1 document, 2 image, 3 audio, 4 video, 5 archive, 6 a package that is none of these, 7 both 1 and 2.
// An SVG is that.
static int kind_of(const char *name, int folder) {
    static struct { char ext[30]; uint8_t folder, kind; } seen[4096];
    static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER;
    const char *dot = strrchr(name, '.');
    if (!dot || dot == name || !dot[1] || strlen(dot + 1) > 29) return 0;
    char ext[30] = {0};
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
        int image = [t conformsToType:UTTypeImage];
        if ([t conformsToType:UTTypeText] || [t conformsToType:UTTypeCompositeContent] || [t conformsToType:UTTypeSpreadsheet] ||
            [t conformsToType:UTTypePresentation] || [t conformsToType:UTTypePDF]) k = image ? 7 : 1;
        else if (image) k = 2;
        else if ([t conformsToType:UTTypeAudio]) k = 3;
        else if ([t conformsToType:UTTypeMovie]) k = 4;
        else if ([t conformsToType:UTTypeArchive]) k = 5;
        else if (folder && t) k = 6;
    }
    memcpy(seen[h].ext, ext, sizeof ext);
    seen[h].folder = (uint8_t)folder;
    seen[h].kind = (uint8_t)k;
    pthread_mutex_unlock(&m);
    return k;
}

uint8_t index_flags(const char *name, int folder) { return (uint8_t)((folder ? FOLDER : 0) | kind_of(name, folder) << 3); }

static char *join(const char *folder, const char *name) {
    char *s;
    asprintf(&s, "%s/%s", folder[1] ? folder : "", name);
    return s;
}

// The flags of `name` in a folder of which `own` tells how likely it is; `path` is for a folder's own, else 0.
static uint8_t flags_in(const rules_t *p, const char *folder, int own, const char *name, int is_folder, char **path) {
    *path = is_folder ? join(folder, name) : 0;
    return (uint8_t)(index_flags(name, is_folder) | (*path ? likely(p, *path) : name[0] == '.' ? MIN(own, 1) : own) << 1);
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

static void *reader(void *arg) {
    const rules_t *p = arg;
    enum { SIZE = 256 * 1024 };
    char *buf = malloc(SIZE);
    listing_t l = {0};
    uint8_t *flags = 0;
    char **paths = 0;
    int room = 0;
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
            flags[i] = flags_in(p, t.path, own, name, l.items[i].folder, &paths[i]);
            folders += l.items[i].folder;
        }
        pthread_mutex_lock(&g_m);
        for (int i = 0; i < l.n; i++) {
            const char *name = l.text + l.items[i].at;
            uint32_t id = entry(name_of(name, strlen(name)), t.id, l.items[i].mtime, flags[i]);
            if (paths[i]) todo(id, paths[i]);
        }
        while (g.n > g.most && g_todo_n) free(g_todo[--g_todo_n].path);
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

// Files that are only in the cloud are listed, not fetched.
static int from_cloud(int how) {
    int was = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD);
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, how);
    return was;
}

static void *one_of_many(void *arg) {
    from_cloud(IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
    return reader(arg);
}

// --- the form it is kept in -----------------------------------------------------------------------------------------------

part_t index_part(uint8_t *at, int64_t n) {
    part_t x = {0};
    const head_t *h = (const head_t *)at;
    if (!at || n < (int64_t)sizeof *h || memcmp(h->magic, "NKI1", 4)) return x;
    size_t names = h->names, entries = h->entries;
    x.name_at = (const uint32_t *)(h + 1);
    x.fold_at = x.name_at + names + 1;
    x.name = (const uint32_t *)((const uint64_t *)(x.fold_at + names + 1) + names);
    x.parent = x.name + entries;
    x.mtime = x.parent + entries;
    x.flags = (uint8_t *)(x.mtime + entries);
    x.text = (const char *)x.flags + ((entries + 3) & ~(size_t)3);
    x.folded = x.text + h->name_bytes;
    if (x.folded + h->fold_bytes + 8 != (const char *)at + n) return (part_t){0};
    while (x.roots < entries && x.parent[x.roots] == x.roots) x.roots++;
    x.head = h;
    x.at = at;
    x.n = n;
    return x;
}

uint64_t index_event(const part_t *x) {
    uint64_t e;
    memcpy(&e, x->at + x->n - 8, 8);
    return e;
}

static uint64_t mask_of(const char *s, size_t n) {
    uint64_t m = 0;
    for (size_t i = 0; i < n; i++) {
        uint8_t c = (uint8_t)s[i];
        m |= 1ull << (c >= 'a' && c <= 'z' ? c - 'a' : c >= '0' && c <= '9' ? 26 + c - '0' : c < 128 ? 36 + c % 12 : 48 + c % 16);
    }
    return m;
}

// Folded as mac_fold_name does it, which is slow and only needed for what is not plain.
static char *folded(const char *s, size_t n, char *small, size_t room) {
    if (n < room) {
        size_t i = 0;
        for (; i < n && (uint8_t)s[i] < 128; i++) small[i] = (char)(s[i] >= 'A' && s[i] <= 'Z' ? s[i] + 32 : s[i]);
        small[i] = 0;
        if (i == n) return small;
    }
    return mac_fold_name(s, (int32_t)n);
}

// Writes the table, the entries sorted by their parents: first the roots, then what is in the first, and so on. A folder that is only there
// for what is in it goes with the last of that. The names of `before` are the first in the table: they are folded there. How many are written.
static uint32_t save(FILE *f, uint32_t own, uint64_t event, const part_t *before) {
    uint32_t n = 0, names = 0, *order = malloc(4 * (size_t)g.n + 4), *v = malloc(4 * (size_t)g.n + 4), *id = calloc(g.names + 1, 4);
    for (uint32_t i = g.n; i--;) {
        if (!(g.flags[i] & AWAY)) continue;
        uint32_t k = g.first[i];
        while (k != NOBODY && g.flags[k] & DEAD) k = g.next[k];
        if (k == NOBODY) g.flags[i] |= DEAD;
    }
    for (uint32_t i = 0; i < g.n; i++)
        if (g.parent[i] == i && !(g.flags[i] & DEAD)) { v[n] = n; order[n++] = i; }
    for (uint32_t i = 0; i < n; i++)
        for (uint32_t k = g.first[order[i]]; k != NOBODY; k = g.next[k])
            if (!(g.flags[k] & DEAD)) { v[n] = i; order[n++] = k; }
    free(g.first);
    free(g.next);
    g.first = g.next = 0;
    size_t bytes = 0;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t *to = &id[g.name[order[i]]];
        if (*to) continue;
        *to = ++names;
        bytes += strlen(g.text + g.at[g.name[order[i]]]);
    }
    uint32_t *from = malloc(4 * (size_t)names + 4), *name_at = malloc(4 * (size_t)names + 4), *fold_at = malloc(4 * (size_t)names + 4);
    uint64_t *mask = malloc(8 * (size_t)names + 8);
    for (uint32_t i = 0; i < g.names; i++) if (id[i]) from[id[i] - 1] = i;
    char *text = malloc(bytes + 1), *fold = malloc(bytes * 3 + 1), small[256]; // no folded name is longer than three times its own
    uint32_t a = 0, b = 0;
    for (uint32_t i = 0; i < names; i++) {
        const char *s = g.text + g.at[from[i]];
        size_t l = strlen(s), fl;
        name_at[i] = a;
        fold_at[i] = b;
        memcpy(text + a, s, l);
        a += l;
        if (before && before->at && from[i] < before->head->names) {
            const uint32_t *at = before->fold_at + from[i];
            memcpy(fold + b, before->folded + at[0], fl = at[1] - at[0]);
        } else {
            char *t = folded(s, l, small, sizeof small);
            fl = MIN(strlen(t), l * 3);
            memcpy(fold + b, t, fl);
            if (t != small) free(t);
        }
        mask[i] = mask_of(fold + b, fl);
        b += fl;
    }
    name_at[names] = a;
    fold_at[names] = b;
    head_t h = {{'N', 'K', 'I', '1'}, names, n, a, b, own, CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970};
    fwrite(&h, sizeof h, 1, f);
    fwrite(name_at, 4, names + 1, f);
    fwrite(fold_at, 4, names + 1, f);
    fwrite(mask, 8, names, f);
    uint32_t *up = v;
    v = malloc(4 * (size_t)n + 4);
    for (uint32_t i = 0; i < n; i++) v[i] = id[g.name[order[i]]] - 1;
    fwrite(v, 4, n, f);
    fwrite(up, 4, n, f);
    for (uint32_t i = 0; i < n; i++) v[i] = g.mtime[order[i]];
    fwrite(v, 4, n, f);
    for (uint32_t i = 0; i < n; i++) ((uint8_t *)v)[i] = g.flags[order[i]];
    fwrite(v, 1, n, f);
    fwrite("\0\0\0", 1, -n & 3, f);
    fwrite(text, 1, a, f);
    fwrite(fold, 1, b, f);
    fwrite(&event, 8, 1, f);
    for (int i = 0; i < 10; i++) free((void *[]){order, v, up, id, from, name_at, fold_at, mask, text, fold}[i]);
    return n;
}

static uint32_t g_roots_n;

uint32_t index_seen(void) {
    pthread_mutex_lock(&g_m);
    uint32_t n = g.n - g_roots_n;
    pthread_mutex_unlock(&g_m);
    return n;
}

int index_make(const rules_t *p, const char *out) {
    uint64_t event = FSEventsGetCurrentEventId();
    int readable = 0;
    for (int i = 0; i < p->root_count; i++) {
        const char *path = p->roots[i];
        if (access(path, R_OK)) continue;
        readable++;
        g_roots_n++;
        todo(entry(name_of(path, strlen(path)), NOBODY, 0, (uint8_t)(FOLDER | likely(p, path) << 1)), strdup(path));
    }
    if (!readable) return INDEX_NO_ROOTS;
    pthread_t t[6];
    for (int i = 0; i < 6; i++) pthread_create(&t[i], 0, one_of_many, (void *)p);
    for (int i = 0; i < 6; i++) pthread_join(t[i], 0);
    // Without the launcher nobody waits for it, and the next one may be at it already.
    if (getppid() == 1) return 4;
    char part[PATH_MAX];
    snprintf(part, sizeof part, "%s.part", out);
    FILE *f = fopen(part, "w");
    if (!f) return 4;
    save(f, p->hash, event, 0);
    int ok = !ferror(f);
    ok = !fclose(f) && ok;
    return ok && !rename(part, out) ? 0 : 4;
}

// --- what is new ----------------------------------------------------------------------------------------------------------

static news_t g_news;
static uint32_t g_gone_room;
static uint8_t *g_gone; // a bit for each entry of the file: what goes with this news
static int g_new; // the table is another than before

// The first entry of the file that is in `folder` or in one after it.
static uint32_t inside(const part_t *x, uint32_t folder) {
    uint32_t a = x->roots, b = x->head->entries;
    while (a < b) {
        uint32_t m = a + (b - a) / 2;
        if (x->parent[m] < folder) a = m + 1; else b = m;
    }
    return a;
}

// An entry of the file and all that is in it go: each level of that stands together.
static void lose(const part_t *x, uint32_t i) {
    g_new = 1;
    for (uint32_t a = i, b = i + 1; a < b;) {
        if (g_news.count && g_news.gone[g_news.count - 1].to == a) g_news.gone[g_news.count - 1].to = b;
        else {
            if (g_news.count == g_gone_room) g_news.gone = realloc(g_news.gone, sizeof(range_t) * (g_gone_room = g_gone_room * 2 + 16));
            g_news.gone[g_news.count++] = (range_t){a, b};
        }
        for (uint32_t k = a; k < b; k++) g_gone[k / 8] |= 1 << k % 8;
        uint32_t from = inside(x, a);
        b = inside(x, b);
        a = from;
    }
}

static int is_gone(const part_t *x, uint32_t i) { return x->flags[i] & AWAY || g_gone[i / 8] >> i % 8 & 1; }

static const char *name_in(const part_t *x, uint32_t i, size_t *n) {
    const uint32_t *at = x->name_at + x->name[i];
    *n = at[1] - at[0];
    return x->text + at[0];
}

static uint32_t file_kid(const part_t *x, uint32_t folder, const char *s, size_t n) {
    for (uint32_t i = inside(x, folder), end = inside(x, folder + 1); i < end; i++) {
        size_t l;
        const char *t = name_in(x, i, &l);
        if (l == n && !memcmp(s, t, n) && !is_gone(x, i)) return i;
    }
    return NOBODY;
}

static int is_named(uint32_t i, const char *s, size_t n) {
    const char *t = g.text + g.at[g.name[i]];
    return !strncmp(t, s, n) && !t[n];
}

static uint32_t table_kid(uint32_t folder, const char *s, size_t n) {
    uint32_t k = g.first[folder];
    while (k != NOBODY && (g.flags[k] & DEAD || !is_named(k, s, n))) k = g.next[k];
    return k;
}

static uint32_t table_root(const char *s, size_t n) {
    for (uint32_t i = 0; i < g.n; i++)
        if (g.parent[i] == i && is_named(i, s, n)) return i;
    return NOBODY;
}

// The folder of the table that stands for one of the file, for what came in it.
static uint32_t stand_in(const part_t *x, uint32_t i) {
    size_t n;
    const char *s = name_in(x, i, &n);
    int root = x->parent[i] == i;
    uint32_t up = root ? NOBODY : stand_in(x, x->parent[i]), k = root ? table_root(s, n) : table_kid(up, s, n);
    return k != NOBODY ? k : entry(name_of(s, n), up, 0, x->flags[i] | AWAY);
}

// Where the folder at `path` is in the file and in the table; 0 when it is in neither.
static int find(const part_t *x, const char *path, uint32_t *in_file, uint32_t *in_table) {
    uint32_t a = 0;
    size_t n = 0;
    const char *s = 0;
    while (a < x->roots && !under(s = name_in(x, a, &n), n, path)) a++;
    if (a == x->roots) return 0;
    uint32_t b = table_root(s, n);
    for (const char *rest = path + (n > 1 ? n : 0); *(rest += strspn(rest, "/")); rest += n) {
        n = strcspn(rest, "/");
        if (a != NOBODY) a = file_kid(x, a, rest, n);
        if (b != NOBODY) b = table_kid(b, rest, n);
        if (a == NOBODY && b == NOBODY) return 0;
    }
    *in_file = a;
    *in_table = b;
    return 1;
}

// Reads one folder again.
static void look_again(const rules_t *p, const part_t *x, const char *path, char *buf, size_t size, listing_t *l) {
    uint32_t a, b;
    if (!find(x, path, &a, &b)) return;
    if (!list(p, path, buf, size, l)) l->n = 0;
    uint32_t mask = 15;
    while (mask < (uint32_t)l->n * 2) mask = mask * 2 + 1;
    uint32_t *slots = calloc(mask + 1, 4); // item + 1 by the hash of its name
    uint8_t *flags = malloc(l->n + 1); // DEAD: it is known
    char **paths = malloc(sizeof *paths * (l->n + 1));
    int own = likely(p, path);
    for (int i = 0; i < l->n; i++) {
        const char *s = l->text + l->items[i].at;
        flags[i] = flags_in(p, path, own, s, l->items[i].folder, &paths[i]);
        uint32_t h = hash_of(s, strlen(s)) & mask;
        while (slots[h]) h = (h + 1) & mask;
        slots[h] = i + 1;
    }
    // The item of a name if it is of the same kind still, or -1.
    int (^same)(const char *, size_t, uint8_t) = ^(const char *s, size_t n, uint8_t kind) {
        for (uint32_t h = hash_of(s, n) & mask; slots[h]; h = (h + 1) & mask) {
            int i = (int)slots[h] - 1;
            const char *t = l->text + l->items[i].at;
            if (!strncmp(t, s, n) && !t[n]) return flags[i] == kind ? i : -1;
        }
        return -1;
    };
    for (uint32_t k = a == NOBODY ? 0 : inside(x, a), end = a == NOBODY ? 0 : inside(x, a + 1); k < end; k++) {
        if (is_gone(x, k)) continue;
        size_t n;
        const char *s = name_in(x, k, &n);
        int i = same(s, n, x->flags[k]);
        // When it changed counts for the user's own files: the last of them are shown.
        if (i >= 0 && ((flags[i] & (OWN | FOLDER)) != OWN || l->items[i].mtime == x->mtime[k])) { flags[i] |= DEAD; continue; }
        lose(x, k);
        uint32_t t = b == NOBODY ? NOBODY : table_kid(b, s, n);
        if (t != NOBODY) g.flags[t] |= DEAD;
    }
    for (uint32_t k = b == NOBODY ? NOBODY : g.first[b]; k != NOBODY; k = g.next[k]) {
        if (g.flags[k] & (DEAD | AWAY)) continue;
        const char *s = g.text + g.at[g.name[k]];
        int i = same(s, strlen(s), g.flags[k]);
        if (i < 0) { g.flags[k] |= DEAD; g_new = 1; continue; }
        if ((flags[i] & (OWN | FOLDER)) == OWN && g.mtime[k] != l->items[i].mtime) { g.mtime[k] = l->items[i].mtime; g_new = 1; }
        flags[i] |= DEAD;
    }
    for (int i = 0; i < l->n; i++) {
        if (flags[i] & DEAD) { free(paths[i]); continue; }
        if (b == NOBODY) b = stand_in(x, a);
        const char *s = l->text + l->items[i].at;
        uint32_t id = entry(name_of(s, strlen(s)), b, l->items[i].mtime, flags[i]);
        if (paths[i]) todo(id, paths[i]);
        g_new = 1;
    }
    free(slots);
    free(flags);
    free(paths);
    if (g_todo_n) reader((void *)p);
}

// Reads one folder again and all that is in it, as if it had just come.
static void look_through(const rules_t *p, const part_t *x, const char *path) {
    uint32_t a, b;
    if (!find(x, path, &a, &b) || (a != NOBODY && a < x->roots)) return;
    int there = !access(path, F_OK);
    size_t n;
    const char *s = a == NOBODY ? 0 : name_in(x, a, &n);
    uint32_t up = a == NOBODY ? g.parent[b] : there ? stand_in(x, x->parent[a]) : NOBODY;
    uint32_t name = a == NOBODY ? g.name[b] : there ? name_of(s, n) : 0, mtime = a == NOBODY ? g.mtime[b] : x->mtime[a];
    uint8_t flags = a == NOBODY ? g.flags[b] : x->flags[a];
    if (a != NOBODY) lose(x, a);
    if (b != NOBODY) g.flags[b] |= DEAD;
    g_new = 1;
    if (!there) return;
    todo(entry(name, up, mtime, flags), strdup(path));
    reader((void *)p);
}

int index_news(const rules_t *p, const part_t *file, const part_t *came, char **folders, const uint8_t *deep, int count, news_t *out) {
    g_news = (news_t){0};
    g_gone_room = 0;
    g_gone = calloc(file->head->entries / 8 + 1, 1);
    g_new = 0;
    g.most = INDEX_MANY;
    if (came->at) {
        const head_t *h = came->head;
        for (uint32_t i = 0; i < h->names; i++) name_of(came->text + came->name_at[i], came->name_at[i + 1] - came->name_at[i]);
        for (uint32_t i = 0; i < h->entries; i++) entry(came->name[i], came->parent[i] == i ? NOBODY : came->parent[i], came->mtime[i], came->flags[i]);
    }
    int was = from_cloud(IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
    enum { SIZE = 64 * 1024 };
    char *buf = malloc(SIZE);
    listing_t l = {0};
    for (int i = 0; i < count && g.n <= g.most; i++) {
        if (deep[i]) look_through(p, file, folders[i]); else look_again(p, file, folders[i], buf, SIZE, &l);
    }
    free(buf);
    free(l.text);
    free(l.items);
    free(g_gone);
    from_cloud(was);
    int news = g.n > g.most ? -1 : g_new;
    if (news > 0) {
        char *blob = 0;
        size_t n = 0;
        FILE *f = open_memstream(&blob, &n);
        uint32_t entries = save(f, 0, 0, came);
        if (fclose(f) || !entries) free(blob);
        else g_news.came = index_part(realloc(blob, n) ?: (void *)blob, (int64_t)n);
        *out = g_news;
    } else free(g_news.gone);
    for (int i = 0; i < 9; i++) free((void *[]){g.name, g.parent, g.mtime, g.first, g.next, g.flags, g.text, g.at, g.slots}[i]);
    memset(&g, 0, sizeof g);
    return news;
}
