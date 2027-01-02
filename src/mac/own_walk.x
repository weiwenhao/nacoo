#!target linux, windows
mod mac

// own_walk.x: the list of all files, made by a process of its own (its form is in ../../native/mac.h). Nothing watches the disk
// meanwhile, which would wake the program for every file any other writes. Instead the folders are asked when they changed last each time the
// launcher comes, and those that did are read again
import allocator as ac
import cpui.src.render
import libc
import nacoo.src.str

// --- what is listed ----------------------------------------------------------------------------------------------------------

type leave_t = struct {
    string text
    // The name a path must end in, if it is a plain one.
    string last
    bool path
    bool glob
}

type rules_t = struct {
    vec<leave_t> rules
    bool hidden
    // As the disk names them, none inside another.
    vec<string> roots
    string home
    // Of all of it: an index made with another is of no use.
    u32 hash
}

fn said_as(bool on):string {
    if on { return '1' }
    return '0'
}

fn slash(int at):bool { return byte_at(at) == SLASH[0] as int }

// A root that is a whole disk ends with a slash itself.
fn under(string root, string path):bool { return str.starts(path, root) && (path.len() == root.len() || str.ends(root, SLASH) || path[root.len()] == SLASH[0]) }

// Whether it is no pattern.
fn plain_name(string s):bool {
    for i in 0..s.len() { if str.has(WILD, str.sub(s, i, i + 1)) { return false } }
    return true
}

// What a list is made of; the 2 tells it from those of before, which had no pictures that are documents too.
fn hash_of(string roots, string ignores, bool hidden):u32 { return str.hash(str.cat3(roots, '\x02', str.cat3(ignores, '\x01', said_as(hidden)))) as u32 }

fn rules_for(string roots, string ignores, bool hidden):rules_t {
    var p = rules_t{hidden: hidden, home: str.keep(real(home()))}
    p.rules = vec<leave_t>.alloc(&ac.heap, leave_t{}, 0)
    p.roots = vec<string>.alloc(&ac.heap, '', 0)
    p.hash = hash_of(roots, ignores, hidden)
    var each = str.split(ignores, 10)
    var i = 0
    for i < each.len() {
        var text = at_home(each[i])
        i += 1
        if text.len() == 0 { continue }
        var r = leave_t{text: str.keep(text), path: str.has(text, SLASH), glob: !plain_name(text)}
        if r.path {
            var last = name_of(text)
            if last.len() > 0 && last != SLASH && plain_name(last) && !str.has(text, '[') { r.last = str.keep(last) }
        }
        p.rules.push(r)
    }
    each.deinit()
    each = str.split(roots, 10)
    i = 0
    for i < each.len() {
        var path = real(at_home(each[i]))
        i += 1
        var k = 0
        for path.len() > 0 && k < p.roots.len() {
            if under(p.roots[k], path) { path = '' } else if under(path, p.roots[k]) { str.remove<string>(&p.roots, k) } else { k += 1 }
        }
        if path.len() > 0 { p.roots.push(str.keep(path)) }
    }
    each.deinit()
    return p
}

// From here to the reading of the disk everything runs on several threads: no function of str that makes a text.

// Whether the name at `name` in the folder at `folder` is left out.
fn rules_t.leave(*self, anyptr folder, int folder_n, anyptr name, int n):bool {
    if byte_at(name as int) == 46 && !self.hidden { return true }
    var i = 0
    for i < self.rules.len() {
        var r = &self.rules[i]
        i += 1
        if !r.path {
            // FNM_CASEFOLD
            if r.glob { if matches(r.text.ref(), name, 16) == 0 { return true } } else if r.text.len() == n && compare_loosely(r.text.ref(), name) == 0 { return true }
            continue
        }
        if r.last.len() > 0 && compare_loosely(r.last.ref(), name) != 0 { continue }
        [u8; 4400] path = []
        if folder_n + n + 2 > 4400 { continue }
        join_into(&path[0] as anyptr, folder, folder_n, name, n)
        if matches(r.text.ref(), &path[0] as anyptr, 16) == 0 { return true }
    }
    return false
}

