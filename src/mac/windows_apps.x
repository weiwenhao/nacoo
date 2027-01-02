#!target windows
mod mac

// windows_apps.x: the apps, which are what the shell lists in its folder of apps, from the start menu and the store alike: finding them, and
// opening what was chosen. An app's path is its place in that folder
import allocator as ac
import libc
import nacoo.src.str

type app_t = struct {
    string path
    // What the system calls it, its AppUserModelID.
    string id
    string name
    // Its program and its own folder, as far as it has them.
    string target
    string place
    int since
}

vec<app_t> apps_found = []
// Where they were looked for, with when each folder changed last.
string scanned = ''
bool scanning = false

const APPS_FOLDER = 'shell:AppsFolder\\'

// --- finding them ---------------------------------------------------------------------------------------------------------------

// One as the thread finds it, in UTF-16 that COM gave; `id` is null for a file below one of the user's folders, which `place` is.
type raw_app_t = struct {
    anyptr name
    anyptr id
    anyptr target
    anyptr place
}

type shelf_t = struct {
    vec<raw_app_t> found
    // The user's folders, each with a zero after it, and one more.
    anyptr folders
    string seen
}

type key_t = struct {
    guid_t of
    u32 id
}

// A text that an item of the shell has for a key, null for none.
fn told_by(anyptr item, string of, int id):anyptr {
    var key = key_t{of: guid(of), id: id as u32}
    anyptr out = null
    com(item, 17, &key as anyptr as i64, &out as anyptr as i64, 0, 0, 0)
    return out
}

// What the folder of apps has. On a thread.
fn shelf_t.read_apps(*self) {
    // IShellItem, BHID_EnumItems, IEnumShellItems, IShellItem2
    var one = guid('43826D1E-E718-42EE-BC55-A1E261C37BFE')
    var as_list = guid('94F60519-2850-4924-AA5A-D15E84868039')
    var list_face = guid('70629033-E363-4A28-A567-0DB78006E6D7')
    var full = guid('7E9FB0D3-919F-4307-AB2E-9B1860310C93')
    [u16; 20] name = []
    str.to_wide(65001, 0, 'shell:AppsFolder'.ref(), 16, &name as anyptr, 20)
    anyptr folder = null
    anyptr list = null
    if shell_item(&name as anyptr, null, &one as anyptr, &folder as anyptr) != 0 { return }
    com(folder, 3, 0, &as_list as anyptr as i64, &list_face as anyptr as i64, &list as anyptr as i64, 0)
    release(folder)
    if list == null { return }
    for true {
        anyptr item = null
        if com(list, 3, 1, &item as anyptr as i64, 0, 0, 0) != 0 || item == null { break }
        var it = face(item, full)
        release(item)
        if it == null { continue }
        var a = raw_app_t{}
        // SIGDN_NORMALDISPLAY, SIGDN_PARENTRELATIVEPARSING
        com(it, 5, 0, &a.name as anyptr as i64, 0, 0, 0)
        com(it, 5, 0x80018001, &a.id as anyptr as i64, 0, 0, 0)
        // PKEY_Link_TargetParsingPath, PKEY_AppUserModel_PackageInstallPath
        a.target = told_by(it, 'B9B4B3FC-2B51-4A42-B5D8-324146AFCF25', 2)
        a.place = told_by(it, '9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3', 15)
        release(it)
        if a.name != null && a.id != null { self.found.push(a) }
    }
    release(list)
}

// How deep folders of the user are looked through for programs.
const DEEP = 4

// The programs and shortcuts below a folder. On a thread.
fn shelf_t.read_folder(*self, anyptr folder, int depth) {
    var rules = rules_t{rules: vec<leave_t>.alloc(&ac.heap, leave_t{}, 0), home: ''}
    var l = listing()
    var room = libc.malloc(BUFFER)
    l.read(&rules, folder, room)
    for it in l.items {
        var name = &l.text[it.at] as anyptr
        var n = it.n
        var path = libc.malloc((c_length(folder) + n + 2) as u64)
        join_into(path, folder, c_length(folder), name, n)
        if it.folder {
            if depth < DEEP { self.read_folder(path, depth + 1) }
        } else if n > 4 && (compare_loosely((name as int + n - 4) as anyptr, '.exe'.ref()) == 0 || compare_loosely((name as int + n - 4) as anyptr, '.lnk'.ref()) == 0) {
            self.found.push(raw_app_t{place: path})
            continue
        }
        libc.free(path)
    }
    libc.free(room)
    l.text.deinit()
    l.items.deinit()
    rules.rules.deinit()
}

