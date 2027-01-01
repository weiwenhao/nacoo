// catalog.x: what the search in the settings finds: every row and list, by its name, where it is, and other words for it
import allocator as ac
import nacoo.src.fuzzy
import nacoo.src.mac
import nacoo.src.panes
import nacoo.src.str
import nacoo.src.words

// What a hit leads to.
pub const ROW = 0
pub const SECTION = 1
pub const PAGE = 2

pub type entry_t = struct {
    int page
    // The title of its section and its own, in English; a row is known by its own, a section by its title.
    string section
    string key
    int leads
    string title
    string crumb
    // Folded: other words for it with its English name, one on a line, and what is shown.
    string more
    string low
    string low_crumb
}

pub vec<entry_t> all = []
pub vec<int> found = []

int page = 0

fn put(string section, string key, int leads, string more) {
    if page < 0 { return }
    var name = words.t(panes.pages[page].title)
    var e = entry_t{page: page, section: section, key: key, leads: leads}
    e.title = str.keep(words.t(key))
    var place = words.t(section)
    if leads == PAGE || place == name { e.crumb = str.keep(name) } else { e.crumb = str.keep(str.cat3(name, ' › ', place)) }
    e.more = str.keep(str.cat3(more, '\n', mac.fold(key)))
    e.low = str.keep(mac.fold(e.title))
    e.low_crumb = str.keep(mac.fold(e.crumb))
    all.push(e)
}

fn on(string id, string more) {
    page = panes.find(id)
    if page >= 0 { put('', panes.pages[page].title, PAGE, more) }
}

fn row(string section, string key, string more) { put(section, key, ROW, more) }
fn list(string section, string key, string more) { put(section, key, SECTION, more) }

// In the order of the model's.
fn fill() {
    on('general', 'preferences\nsettings')
    row('Global Shortcuts', 'Show Launcher', 'hotkey\nshortcut\nsummon\npalette')
    row('General', 'Language', 'localization\ntranslation\nlocale\nregion')
    row('General', 'Launch at login', 'startup\nlogin item\nstart\nboot')
    if mac.can('menu-bar') { row('General', 'Show in menu bar', 'menubar\nstatus item\nicon\nhide') }
    row('General', 'Pop to Root Search', 'reset\ntimeout\nback')
    row('General', 'Escape Key Behavior', 'escape\nesc\nback\nclose\nnavigate')
    if mac.can('guide') { row('General', 'Welcome guide', 'onboarding\nwelcome\nsetup\nfirst run\nintro\ntour') }
    row('Appearance', 'Appearance', 'dark\nlight\nmode\ntheme')
    row('Appearance', 'Show animations', 'motion\ntransitions\nreduce motion\neffects\ninstant')
    row('Appearance', 'Window mode', 'compact\nexpanded\nslim\nsearch bar\nsmall')
    list('Compact Shortcuts', 'Compact Shortcuts', 'slots\nbuttons\nreorder\nclipboard\nemoji')
    if mac.can('displays') { row('Appearance', 'Follow the cursor across displays', 'monitor\nscreen\npointer\nmulti display') }
    if mac.can('drag') { row('Appearance', 'Drag to move the launcher', 'move\nposition\nwindow') }
    row('Calculator', 'Number format', 'decimal\ncomma\nseparator\nlocale\nregion\nthousands')
    row('Search', 'Show suggestions', 'frequent\nrecent\nrecommended\nempty\nroot search')
    row('Search', 'Search sensitivity', 'fuzzy\nstrict\nloose\nmatching\ntypo\nroot search')
    row('Search', 'Learned ranking', 'reset\nhistory\norder\nprivacy')
    on('applications', 'apps\nindex\nlauncher')
    row('Applications', 'Enable Applications', 'hide apps\nvisibility')
    list('Search Scopes', 'Search Scopes', 'folders\nindexed\nlocations\nadd folder')
    list('Applications', 'Aliases and shortcuts', 'alias\nhotkey\nper app\nhide')
    on('system-settings', 'panes\npreferences\nmacos')
    row('System Settings', 'Enable System Settings', 'hide panes\nvisibility')
    on('system-actions', 'sleep\nlock\nrestart\nshut down\nempty trash')
    row('System Actions', 'Enable System Actions', 'hide\nvisibility')
    on('commands', 'custom\nscript\nshell\nterminal')
    row('Commands', 'Enable Commands', 'hide\nvisibility')
    on('fallbacks', 'no results\nempty\nsearch web\norder')
    on('clipboard', 'paste\nhistory\ncopy\npasteboard')
    row('Clipboard', 'Enable Clipboard History', 'disable\nturn off\nmonitor\nrecord\nprivacy')
    list('Commands', 'Clipboard commands', 'shortcut\nhotkey\nlauncher\npaste\nbrowser')
    row('History', 'Keep history for', 'retention\ndelete\nprivacy\nexpire')
    row('History', 'Default action', 'enter\nreturn\npaste\ncopy\nprimary')
    list('Excluded Applications', 'Excluded Applications', 'exclude\npassword manager\nignore\nprivacy')
    row('Excluded Applications', 'Clear history', 'delete\nerase\nwipe')
    on('permissions', 'privacy\ntcc\naccess\ngrant')
    row('Accessibility', 'Accessibility', 'paste\nkeystrokes\nprivacy\ngrant')
    row('Full Disk Access', 'Full Disk Access', 'files\nfolders\nuninstall\nleftovers')
    on('file-search', 'files\nfolders\nfind\ndisk')
    row('File Search', 'Enable File Search', 'index\ndisk\nshow in launcher\nroot search')
    row('File Search', 'Include file results in the launcher', 'show\nsearch\nresults\nlauncher')
    if mac.can('permissions') { list('Full Disk Access', 'Full Disk Access', 'permission\nprivacy\ngrant\nfda') }
    list('Index', 'File index', 'rebuild\nrefresh\nreindex\nindexed files')
    list('Commands', 'File search commands', 'shortcut\nlauncher')
    list('Search Scopes', 'Search Scopes', 'folders\nlocations\nhome\nwhole disk\nadd folder')
    row('Search Scopes', 'Include hidden files', 'dotfiles\ndot folders\ninvisible')
    list('Ignore Patterns', 'Ignore Patterns', 'exclude\nglob\nnode_modules\nskip\nignore folder')
    on('emoji', 'picker\ncharacter\nunicode\nsmiley')
    row('Emoji & Symbols', 'Enable Emoji Search', 'disable\nturn off\npicker\nsymbols')
    list('Commands', 'Emoji commands', 'shortcut\nhotkey\nlauncher\npicker')
    row('Appearance', 'Emoji Skin Tone', 'colour\ncolor\nfitzpatrick\ndefault')
    row('Appearance', 'Column Count', 'columns\ndensity\nzoom\nsix\neight\nten')
    on('about', 'version\nlicence\nlicense\ncredits')
    list('Links', 'Links', 'github\nsource\nissues\nwebsite')
}

