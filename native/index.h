// index.h: the list of all files, as FileIndexHelper makes it and the launcher keeps it right; its form is in mac.h
#include <stdint.h>

typedef struct { char *text; const char *last; size_t n; int path, glob; } rule_t; // last: the name a path must end in, if it is a plain one

typedef struct {
    rule_t *rules;
    int count, hidden, root_count;
    char **roots; // as the disk names them, none inside another
    char *home;
    size_t home_n;
    uint32_t hash; // of all of it: an index made with another is of no use
} rules_t;

typedef struct { char magic[4]; uint32_t names, entries, name_bytes, fold_bytes, own; double made; } head_t;

// The file, or what came since: where its parts are.
typedef struct {
    uint8_t *at; // 0: there is none
    int64_t n;
    const head_t *head;
    const uint32_t *name_at, *fold_at, *name, *parent, *mtime;
    uint8_t *flags;
    const char *text, *folded;
    uint32_t roots;
} part_t;

typedef struct { uint32_t from, to; } range_t;

// What news of some folders comes to.
typedef struct {
    range_t *gone; // entries of the file
    uint32_t count;
    part_t came; // in the place of what came before, which it has in it
} news_t;

enum { INDEX_AWAY = 128, INDEX_MANY = 50000 }; // so many files that came are kept in memory: when there are more all is read again

rules_t index_rules(const char *roots, const char *ignores, int hidden);
int index_under(const char *root, size_t n, const char *path);
int index_wants(const rules_t *p, const char *path); // whether what is in this folder is listed
enum { INDEX_NO_ROOTS = 3 };
int index_make(const rules_t *p, const char *out); // 0: it is there, INDEX_NO_ROOTS: none can be read, 4: it cannot be written
uint32_t index_seen(void); // how many files and folders index_make has found so far
part_t index_part(uint8_t *at, int64_t n);
uint8_t index_flags(const char *name, int folder); // what an entry has of these by its name alone
uint64_t index_event(const part_t *x); // the last of the disk's events before it was made
// Reads the folders again, one level each: what is new in them is read whole, and so is a folder that `deep` has a 1 for.
// 0: nothing is new, 1: `out` has it, -1: there are too many.
int index_news(const rules_t *p, const part_t *file, const part_t *came, char **folders, const uint8_t *deep, int count, news_t *out);