fn join_into(anyptr to, anyptr folder, int folder_n, anyptr name, int n) {
    var at = folder_n
    if slash(folder as int + at - 1) { at -= 1 }
    libc.memcpy(to, folder, at as u64)
    *((to as int + at) as anyptr as ptr<u8>) = SLASH[0]
    libc.memcpy((to as int + at + 1) as anyptr, name, n as u64)
    *((to as int + at + 1 + n) as anyptr as ptr<u8>) = 0
}

// How likely something in this folder is meant: 2 the user's own, 1 elsewhere or hidden, 0 the system's.
fn rules_t.likely(*self, anyptr path, int n):int {
    var home_n = self.home.len()
    if n < home_n || libc.memcmp(path, self.home.ref(), home_n as u64) != 0 || (n > home_n && !slash(path as int + home_n)) { return of_system(path as int, n) ? 0 : 1 }
    var k = home_n
    for k + 1 < n {
        if slash(path as int + k) && byte_at(path as int + k + 1) == 46 { return 1 }
        k += 1
    }
    return of_programs(path as int + home_n, n - home_n) ? 0 : 2
}

// --- the list ----------------------------------------------------------------------------------------------------------------

const FOLDER = 1
const DEAD = 128
const NOBODY = 0xFFFFFFFF

type list_t = struct {
    vec<u32> name
    vec<u32> parent
    vec<u32> mtime
    vec<u8> flags
    // Every name once, each with a zero after it, and where each begins.
    vec<u8> text
    vec<u32> at
    // Of each name + 1, by its hash.
    vec<u32> slots
}

list_t files = list_t{}

fn files_start() {
    files.name = vec<u32>.alloc(&ac.heap, 0, 0)
    files.parent = vec<u32>.alloc(&ac.heap, 0, 0)
    files.mtime = vec<u32>.alloc(&ac.heap, 0, 0)
    files.flags = vec<u8>.alloc(&ac.heap, 0, 0)
    files.text = vec<u8>.alloc(&ac.heap, 0, 0)
    files.at = vec<u32>.alloc(&ac.heap, 0, 0)
    files.slots = vec<u32>.alloc(&ac.heap, 0, 1 << 16)
}

fn hash_name(anyptr s, int n):int { return (str.hash_more(0xcbf29ce484222325 as u64, s, n) >> 20) as int }

fn list_t.named(*self, int i):anyptr { return &self.text[self.at[i] as int] as anyptr }

fn c_length(anyptr s):int { return libc.strlen(s as libc.cstr) as int }

fn list_t.name_id(*self, anyptr s, int n, int hash):u32 {
    if self.at.len() * 2 >= self.slots.len() {
        var size = self.slots.len() * 2
        self.slots.deinit()
        self.slots = vec<u32>.alloc(&ac.heap, 0, size)
        var i = 0
        for i < self.at.len() {
            var t = self.named(i)
            var h = hash_name(t, c_length(t)) & (size - 1)
            for self.slots[h] != 0 {
                h = (h + 1) & (size - 1)
            }
            i += 1
            self.slots[h] = i as u32
        }
    }
    var h = hash & (self.slots.len() - 1)
    for self.slots[h] != 0 {
        var t = self.named(self.slots[h] as int - 1)
        // Both end with a zero.
        if libc.strcmp(t as libc.cstr, s as libc.cstr) == 0 { return self.slots[h] - 1 }
        h = (h + 1) & (self.slots.len() - 1)
    }
    self.at.push(self.text.len() as u32)
    var i = 0
    for i < n {
        self.text.push(byte_at(s as int + i) as u8)
        i += 1
    }
    self.text.push(0)
    self.slots[h] = self.at.len() as u32
    return (self.at.len() - 1) as u32
}

fn list_t.entry(*self, u32 name, u32 parent, u32 mtime, int flags):u32 {
    var id = self.name.len() as u32
    self.name.push(name)
    if parent == NOBODY { self.parent.push(id) } else { self.parent.push(parent) }
    self.mtime.push(mtime)
    self.flags.push(flags as u8)
    return id
}

// --- reading the disk --------------------------------------------------------------------------------------------------------

type item_t = struct {
    int at
    int n
    int hash
    u32 mtime
    bool folder
}

