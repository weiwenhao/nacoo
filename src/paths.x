// paths.x: what a file's path says of it
import libc
import nacoo.src.mac
import nacoo.src.str

pub fn name(string path):string {
    var i = path.len() - 1
    for i >= 0 && path[i] != mac.SLASH[0] {
        i -= 1
    }
    return str.sub(path, i + 1, path.len())
}

pub fn folder(string path):string {
    var n = path.len() - name(path).len() - 1
    if n <= mac.DRIVE { return str.sub(path, 0, mac.DRIVE + 1) }
    return str.sub(path, 0, n)
}

// With ~ for the user's folder.
pub fn home(string path):string {
    var h = mac.folder(1)
    if str.starts(path, h) { return str.cat('~', str.sub(path, h.len(), path.len())) }
    return path
}

// The other way round.
pub fn real(string path):string {
    if !str.starts(path, '~') { return path }
    return str.cat(mac.folder(1), str.sub(path, 1, path.len()))
}

#linkid access
fn access(libc.cstr path, i32 how):i32

pub fn there(string path):bool { return access(path.to_cstr(), 0) == 0 }

// The app this program is in, or the program itself.
pub fn bundle():string {
    var own = mac.argument(0)
    var at = str.find(own, '/Contents/MacOS/', 0)
    if at < 0 { return own }
    return str.sub(own, 0, at)
}

fn ending(string path):string {
    var n = name(path)
    var i = n.len() - 1
    for i >= 0 && n[i] != 46 {
        i -= 1
    }
    if i < 0 { return '' }
    return str.cat3(' ', str.lower(str.sub(n, i + 1, n.len())), ' ')
}

pub const OTHER = 0
pub const PICTURE = 1
pub const FILM = 2
pub const SOUND = 3
pub const PDF = 4

pub fn sort(string path):int {
    var e = ending(path)
    if e.len() == 0 { return OTHER }
    if str.has(' png jpg jpeg gif heic heif tiff tif bmp webp icns ico svg psd raw cr2 nef dng avif jp2 ', e) { return PICTURE }
    if str.has(' mov mp4 m4v avi mkv mpg mpeg webm wmv flv 3gp ', e) { return FILM }
    if str.has(' mp3 m4a wav aif aiff aac flac ogg caf mid midi ', e) { return SOUND }
    if e == ' pdf ' { return PDF }
    return OTHER
}

// Whether the system's preview shows more of it than an icon.
pub fn previews(string path):bool {
    var e = ending(path)
    if e.len() == 0 { return false }
    return sort(path) != OTHER || str.has(' txt md markdown json rtf html htm plist csv tsv log xml yaml yml toml ini conf sh py js css c h m mm cpp hpp cc swift go rs java kt rb php pl lua sql ttf otf ttc woff webarchive usd usdz webloc strings ', e)
}

// Whether it is worth looking for a text in it: the system's preview does better with what is laid out.
pub fn may_be_text(string path):bool { return sort(path) == OTHER && !str.has(' rtf rtfd html htm xhtml webarchive ics eml emlx vcf doc xls ppt ', ending(path)) }

pub fn symbol(string path):string {
    var s = sort(path)
    if s == PICTURE { return 'photo' }
    if s == FILM { return 'film' }
    if s == SOUND { return 'waveform' }
    if s == PDF { return 'doc.richtext' }
    return 'doc'
}
