#!target windows
mod mac

// windows_files.x: files: their bytes, what is known of them, and what kind they are
import libc
import nacoo.src.str

#linkid CreateFileW
fn create_file(anyptr path, u32 rights, u32 share, anyptr how, u32 what, u32 flags, anyptr like):anyptr

#linkid GetFileSizeEx
fn size_of_file(anyptr file, ptr<i64> n):i32

#linkid CreateFileMappingW
fn create_mapping(anyptr file, anyptr how, u32 rights, u32 high, u32 low, anyptr name):anyptr

#linkid MapViewOfFile
fn map_view(anyptr mapping, u32 rights, u32 high, u32 low, u64 n):anyptr

#linkid UnmapViewOfFile
fn unmap_view(anyptr at):i32

#linkid GetFileAttributesExW
fn known_of(anyptr path, i32 what, anyptr out):i32

#linkid GetFinalPathNameByHandleW
fn final_path(anyptr file, anyptr out, u32 most, u32 how):u32

#linkid SHCreateDirectoryExW
fn create_folders(anyptr window, anyptr path, anyptr how):i32

#linkid SHGetFileInfoW
fn shell_says(anyptr path, u32 attributes, anyptr out, u32 n, u32 what):u64

// INVALID_HANDLE_VALUE
const NO_FILE = -1

// A path as Windows has it, for any thread: with \\?\ before it, without which 260 characters are the most.
fn long_path(anyptr path, ptr<[u16; 4400]> to) {
    var from = path as int
    var out = to as anyptr as int
    var before = '\\\\?\\'
    if byte_at(from) == 92 && byte_at(from + 1) == 92 {
        before = '\\\\?\\UNC\\'
        from += 2
    }
    for i in 0..before.len() { *((out + i * 2) as anyptr as ptr<u16>) = before[i] as u16 }
    str.to_wide(65001, 0, from as anyptr, -1, (out + before.len() * 2) as anyptr, (4400 - before.len()) as i32)
}

// A file's bytes without reading them in; null when there is none, it is empty, or only in the cloud. Usable from any thread.
fn mapped_file(libc.cstr path):(anyptr, int) {
    [u16; 4400] name = []
    long_path(path as anyptr, &name)
    // FILE_ATTRIBUTE_OFFLINE, RECALL_ON_OPEN, RECALL_ON_DATA_ACCESS
    if (attributes_of(&name as anyptr) & 0x441000) != 0 { return (null, 0) }
    // GENERIC_READ, shared with all, OPEN_EXISTING
    var file = create_file(&name as anyptr, 0x80000000, 7, null, 3, 0, null)
    if file as int == NO_FILE { return (null, 0) }
    i64 n = 0
    anyptr at = null
    if size_of_file(file, &n) != 0 && n > 0 {
        // PAGE_READONLY, FILE_MAP_READ
        var mapping = create_mapping(file, null, 2, 0, 0, null)
        if mapping != null {
            at = map_view(mapping, 4, 0, 0, 0)
            close_handle(mapping)
        }
    }
    close_handle(file)
    return (at, n as int)
}

pub fn mapped(string path):(anyptr, int) { return mapped_file(path.to_cstr()) }
pub fn unmap(anyptr p, int n) { unmap_view(p) }

// Where the program keeps its files (0), made if it is not there; the user's folder (1).
pub fn folder(int which):string {
    if which == 1 { return home() }
    var path = env_or('NACOO_HOME', str.cat(env('LOCALAPPDATA'), '\\nacoo'))
    if !exists(path) { create_folders(null, str.wide(path), null) }
    return path
}

fn backward(string path):string {
    if !str.has(path, '/') { return path }
    var o = str.buf()
    for i in 0..path.len() { o.byte(path[i] == 47 ? 92 : path[i] as int) }
    return o.done()
}

// The path as the disk has it, '' when nothing is there. A link in the end of it stays what it is.
pub fn real(string path):string {
    // OPEN_EXISTING; FILE_FLAG_BACKUP_SEMANTICS, for folders, and OPEN_REPARSE_POINT
    var file = create_file(str.wide(backward(path)), 0, 7, null, 3, 0x02200000, null)
    if file as int == NO_FILE { return '' }
    [u16; 4400] out = []
    var n = final_path(file, &out as anyptr, 4400, 0) as int
    close_handle(file)
    if n == 0 || n >= 4400 { return '' }
    var s = str.narrow(&out as anyptr, n)
    if str.starts(s, '\\\\?\\UNC\\') { return str.cat('\\\\', str.sub(s, 8, s.len())) }
    return str.sub(s, 4, s.len())
}