type listing_t = struct {
    vec<u8> text
    vec<item_t> items
}

const BUFFER = 65536

fn listing():listing_t { return listing_t{text: vec<u8>.alloc(&ac.heap, 0, 0), items: vec<item_t>.alloc(&ac.heap, item_t{}, 0)} }

type todo_t = struct {
    u32 id
    anyptr path
}

vec<todo_t> todo = []
int busy = 0
// Where it is said how many were found, until the file itself is written there, and how many were when it was said last; '' while only what
// changed is read.
string say_in = ''
int say_last = 0

const SAY_EVERY = 20000

fn say_seen(int n) {
    say_last = n
    var f = libc.fopen(say_in.to_cstr(), 'wb'.to_cstr())
    if f == (0 as libc.fileptr) { return }
    u32 now = n as u32
    file_put(f, &now as anyptr, 4)
    libc.fclose(f)
}

// What the threads wait with for each other.
anyptr sync = null
rules_t policy = rules_t{}

fn reader(anyptr with):anyptr {
    var room = libc.malloc(BUFFER)
    var l = listing()
    var flags = vec<u8>.alloc(&ac.heap, 0, 0)
    var paths = vec<anyptr>.alloc(&ac.heap, null, 0)
    render.parallel_sync_lock(sync)
    for true {
        for todo.len() == 0 && busy > 0 {
            render.parallel_sync_wait_job(sync)
        }
        if todo.len() == 0 { break }
        var t = todo[todo.len() - 1]
        str.cut<todo_t>(&todo, todo.len() - 1)
        busy += 1
        render.parallel_sync_unlock(sync)
        l.read(&policy, t.path, room)
        str.clear<u8>(&flags)
        str.clear<anyptr>(&paths)
        var folders = false
        var i = 0
        for i < l.items.len() {
            var it = &l.items[i]
            flags.push(flags_in(t.path, it, &l.text[it.at] as anyptr, &paths) as u8)
            folders = folders || it.folder
            i += 1
        }
        render.parallel_sync_lock(sync)
        i = 0
        for i < l.items.len() {
            var it = &l.items[i]
            var id = files.entry(files.name_id(&l.text[it.at] as anyptr, it.n, it.hash), t.id, it.mtime, flags[i] as int)
            if it.folder { todo.push(todo_t{id: id, path: paths[i]}) }
            i += 1
        }
        libc.free(t.path)
        busy -= 1
        if say_in.len() > 0 && files.name.len() - say_last >= SAY_EVERY { say_seen(files.name.len()) }
        if folders || busy == 0 { render.parallel_sync_signal_job(sync) }
    }
    render.parallel_sync_signal_job(sync)
    render.parallel_sync_unlock(sync)
    libc.free(room)
    l.text.deinit()
    l.items.deinit()
    flags.deinit()
    paths.deinit()
    return null
}

// The flags of an item in the folder at `folder`, but for its kind; its path goes to `paths` if it is a folder, else null.
fn flags_in(anyptr folder, ptr<item_t> it, anyptr name, ptr<vec<anyptr>> paths):int {
    var n = c_length(folder)
    if !it.folder {
        paths.push(null)
        var own = policy.likely(folder, n)
        if byte_at(name as int) == 46 && own > 1 { own = 1 }
        return own << 1
    }
    var path = libc.malloc((n + it.n + 2) as u64)
    join_into(path, folder, n, name, it.n)
    paths.push(path)
    return FOLDER | policy.likely(path, c_length(path)) << 1
}

const READERS = 6

fn read_all() {
    [u64; READERS] threads = []
    for i in 0..READERS { threads[i] = render.parallel_thread_spawn(libc.to_cfn(reader as anyptr), null) }
    for i in 0..READERS { render.parallel_thread_join(threads[i]) }
}

// --- the file ----------------------------------------------------------------------------------------------------------------

fn mask_of(string s):u64 {
    u64 m = 0
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        var bit = 48 + c % 16
        if c >= 97 && c <= 122 { bit = c - 97 } else if c >= 48 && c <= 57 { bit = 26 + c - 48 } else if c < 128 { bit = 36 + c % 12 }
        m = m | (1 as u64) << (bit as u64)
        i += 1
    }
    return m
}