// The words are of another language now.
pub fn forget() {
    var i = 0
    for i < all.len() {
        str.drop(&all[i].title)
        str.drop(&all[i].crumb)
        str.drop(&all[i].more)
        str.drop(&all[i].low)
        str.drop(&all[i].low_crumb)
        i += 1
    }
    str.clear<entry_t>(&all)
}

// How well the terms answer for an entry, 0 not at all: each must be somewhere, and best in the title.
fn score(ptr<entry_t> e, vec<string> terms):int {
    var out = 0
    var titles = 0
    var i = 0
    for i < terms.len() {
        var s = fuzzy.of(terms[i], e.low)
        if s > 0 {
            titles += 1
            out += s
        } else if fuzzy.of(terms[i], e.low_crumb) == 0 && !other(e, terms[i]) { return 0 }
        i += 1
    }
    if titles == terms.len() { out += 2000000 } else if titles > 0 { out += 1000000 }
    // A page goes before its own rows.
    if e.leads == PAGE { out += 500000 }
    return out + 1
}

fn other(ptr<entry_t> e, string term):bool {
    var list = str.split(e.more, 10)
    var i = 0
    for i < list.len() && fuzzy.of(term, list[i]) == 0 {
        i += 1
    }
    var some = i < list.len()
    list.deinit()
    return some
}

pub fn search(string query) {
    if all.cap() == 0 {
        all = vec<entry_t>.alloc(&ac.heap, entry_t{}, 0)
        found = vec<int>.alloc(&ac.heap, 0, 0)
    }
    if all.len() == 0 { fill() }
    str.clear<int>(&found)
    var terms = str.words(mac.fold(query))
    var i = 0
    for i < all.len() && terms.len() > 0 {
        var s = score(&all[i], terms)
        // Of equal ones the first goes first.
        if s > 0 { found.push(s * 256 + 255 - i) }
        i += 1
    }
    terms.deinit()
    fuzzy.sort(found)
    str.cut<int>(&found, smaller(found.len(), 50))
    i = 0
    for i < found.len() {
        found[i] = 255 - found[i] % 256
        i += 1
    }
}

fn smaller(int a, int b):int {
    if a < b { return a }
    return b
}