fn name_of(string path):string {
    var i = path.len()
    for i > 0 && path[i - 1] != 92 {
        i -= 1
    }
    return str.sub(path, i, path.len())
}

// --- what is known of a file --------------------------------------------------------------------------------------------------

// WIN32_FILE_ATTRIBUTE_DATA: what it is, when it was made, read and changed, and how large it is, the high half first.
type known_t = struct {
    u32 attributes
    u32 made
    u32 made_high
    u32 read
    u32 read_high
    u32 changed
    u32 changed_high
    u32 size_high
    u32 size
}

// Seconds since 1970 from tenths of microseconds since 1601.
fn unix_time(u32 low, u32 high):int {
    var t = (high as int << 32 | low as int) / 10000000 - 11644473600
    return t < 0 ? 0 : t
}

// d (folder), f (file) or - (nothing there), tab, bytes, tab, when made, tab, when changed, tab, what kind, tab, its flags in the index.
pub fn facts(string path):string {
    var k = known_t{}
    if known_of(str.wide(path), 0, &k as anyptr) == 0 { return '-\t0\t0\t0\t' }
    var is_folder = (k.attributes & 16) != 0
    var o = str.buf()
    o.add(is_folder ? 'd\t' : 'f\t')
    o.num(k.size_high as int << 32 | k.size as int)
    o.byte(9)
    o.num(unix_time(k.made, k.made_high))
    o.byte(9)
    o.num(unix_time(k.changed, k.changed_high))
    o.byte(9)
    o.add(kind(path))
    o.byte(9)
    if is_folder { o.byte(49) } else { o.num(kind_of(path) << 3) }
    return o.done()
}

// What kind of file, in the user's language.
pub fn kind(string path):string {
    // SHFILEINFOW, with what the kind is called at 536.
    [u8; 696] out = []
    // SHGFI_TYPENAME
    if shell_says(str.wide(path), 0, &out as anyptr, 696, 0x400) == 0 { return '' }
    return str.narrow(&out[536] as anyptr, -1)
}

// The system says which are pictures, sounds and films, and little of what is written and packed.
const WRITTEN = ' .pdf .doc .docx .docm .dot .dotx .odt .rtf .pages .xls .xlsx .xlsm .xlsb .ods .csv .tsv .numbers .ppt .pptx .pptm .pps .ppsx .odp .key .epub .ps .txt .text .log .md .markdown .rst .tex .org .htm .html .xhtml .xml .xsl .json .jsonl .yaml .yml .toml .ini .conf .cfg .reg .inf .bat .cmd .ps1 .psm1 .vbs .sh .bash .zsh .fish .c .h .m .mm .cc .cpp .cxx .hh .hpp .cs .fs .vb .go .rs .zig .n .x .swift .kt .kts .java .scala .groovy .gradle .js .mjs .cjs .jsx .ts .tsx .vue .svelte .css .scss .less .php .py .pyi .rb .pl .lua .r .jl .hs .ml .ex .exs .erl .clj .dart .sql .proto .cmake .mk .diff .patch .srt .vtt .vcf .ics .eml .msg .one .xps .oxps .chm '
const PACKED = ' .zip .zipx .7z .rar .tar .gz .tgz .bz2 .tbz2 .xz .txz .zst .tzst .lz .lz4 .lzma .cab .arj .iso .img .wim .vhd .vhdx .jar .war .deb .rpm .cpio .ar .z '

fn kind_by_ending(string ending):int {
    var e = str.cat3(' ', str.lower(ending), ' ')
    if e == ' .svg ' { return 7 }
    if str.has(WRITTEN, e) { return 1 }
    if str.has(PACKED, e) { return 5 }
    i32 sort = 0
    u32 how = 0
    if call(late('shlwapi.dll', 'AssocGetPerceivedType'), str.wide(ending) as i64, &sort as anyptr as i64, &how as anyptr as i64, 0, 0, 0) as i32 != 0 { return 0 }
    // PERCEIVED_TYPE_TEXT 1, IMAGE, AUDIO, VIDEO, COMPRESSED, DOCUMENT 6
    if sort == 6 { return 1 }
    return sort >= 1 && sort <= 5 ? sort as int : 0
}