fn apps_read(anyptr p) {
    var s = p as ptr<shelf_t>
    s.read_apps()
    var at = s.folders as int
    for byte_at(at) != 0 {
        s.read_folder(at as anyptr, 0)
        at += c_length(at as anyptr) + 1
    }
}

fn is_program(string path):bool {
    var e = str.lower(str.sub(path, path.len() - 4, path.len()))
    return e == '.exe' || e == '.bat' || e == '.cmd' || e == '.com' || e == '.msc' || str.ends(str.lower(path), '.appref-ms')
}

// What only takes an app away again.
fn removes(string name, string target):bool { return str.holds(name, 'uninstall') || str.has(name, '卸载') || str.holds(name_of(target), 'unins') }

fn forget_apps() {
    for i in 0..apps_found.len() {
        var a = &apps_found[i]
        str.drop(&a.path)
        str.drop(&a.id)
        str.drop(&a.name)
        str.drop(&a.target)
        str.drop(&a.place)
    }
    str.clear<app_t>(&apps_found)
}

fn keep_app(string path, string id, string name, string target, string place, int since) {
    if apps_found.cap() == 0 { apps_found = vec<app_t>.alloc(&ac.heap, app_t{}, 0) }
    apps_found.push(app_t{path: str.keep(path), id: str.keep(id), name: str.keep(name), target: str.keep(target), place: str.keep(place), since: since})
}

fn came(string path):int {
    var k = known_t{}
    if path.len() == 0 || known_of(str.wide(path), 0, &k as anyptr) == 0 { return 0 }
    return unix_time(k.made, k.made_high)
}

fn apps_listed(anyptr p) {
    var s = p as ptr<shelf_t>
    forget_apps()
    for raw in s.found {
        var name = given(raw.name)
        var id = given(raw.id)
        var target = given(raw.target)
        if id.len() == 0 {
            var path = str.at(raw.place, c_length(raw.place))
            libc.free(raw.place)
            var file = name_of(path)
            keep_app(path, path, str.sub(file, 0, file.len() - 4), path, '', came(path))
            continue
        }
        var place = given(raw.place)
        // The start menu has pages of the web and documents too.
        if str.has(id, '://') || (target.len() > 0 && !is_program(target)) || removes(name, target) { continue }
        keep_app(str.cat(APPS_FOLDER, id), id, name, target, place, came(target.len() > 0 ? target : place))
    }
    str.assign(&scanned, s.seen)
    scanning = false
    keep_list()
    libc.free(s.folders)
    str.drop(&s.seen)
    s.found.deinit()
    ac.free(s)
    post(APPS, 0, '')
}

// --- whether they changed -------------------------------------------------------------------------------------------------------

#linkid RegOpenKeyExW
fn open_key(anyptr root, anyptr path, u32 how, u32 rights, anyptr out):i32

#linkid RegQueryInfoKeyW
fn key_says(anyptr key, anyptr class, anyptr n, anyptr nothing, anyptr a, anyptr b, anyptr c, anyptr d, anyptr e, anyptr f, anyptr g, anyptr changed):i32

#linkid RegCloseKey
fn close_key(anyptr key):i32

// When an app of the store came or went: its packages are keys here.
fn packages_changed():int {
    anyptr key = null
    // KEY_QUERY_VALUE
    if open_key(USER as anyptr, str.wide('Software\\Classes\\Local Settings\\Software\\Microsoft\\Windows\\CurrentVersion\\AppModel\\Repository\\Packages'), 0, 1, &key as anyptr) != 0 { return 0 }
    i64 when = 0
    key_says(key, null, null, null, null, null, null, null, null, null, null, &when as anyptr)
    close_key(key)
    return when as int
}