// What kind the names with one ending are: 1 document, 2 image, 3 audio, 4 video, 5 archive, 7 both 1 and 2.
type ending_t = struct {
    u64 hash
    int kind
}

vec<ending_t> endings = []

fn kind_of(string name):int {
    var dot = name.len() - 1
    for dot > 0 && name[dot] != 46 {
        dot -= 1
    }
    if dot <= 0 || name.len() - dot > 30 { return 0 }
    var h = str.hash(str.lower(str.sub(name, dot, name.len())))
    var i = 0
    for i < endings.len() {
        if endings[i].hash == h { return endings[i].kind }
        i += 1
    }
    var kind = kind_by_ending(str.sub(name, dot, name.len()))
    if endings.cap() == 0 { endings = vec<ending_t>.alloc(&ac.heap, ending_t{}, 0) }
    endings.push(ending_t{hash: h, kind: kind})
    return kind
}

fn file_put(libc.fileptr f, anyptr p, int n) { if n > 0 { libc.fwrite(p, 1 as u64, n as u64, f) } }

fn save(string out, f64 made):bool {
    var n = 0
    var names = 0
    var to = vec<u32>.alloc(&ac.heap, 0, files.name.len() + 1)
    var name = vec<u32>.alloc(&ac.heap, 0, files.at.len() + 1)
    var order = vec<u32>.alloc(&ac.heap, 0, 0)
    var i = 0
    for i < files.name.len() {
        if (files.flags[files.parent[i] as int] & DEAD) != 0 { files.flags[i] = files.flags[i] | DEAD }
        if (files.flags[i] & DEAD) == 0 {
            to[i] = n as u32
            files.parent[n] = to[files.parent[i] as int]
            files.mtime[n] = files.mtime[i]
            files.flags[n] = files.flags[i]
            var id = files.name[i] as int
            if name[id] == 0 {
                order.push(id as u32)
                names += 1
                name[id] = names as u32
            }
            files.name[n] = name[id] - 1
            n += 1
        }
        i += 1
    }
    var name_at = vec<u32>.alloc(&ac.heap, 0, 0)
    var fold_at = vec<u32>.alloc(&ac.heap, 0, 0)
    var mask = vec<u64>.alloc(&ac.heap, 0, 0)
    var kinds = vec<u8>.alloc(&ac.heap, 0, 0)
    var text = str.buf()
    var folds = str.buf()
    i = 0
    for i < names {
        if (i & 1023) == 0 { str.next_frame() }
        var t = files.named(order[i] as int)
        var s = str.at(t, c_length(t))
        var folded = fold(s)
        name_at.push(text.len() as u32)
        fold_at.push(folds.len() as u32)
        text.add(s)
        folds.add(folded)
        mask.push(mask_of(folded))
        kinds.push(kind_of(s) as u8)
        i += 1
    }
    name_at.push(text.len() as u32)
    fold_at.push(folds.len() as u32)
    i = 0
    for i < n {
        var f = files.flags[i] as int & 7
        if (f & FOLDER) == 0 { f = f | kinds[files.name[i] as int] as int << 3 }
        files.flags[i] = f as u8
        i += 1
    }
    for files.flags.len() < n + 3 {
        files.flags.push(0)
    }
    var part = str.cat(out, '.part')
    var f = libc.fopen(part.to_cstr(), 'wb'.to_cstr())
    if f == (0 as libc.fileptr) { return false }
    [u32; 8] head = [0x31494b4e, names as u32, n as u32, text.len() as u32, folds.len() as u32, policy.hash, 0, 0]
    *(&head[6] as anyptr as ptr<f64>) = made
    file_put(f, &head[0] as anyptr, 32)
    file_put(f, &name_at[0] as anyptr, 4 * (names + 1))
    file_put(f, &fold_at[0] as anyptr, 4 * (names + 1))
    if names > 0 { file_put(f, &mask[0] as anyptr, 8 * names) }
    if n > 0 {
        file_put(f, &files.name[0] as anyptr, 4 * n)
        file_put(f, &files.parent[0] as anyptr, 4 * n)
        file_put(f, &files.mtime[0] as anyptr, 4 * n)
        i = n
        for i < (n + 3) / 4 * 4 {
            files.flags[i] = 0
            i += 1
        }
        file_put(f, &files.flags[0] as anyptr, (n + 3) / 4 * 4)
    }
    file_put(f, text.ref(), text.len())
    file_put(f, folds.ref(), folds.len())
    i64 rest = 0
    file_put(f, &rest as anyptr, 8)
    var ok = libc.ferror(f) == 0
    ok = libc.fclose(f) == 0 && ok
    return ok
}