// A folder of the start menu and those in it, with when each changed.
fn put_folders(ptr<str.buf_t> o, string folder) {
    o.add(folder)
    o.byte(9)
    o.num(changed_at(folder.to_cstr() as anyptr))
    o.byte(10)
    // WIN32_FIND_DATAW
    [u32; 150] found = []
    // FindExInfoBasic, FindExSearchLimitToDirectories
    var search = find_first(str.wide(str.cat(folder, '\\*')), 1, &found as anyptr, 1, null, 0)
    if search as int == NO_FILE { return }
    var more = true
    for more {
        var name = str.narrow((&found as anyptr as int + 44) as anyptr, -1)
        if (found[0] & 16) != 0 && name != '.' && name != '..' { put_folders(o, str.cat3(folder, '\\', name)) }
        more = find_next(search, &found as anyptr) != 0
    }
    find_close(search)
}

// The apps are read away from this thread, unless nothing changed. True when what the program found last time still holds, the first time.
pub fn scan(string more):bool {
    if scanning { return false }
    var o = str.buf()
    put_folders(&o, str.cat(env('APPDATA'), '\\Microsoft\\Windows\\Start Menu'))
    put_folders(&o, str.cat(env('ProgramData'), '\\Microsoft\\Windows\\Start Menu'))
    o.num(packages_changed())
    o.byte(10)
    var folders = str.split(more, 10)
    var own = str.buf()
    for f in folders {
        if f.len() == 0 { continue }
        var path = at_home(f)
        o.add(path)
        o.byte(9)
        o.num(changed_at(path.to_cstr() as anyptr))
        o.byte(10)
        own.add(path)
        own.byte(0)
    }
    own.byte(0)
    folders.deinit()
    read_tongues()
    o.add(tongues[0])
    var seen = o.done()
    var first = scanned.len() == 0
    if seen == scanned || (first && take_list(seen)) {
        own.b.deinit()
        return first
    }
    var s = ac.new(shelf_t{found: vec<raw_app_t>.alloc(&ac.heap, raw_app_t{}, 0), seen: str.keep(seen), folders: libc.malloc(own.len() as u64)})
    libc.memcpy(s.folders, own.ref(), own.len() as u64)
    own.b.deinit()
    scanning = true
    work(s as anyptr, apps_read, apps_listed)
    return false
}

// --- the list of last time --------------------------------------------------------------------------------------------------------

fn list_path():string { return str.cat(folder(0), '\\apps') }

// What they were looked for with, a line end and an empty line, then a line for each.
fn keep_list() {
    var o = str.buf()
    o.add(scanned)
    o.add('\n\n')
    for i in 0..apps_found.len() {
        var a = &apps_found[i]
        o.add(a.path)
        o.byte(9)
        o.add(a.id)
        o.byte(9)
        one_line(&o, a.name)
        o.byte(9)
        o.add(a.target)
        o.byte(9)
        o.add(a.place)
        o.byte(9)
        o.num(a.since)
        o.byte(10)
    }
    str.write_file(list_path(), o.ref(), o.len())
    o.b.deinit()
}

fn take_list(string seen):bool {
    var (ok, got) = str.read_file(list_path())
    var all = got.done()
    if !str.starts(all, str.cat(seen, '\n\n')) { return false }
    forget_apps()
    var lines = str.split(str.sub(all, seen.len() + 2, all.len()), 10)
    for line in lines {
        var f = str.split(line, 9)
        if f.len() == 6 { keep_app(f[0], f[1], f[2], f[3], f[4], str.number(f[5])) }
        f.deinit()
    }
    lines.deinit()
    str.assign(&scanned, seen)
    return true
}

// --- what nacoo asks ---------------------------------------------------------------------------------------------------------

fn app_at(string path):int {
    for i in 0..apps_found.len() { if apps_found[i].path == path { return i } }
    return -1
}

fn one_line(ptr<str.buf_t> o, string s) { for i in 0..s.len() { o.byte(s[i] == 9 || s[i] == 10 ? 32 : s[i] as int) } }

// What it is called besides: its program, by which many are known, or the name in its id, Microsoft.WindowsCalculator_8wekyb3d8bbwe!App.
fn other_name(ptr<app_t> a):string {
    if a.target.len() > 0 {
        var file = name_of(a.target)
        return str.sub(file, 0, file.len() - 4)
    }
    var end = str.find(a.id, '_', 0)
    if end < 0 { return '' }
    var from = str.find(a.id, '.', 0) + 1
    return str.sub(a.id, from < end ? from : 0, end)
}