fn u32_at(int at, int i):u32 { return *((at + i * 4) as anyptr as ptr<u32>) }

// The index that is there, to change it, and when it was made; 0 when it is of no use.
fn load(string out):f64 {
    var (m, size) = mapped(out)
    if m == null { return 0.0 }
    var at = m as int
    f64 made = 0.0
    if size >= 40 && u32_at(at, 0) == 0x31494b4e && u32_at(at, 5) == policy.hash {
        var names = u32_at(at, 1) as int
        var n = u32_at(at, 2) as int
        var name_at = at + 32
        var name = name_at + 8 * (names + 1) + 8 * names
        var parent = name + 4 * n
        var mtime = parent + 4 * n
        var flags = mtime + 4 * n
        var text = flags + (n + 3) / 4 * 4
        if text + u32_at(at, 3) as int + u32_at(at, 4) as int + 8 == at + size {
            made = *((at + 24) as anyptr as ptr<f64>)
            // The names have no zero after them here.
            var one = str.buf()
            var i = 0
            for i < names {
                var from = u32_at(name_at, i) as int
                var len = u32_at(name_at, i + 1) as int - from
                one.clear()
                one.bytes((text + from) as anyptr, len)
                one.byte(0)
                files.name_id(one.ref(), len, hash_name(one.ref(), len))
                i += 1
            }
            one.b.deinit()
            i = 0
            for i < n {
                files.entry(u32_at(name, i), u32_at(parent, i), u32_at(mtime, i), byte_at(flags + i))
                i += 1
            }
        }
    }
    unmap(m, size)
    return made
}

// --- what has changed --------------------------------------------------------------------------------------------------------

// How many of the files that changed last are looked at again: that one was written to does not show at its folder.
const NEWEST = 4000

// Reads the folders again that changed since; what is new in them is read whole. False when all is as it was.
fn read_changed(f64 made):bool {
    var n = files.name.len()
    var first = vec<u32>.alloc(&ac.heap, NOBODY, n)
    var next = vec<u32>.alloc(&ac.heap, NOBODY, n)
    // The path of each folder; those of files are made when they are needed.
    var paths = vec<anyptr>.alloc(&ac.heap, null, n)
    var newer = newest_from(made)
    var some = false
    [u8; 4400] full = []
    var i = n - 1
    for i >= 0 {
        var up = files.parent[i] as int
        if up != i {
            next[i] = first[up]
            first[up] = i as u32
        }
        i -= 1
    }
    var changed = vec<u32>.alloc(&ac.heap, 0, 0)
    i = 0
    for i < n {
        var up = files.parent[i] as int
        var name = files.named(files.name[i] as int)
        var is_folder = (files.flags[i] & FOLDER) != 0
        if !is_folder && files.mtime[i] < newer {
            i += 1
            continue
        }
        if up == i { libc.strcpy(&full[0] as anyptr as libc.cstr, name as libc.cstr) } else { join_into(&full[0] as anyptr, paths[up], c_length(paths[up]), name, c_length(name)) }
        if is_folder { paths[i] = libc.strdup(&full[0] as anyptr as libc.cstr) as anyptr }
        var when = changed_at(&full[0] as anyptr)
        if when >= 0 {
            if is_folder {
                // In the second it was read something may have come after that.
                if when != files.mtime[i] as int || when as f64 >= made - 1.0 { changed.push(i as u32) }
            } else if when != files.mtime[i] as int { some = true }
            files.mtime[i] = when as u32
        } else if is_folder { changed.push(i as u32) }
        i += 1
    }
    var l = listing()
    var room = libc.malloc(BUFFER)
    var fresh = vec<anyptr>.alloc(&ac.heap, null, 0)
    // Which item a name is, + 1, while its folder is looked at.
    var item = vec<u32>.alloc(&ac.heap, 0, files.at.len())
    i = 0
    for i < changed.len() {
        var at = changed[i] as int
        i += 1
        l.read(&policy, paths[at], room)
        var k = 0
        for k < l.items.len() {
            var it = &l.items[k]
            it.at = files.name_id(&l.text[it.at] as anyptr, it.n, it.hash) as int
            for item.len() <= it.at {
                item.push(0)
            }
            k += 1
            item[it.at] = k as u32
        }
        var kid = first[at]
        for kid != NOBODY {
            var id = files.name[kid as int] as int
            var was = files.flags[kid as int] as int
            if item[id] == 0 || l.items[item[id] as int - 1].folder != ((was & FOLDER) != 0) {
                files.flags[kid as int] = (was | DEAD) as u8
                some = true
            } else {
                files.mtime[kid as int] = l.items[item[id] as int - 1].mtime
                item[id] = 0
            }
            kid = next[kid as int]
        }
        k = 0
        for k < l.items.len() {
            var it = &l.items[k]
            k += 1
            if item[it.at] == 0 { continue }
            item[it.at] = 0
            some = true
            str.clear<anyptr>(&fresh)
            var flags = flags_in(paths[at], it, files.named(it.at), &fresh)
            var id = files.entry(it.at as u32, at as u32, it.mtime, flags)
            if it.folder { todo.push(todo_t{id: id, path: fresh[0]}) }
        }
    }
    if todo.len() > 0 { read_all() }
    return some
}