pub fn apps():string {
    var o = str.buf()
    for i in 0..apps_found.len() {
        var a = &apps_found[i]
        o.add('a\t')
        o.add(a.path)
        o.byte(9)
        one_line(&o, a.name)
        o.byte(9)
        o.add(a.id)
        o.add('\t\t')
        o.add(other_name(a))
        o.add('\t\t')
        o.num(a.since)
        o.byte(9)
        o.add(a.path)
        o.byte(10)
    }
    put_panes(&o)
    return o.done()
}

pub fn app_named(string id):string {
    for i in 0..apps_found.len() { if apps_found[i].id == id { return str.cat3(apps_found[i].name, '\t', apps_found[i].path) } }
    return ''
}

// --- opening --------------------------------------------------------------------------------------------------------------------

#linkid ShellExecuteExW
fn shell_execute(anyptr how):i32

#linkid FormatMessageW
fn system_words(u32 how, anyptr from, u32 code, u32 language, anyptr out, u32 most, anyptr with):u32

// The system's words for an error.
fn words_for(u32 code):string {
    [u16; 512] out = []
    // FORMAT_MESSAGE_FROM_SYSTEM, IGNORE_INSERTS
    var n = system_words(0x1200, null, code, 0, &out as anyptr, 512, null) as int
    return str.trim(str.narrow(&out as anyptr, n))
}

type errand_t = struct {
    string what
    anyptr name
    u32 error
}

// SHELLEXECUTEINFOW
type execute_t = struct {
    u32 size
    u32 how
    anyptr window
    anyptr verb
    anyptr file
    anyptr with
    anyptr folder
    i32 shown
    anyptr program
    anyptr list
    anyptr class
    anyptr key
    u32 hotkey
    anyptr icon
    anyptr process
}

// Away from this thread: what opens it may take its time.
fn open_it(anyptr p) {
    var e = p as ptr<errand_t>
    // SEE_MASK_NOASYNC, SEE_MASK_FLAG_NO_UI; SW_SHOWNORMAL
    var x = execute_t{how: 0x500, file: e.name, shown: 1}
    x.size = @sizeof(execute_t) as u32
    if shell_execute(&x as anyptr) == 0 { e.error = last_error() }
}

fn opened(anyptr p) {
    var e = p as ptr<errand_t>
    if e.error != 0 { post(UNOPENED, 0, str.cat3(e.what, '\t', words_for(e.error))) }
    str.drop(&e.what)
    libc.free(e.name)
    ac.free(e)
}

fn start(string what) {
    // ASFW_ANY: what opens comes to the front.
    let_come_forward(0xFFFFFFFF)
    work(ac.new(errand_t{what: str.keep(what), name: kept_wide(what)}) as anyptr, open_it, opened)
}

// A file, an app, a folder or a link; an app that runs comes to the front.
pub fn open(string what):bool {
    var i = app_at(what)
    if i >= 0 {
        var window = window_of(i)
        if window != null {
            come_forward(window)
            return true
        }
    }
    start(what)
    return true
}

#linkid SHParseDisplayName
fn parse_name(anyptr name, anyptr with, anyptr out, u32 asked, anyptr got):i32

#linkid SHOpenFolderAndSelectItems
fn show_in_folder(anyptr list, u32 n, anyptr items, u32 how):i32

fn reveal_it(anyptr p) {
    var e = p as ptr<errand_t>
    anyptr list = null
    e.error = parse_name(e.name, null, &list as anyptr, 0, null) as u32
    if e.error != 0 { return }
    e.error = show_in_folder(list, 0, null, 0) as u32
    co_free(list)
}

// The file in the window of its folder; an app's program, or the folder of its package.
pub fn reveal(string path) {
    var what = path
    var i = app_at(path)
    if i >= 0 { what = apps_found[i].target.len() > 0 ? apps_found[i].target : apps_found[i].place }
    let_come_forward(0xFFFFFFFF)
    work(ac.new(errand_t{what: str.keep(what), name: kept_wide(what)}) as anyptr, reveal_it, opened)
}