// From when on a file is among the last that changed.
fn newest_from(f64 made):u32 {
    var days = 1
    for days < 64 {
        var from = (made as int - days * 86400) as u32
        var count = 0
        var i = 0
        for i < files.mtime.len() {
            if files.mtime[i] >= from { count += 1 }
            i += 1
        }
        if count >= NEWEST / 2 || days == 32 { return from }
        days = days * 2
    }
    return NOBODY
}

// The process that does it: nacoo --walk out hidden roots ignores anew. Ends with 0 when the list is there, beside `out` if anything is new:
// Windows lets nobody replace a file that another program has mapped.
fn walked():int {
    step_back()
    var out = str.keep(argument(2))
    policy = rules_for(argument(4), argument(5), argument(3) == '1')
    sync = libc.calloc(1, 256)
    render.parallel_sync_init(sync)
    todo = vec<todo_t>.alloc(&ac.heap, todo_t{}, 0)
    files_start()
    var begun = seconds()
    f64 made = 0.0
    if argument(6) != '1' { made = load(out) }
    if made > 0.0 {
        if !read_changed(made) { return 0 }
    } else {
        var i = 0
        for i < policy.roots.len() {
            var root = policy.roots[i]
            i += 1
            var when = open_folder(root)
            if when < 0 { continue }
            var path = libc.strdup(root.to_cstr()) as anyptr
            var flags = FOLDER | policy.likely(path, root.len()) << 1
            todo.push(todo_t{id: files.entry(files.name_id(path, root.len(), hash_name(path, root.len())), NOBODY, when as u32, flags), path: path})
        }
        if todo.len() == 0 { return 3 }
        say_in = str.keep(str.cat(out, '.part'))
        say_seen(0)
        read_all()
    }
    if save(out, begun) { return 0 }
    return 4
}

// --- the program's side ------------------------------------------------------------------------------------------------------

string walk_out = ''
string walk_roots = ''
string walk_ignores = ''
bool walk_hidden = false
bool walk_on = false
// The last process, by a number: what an earlier one ends with is no news.
int walk_at = 0
bool walk_runs = false
// It reads all, not only what changed.
bool walk_whole = false
int walk_seen = 0
// The last one was, and nothing has come of it.
bool walk_failed = false
int walk_ended = 0
// The file as it is searched.
anyptr index_at = null
int index_size = 0

fn walk_part():string { return str.cat(walk_out, '.part') }

pub fn index(string roots, string ignores, bool hidden, string out) {
    str.assign(&walk_out, out)
    // What was found is of other folders.
    if walk_on && roots != walk_roots {
        drop_index()
        post(CHANGED, 0, '')
    }
    str.assign(&walk_roots, roots)
    str.assign(&walk_ignores, ignores)
    walk_hidden = hidden
    // The one of last time will do until the launcher comes.
    var there = !walk_on && take_index()
    walk_on = true
    walk_failed = false
    if there { post(CHANGED, 0, '') } else { walk(true) }
}

pub fn no_index(string out) {
    if walk_runs { stop_walk() }
    walk_runs = false
    walk_at += 1
    walk_on = false
    drop_index()
    libc.remove(out.to_cstr())
}

pub fn index_anew() { walk(true) }

pub fn index_count() {
    if walk_runs && walk_whole {
        var (there, now) = str.read_file(walk_part())
        if now.len() == 4 { walk_seen = u32_at(now.ref() as int, 0) as int }
        now.b.deinit()
        post(COUNT, -1 - walk_seen, '')
    } else if walk_failed {
        post(INDEXED, -1, '')
    } else if index_at != null {
        var names = u32_at(index_at as int, 1) as int
        var n = u32_at(index_at as int, 2) as int
        var parent = index_at as int + 32 + 8 * (names + 1) + 8 * names + 4 * n
        var roots = 0
        for roots < n && u32_at(parent, roots) as int == roots {
            roots += 1
        }
        post(COUNT, n - roots, '')
    }
}

// Nothing changes it but the program itself: there is nothing to hold.
pub fn index_hold() {}
pub fn index_release() {}
pub fn index_part(int part):anyptr {
    if part == 0 { return index_at }
    return null
}

fn drop_index() {
    if index_at != null { unmap(index_at, index_size) }
    index_at = null
}

fn take_index():bool {
    var (at, n) = mapped(walk_out)
    if at == null { return false }
    // One of other folders is of no use.
    if n < 40 || u32_at(at as int, 0) != 0x31494b4e || of_index(at as int) != n || u32_at(at as int, 5) != hash_of(walk_roots, walk_ignores, walk_hidden) {
        unmap(at, n)
        return false
    }
    drop_index()
    index_at = at
    index_size = n
    return true
}

// How long an index is by what it says itself.
fn of_index(int at):int {
    var names = u32_at(at, 1) as int
    var n = u32_at(at, 2) as int
    return 32 + 8 * (names + 1) + 8 * names + 12 * n + (n + 3) / 4 * 4 + u32_at(at, 3) as int + u32_at(at, 4) as int + 8
}

fn walk(bool whole) {
    if walk_runs { stop_walk() }
    libc.remove(walk_part().to_cstr())
    walk_whole = whole
    walk_seen = 0
    walk_at += 1
    var words = vec<string>.alloc(&ac.heap, '', 0)
    words.push(SELF)
    words.push('--walk')
    words.push(walk_out)
    words.push(said_as(walk_hidden))
    words.push(walk_roots)
    words.push(walk_ignores)
    words.push(said_as(whole))
    walk_runs = start_walk(words, str.of(walk_at))
    if !walk_runs { walk_fails() }
    words.deinit()
}

fn walk_over(string what, int status) {
    if str.number(what) != walk_at { return }
    walk_runs = false
    walk_ended = milliseconds()
    // No folder of them is there.
    if status == 3 {
        drop_index()
        libc.remove(walk_out.to_cstr())
    }
    if status == 0 && exists(walk_part()) {
        drop_index()
        str.moved(walk_part(), walk_out)
    }
    if status != 0 || !take_index() {
        walk_fails()
        return
    }
    walk_failed = false
    if walk_whole { post(INDEXED, u32_at(index_at as int, 2) as int, '') } else { post(CHANGED, 0, '') }
}

fn walk_fails() {
    walk_failed = true
    post(INDEXED, -1, '')
}

// The launcher comes: files may have changed since the last time.
fn look_at_files() { if walk_on && !walk_runs && milliseconds() - walk_ended > 2000 { walk(false) } }
