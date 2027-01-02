// palette.x: the launcher's window: which screen is up, its search field and buttons, and what the keys do
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.actions
import nacoo.src.card
import nacoo.src.clips
import nacoo.src.dialog
import nacoo.src.emoji
import nacoo.src.files
import nacoo.src.glass
import nacoo.src.history
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.launcher
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

// A screen left for another one, to come back to.
type kept_t = struct {
    int mode
    string query
    int selection
    f32 at
}

vec<kept_t> stack = []
ptr<glass.part_t> circle = null
ptr<glass.part_t> capsule = null
ptr<glass.part_t> sheet = null
// What the capsule at the lower right shows, and where its two buttons are.
string verb = ''
f32 verb_w = 0.0
bool has_actions = false
// A press outside a menu closed it: its release does nothing.
bool swallow = false
f64 command_at = 0.0
// The compact bar's button that ↵ runs, -1 for none.
int button = -1
// The list is another one: it is worked out where its selection begins.
bool fresh = false
pub bool shown = false
// What the program is to do next: end, or open its settings at a page.
pub bool quit = false
pub string settings = ''
f64 hidden_at = 0.0

pub fn start() {
    stack = vec<kept_t>.alloc(&ac.heap, kept_t{}, 0)
    soft = vec<ink.pic_t>.alloc(&ac.heap, ink.pic_t{}, 0)
    beads = vec<f32>.alloc(&ac.heap, 0.0, 0)
    circle = ac.new(glass.part_t{slot: 0, flush: true, draw: draw_circle})
    capsule = ac.new(glass.part_t{slot: 1, flush: true, draw: draw_capsule})
    sheet = ac.new(glass.part_t{slot: 2, draw: menu.draw})
}

// --- which screen is up -----------------------------------------------------------------------------------------------------

fn forget_stack() {
    var i = 0
    for i < stack.len() {
        str.drop(&stack[i].query)
        i += 1
    }
    str.clear<kept_t>(&stack)
}

fn enter(int mode, string query) {
    menu.close()
    pal.mode = mode
    pal.filter = 0
    emoji.leave()
    pal.query.write(query)
    landed()
}

// A screen as the first one, with nothing to go back to.
pub fn prepare(int mode) {
    forget_stack()
    pal.expanded = false
    enter(mode, '')
}

pub fn push(int mode, string query) {
    if mode == pal.mode { return }
    stack.push(kept_t{mode: pal.mode, query: str.keep(pal.query.text), selection: pal.selection, at: pal.list.at})
    enter(mode, query)
}

fn go_back():bool {
    var n = stack.len()
    if n == 0 { return false }
    var k = stack[n - 1]
    str.cut<kept_t>(&stack, n - 1)
    enter(k.mode, k.query)
    str.drop(&k.query)
    update()
    pal.selection = k.selection
    pal.list.at = k.at
    pal.follow = 0
    fresh = false
    return true
}

pub fn compact():bool {
    return pal.mode == pal.LAUNCHER && !pal.expanded && store.on('compact', true) && str.trim(pal.query.text).len() == 0
}

fn expand() {
    pal.expanded = true
    pal.again = true
}

pub fn hide(int give_back) {
    if !shown { return }
    shown = false
    hidden_at = pal.now
    menu.close()
    pal.held = false
    mac.panel_hide(give_back as i32)
}

// The panel comes: with what was there if that was a moment ago, else anew.
pub fn show(int mode) {
    var keep = store.num('pop', 0) as f64
    var lasts = hidden_at > 0.0 && keep != 0.0 && (keep < 0.0 || pal.now - hidden_at <= keep)
    if lasts && (mode == pal.LAUNCHER || mode == pal.mode) {
        pal.query.select_all()
        if str.trim(pal.query.text).len() == 0 { pal.expanded = false }
    } else { prepare(mode) }
    // A bar that was gone long enough for nobody to see it comes out anew.
    if pal.now - hidden_at > 0.3 { folded_before = false }
    pal.rest()
    files.coming()
    card.coming()
    str.assign(&pal.target, mac.target())
    shown = true
    pal.again = true
}

// A shortcut for a screen: shows it, or hides it when it is up.
pub fn toggle(int mode) {
    if !shown { show(mode) } else if pal.mode == mode { hide(1) } else if mode == pal.LAUNCHER { prepare(mode) } else { push(mode, '') }
}

fn escape() {
    if menu.open != menu.NONE {
        if pal.menu_query.text.len() > 0 {
            pal.menu_query.write('')
            menu.refine()
        } else { menu.close() }
        return
    }
    if pal.mode == pal.LAUNCHER && store.on('compact', true) && !compact() {
        pal.expanded = false
        asked('')
        return
    }
    if pal.query.text.len() > 0 {
        asked('')
        return
    }
    if store.get('escape') == 'close' {
        hide(1)
        prepare(pal.LAUNCHER)
        return
    }
    if !go_back() { hide(1) }
}

fn asked(string query) {
    pal.query.write(query)
    landed()
}

// The query is another one: the list begins at its top.
fn landed() {
    fresh = true
    pal.selection = 0
    pal.follow = 1
    button = -1
    pal.again = true
}

// --- the screens ------------------------------------------------------------------------------------------------------------

fn update() {
    // A screen that works nothing out again still has its own height, not that of the one before.
    if pal.mode == pal.CLIPS {
        clips.update()
        pal.list.content = clips.tall
    } else if pal.mode == pal.EMOJI {
        emoji.update()
        pal.list.content = emoji.tall
    } else if pal.mode == pal.FILES {
        files.update()
        pal.list.content = files.tall
    } else if pal.mode == pal.SUMS {
        history.update()
        pal.list.content = history.tall
    } else {
        launcher.update()
        pal.list.content = launcher.tall
    }
    if fresh {
        fresh = false
        if pal.mode == pal.CLIPS { pal.selection = clips.landing() }
    }
    var n = count()
    if pal.selection >= n { pal.selection = n - 1 }
    if pal.selection < 0 { pal.selection = 0 }
}

fn count():int {
    if pal.mode == pal.CLIPS { return clips.count() }
    if pal.mode == pal.EMOJI { return emoji.count() }
    if pal.mode == pal.FILES { return files.count() }
    if pal.mode == pal.SUMS { return history.count() }
    return launcher.count()
}

// Whether something can be done with what is selected.
fn acts():bool {
    if pal.mode == pal.SUMS { return history.acts() }
    if pal.mode == pal.LAUNCHER { return launcher.acts() }
    return count() > 0
}

fn perform(int what):bool {
    update()
    if pal.mode == pal.CLIPS { return clips.perform(what) }
    if pal.mode == pal.EMOJI { return emoji.perform(what) }
    if pal.mode == pal.FILES { return files.perform(what) }
    if pal.mode == pal.SUMS { return history.perform(what) }
    return launcher.perform(what)
}

fn verb_of():string {
    if pal.mode == pal.CLIPS { return clips.verb() }
    if pal.mode == pal.EMOJI { return emoji.verb() }
    if pal.mode == pal.FILES { return files.verb() }
    if pal.mode == pal.SUMS { return history.verb() }
    return launcher.verb()
}

fn reveal() {
    if pal.mode == pal.CLIPS { clips.reveal() } else if pal.mode == pal.EMOJI { emoji.reveal() } else if pal.mode == pal.FILES { files.reveal() } else if pal.mode == pal.SUMS { history.reveal() } else { launcher.reveal() }
}

// The width of the list: beside it two screens show what is selected.
fn list_width():f32 {
    if (pal.mode == pal.CLIPS || pal.mode == pal.FILES) && count() > 0 { return 290.0 }
    return pal.W
}

fn step(int by) {
    var n = count()
    if n == 0 { return }
    if pal.mode == pal.EMOJI { emoji.step(by) } else { pal.selection += by }
    if pal.selection < 0 { pal.selection = 0 }
    if pal.selection >= n { pal.selection = n - 1 }
    pal.follow = 2
}

// --- menus ------------------------------------------------------------------------------------------------------------------

fn open_actions() {
    if menu.open == menu.ACTIONS {
        menu.close()
        return
    }
    update()
    if !acts() { return }
    if pal.mode == pal.CLIPS { clips.actions() } else if pal.mode == pal.EMOJI { emoji.actions() } else if pal.mode == pal.FILES { files.actions() } else if pal.mode == pal.SUMS { history.actions() } else { launcher.actions() }
    menu.show(menu.ACTIONS, 0, 320.0)
}

fn open_filter() {
    if menu.open == menu.FILTER { menu.close() } else if pal.mode == pal.CLIPS { clips.filters() } else if pal.mode == pal.EMOJI { emoji.filters() } else if pal.mode == pal.FILES { files.filters() }
}

fn open_app() {
    if menu.open == menu.APP {
        menu.close()
        return
    }
    menu.begin('Nacoo v0.1.0')
    menu.add(pal.TO_ABOUT, words.t('About Nacoo'), 'info.circle', '')
    menu.add(pal.TO_SETTINGS, words.t('Settings'), 'gearshape', '⌘,')
    menu.add(pal.TO_QUIT, words.t('Quit Nacoo'), 'rectangle.portrait.and.arrow.right', '')
    menu.part()
    menu.danger()
    menu.show(menu.APP, 0, 320.0)
}

fn picked(int what) {
    if what == 0 { return }
    var from = menu.open
    menu.close()
    if from == menu.APP { pal.wish = what } else if from == menu.FILTER {
        pal.filter = what - 1
        landed()
    } else { perform(what) }
}

// --- keys -------------------------------------------------------------------------------------------------------------------

fn letter(core.shortcut_t s):int {
    if s.key.kind != 0 { return 0 }
    var c = s.key.ch as int
    if c >= 65 && c <= 90 { return c + 32 }
    return c
}

// What the row can be asked by a shortcut; 0 when it is none.
fn asks(core.shortcut_t s):int {
    var m = s.mods
    var c = letter(s)
    var erase = s.key.kind != 0 && (s.key.named == core.KEY_BACKSPACE || s.key.named == core.KEY_DELETE)
    if m.cmd && !m.ctrl {
        if m.shift && !m.alt {
            if c == 102 { return pal.FAVORITE }
            if c == 104 { return pal.HIDE }
            if c == 99 { return pal.COPY_ONE }
            if c == 118 { return pal.PASTE_FILE }
            if c == 116 { return pal.COPY_TEXT }
        } else if m.alt && !m.shift {
            if c == 99 { return pal.COPY_NAME }
        } else if !m.alt {
            if c == 114 { return pal.RESTART }
            if c == 101 { return pal.EDIT }
            if c == 121 { return pal.LOOK }
            if c == 46 { return pal.PIN }
            if c == 102 { return pal.SHOW }
            if erase && (pal.mode == pal.CLIPS || pal.mode == pal.SUMS) { return pal.DELETE }
            if c >= 48 && c <= 57 { return pal.SLOT + (c - 48 + 9) % 10 }
        }
    } else if m.cmd && m.ctrl && !m.alt && !m.shift {
        // In the clipboard history only its menu does it.
        if c == 99 && pal.mode != pal.CLIPS { return pal.COPY_PATH }
    } else if m.ctrl && !m.cmd {
        if c == 113 && m.shift && m.alt { return pal.FORCE }
        if c == 113 && m.shift { return pal.QUIT }
        if c == 120 && m.shift && !m.alt { return pal.DELETE_ALL }
        if c == 120 && !m.alt { return pal.DELETE }
    }
    return 0
}

fn stays_open(int what):bool {
    return what == pal.PASTE_FILE || what == pal.QUIT || what == pal.FORCE || what == pal.RESTART || what == pal.PIN || what >= pal.SLOT
}

fn returned(core.mods_t m) {
    if m.cmd {
        if m.ctrl && perform(pal.THIRD) { return }
        if m.shift && perform(pal.COPY_SUM) { return }
        perform(pal.SECOND)
    } else if m.alt { perform(pal.KEEP) } else if menu.open != menu.NONE { picked(menu.pick()) } else if compact() { run_button(button) } else { perform(pal.RUN) }
}

fn key(core.shortcut_t s) {
    if !shown { return }
    var m = s.mods
    var plain = !m.cmd && !m.ctrl && !m.alt && !m.shift
    var c = letter(s)
    var k = -1
    if s.key.kind != 0 { k = s.key.named }
    if m.ctrl && !m.cmd && !m.alt && !m.shift {
        // The arrows, as in a terminal.
        if c == 110 { k = core.KEY_DOWN } else if c == 112 { k = core.KEY_UP } else if c == 102 { k = core.KEY_RIGHT } else if c == 98 { k = core.KEY_LEFT }
        if k >= 0 { plain = true }
        m.ctrl = m.ctrl && !plain
    }
    var folded = compact()
    pal.rest()
    if k == core.KEY_ESCAPE {
        if m.cmd { prepare(pal.LAUNCHER) } else { escape() }
        return
    }
    if k == core.KEY_ENTER {
        returned(m)
        return
    }
    if m.cmd && !m.ctrl && !m.alt && !m.shift {
        if c == 119 {
            hide(1)
            return
        }
        if c == 107 {
            if !folded { open_actions() }
            return
        }
        if c == 112 {
            open_filter()
            return
        }
        if pal.mode == pal.EMOJI && (c == 48 || c == 45 || c == 61 || c == 43) {
            if c == 48 { perform(pal.ACTUAL) } else if c == 45 { perform(pal.SMALLER) } else { perform(pal.BIGGER) }
            return
        }
        if c == 44 {
            menu.close()
            pal.wish = pal.TO_SETTINGS
            return
        }
    }
    if menu.open == menu.NONE && m.cmd && m.alt && (k == core.KEY_UP || k == core.KEY_DOWN) {
        if k == core.KEY_UP { perform(pal.UP) } else { perform(pal.DOWN) }
        return
    }
    var what = asks(s)
    if what != 0 && !folded && perform(what) {
        if !stays_open(what) { menu.close() }
        return
    }
    if menu.open != menu.NONE {
        if plain && k == core.KEY_DOWN { menu.step(1) } else if plain && k == core.KEY_UP { menu.step(-1) } else if pal.menu_query.key(s) { menu.refine() }
        return
    }
    if k == core.KEY_TAB {
        if pal.mode == pal.LAUNCHER {
            if store.on('clipboard', true) { push(pal.CLIPS, pal.query.text) }
        } else {
            forget_stack()
            enter(pal.LAUNCHER, pal.query.text)
        }
        return
    }
    if k == core.KEY_DOWN || k == core.KEY_UP {
        if folded {
            if k == core.KEY_DOWN && button >= 0 { run_button(button) } else if k == core.KEY_DOWN { expand() }
        } else if k == core.KEY_DOWN { step(1) } else { step(-1) }
        return
    }
    if folded && plain && pal.query.text.len() == 0 && (k == core.KEY_LEFT || k == core.KEY_RIGHT) {
        if k == core.KEY_RIGHT { choose_button(1) } else { choose_button(-1) }
        return
    }
    if pal.mode == pal.EMOJI && plain && count() > 1 && (k == core.KEY_LEFT || k == core.KEY_RIGHT) {
        if k == core.KEY_RIGHT { pal.selection += 1 } else { pal.selection -= 1 }
        update()
        pal.follow = 2
        return
    }
    if k == core.KEY_BACKSPACE && plain && pal.query.text.len() == 0 {
        if !go_back() && pal.mode != pal.LAUNCHER { prepare(pal.LAUNCHER) }
        return
    }
    var before = str.hash(pal.query.text)
    if pal.query.key(s) && str.hash(pal.query.text) != before { landed() }
}

fn typed(string text) {
    if !shown { return }
    pal.rest()
    if menu.open != menu.NONE {
        pal.menu_query.put(text)
        menu.refine()
        return
    }
    pal.query.put(text)
    landed()
}

fn read(ptr<core.ui_core_t> ui) {
    var in_ = &ui.ctx.input
    pal.point(in_)
    // ⌘ held for a while numbers the favorites; any other key in between is a shortcut.
    if !in_.command || in_.shortcuts.len() > 0 {
        command_at = 0.0
        pal.held = false
        if in_.command { command_at = -1.0 }
    } else if command_at == 0.0 { command_at = pal.now }
    if command_at > 0.0 && !pal.held {
        if pal.now - command_at >= 0.4 { pal.held = true } else { pal.due(0.4 - pal.now + command_at) }
    }
    // They come sliding and are gone at once.
    if pal.held { pal.chords.ease(1.0, 0.15) } else { pal.chords.put(0.0) }
    var f = &pal.query
    if menu.open != menu.NONE { f = &pal.menu_query }
    pal.keys(in_, f, key, typed)
}

// --- the compact bar --------------------------------------------------------------------------------------------------------

// The commands on the bar's buttons, as places among the items: those that are switched on.
fn buttons():vec<int> {
    var ids = str.split(store.list('compact.keys', store.COMPACT), 31)
    var out = vec<int>.alloc(&ac.heap, 0, 0)
    var i = 0
    for i < ids.len() {
        var at = items.find(ids[i])
        if at >= 0 { out.push(at) }
        i += 1
    }
    ids.deinit()
    return out
}

fn choose_button(int by) {
    var all = buttons()
    var to = button + by
    if to >= -1 && to < all.len() { button = to }
    all.deinit()
}

fn run_button(int i) {
    var all = buttons()
    if i >= 0 && i < all.len() { launcher.command(items.all[all[i]].id) }
    all.deinit()
}

// The line symbols that Spotlight has on its buttons for the same things.
fn line_symbol(string id):string {
    if id == 'command:clipboard-history' { return 'doc.on.doc' }
    if id == 'command:search-emoji' { return 'face.smiling' }
    return 'folder'
}

// When the bar came. Its buttons come out of the search field as Spotlight's do, measured in a film of it: all start at once inside its end
// and are one drop with it, those further right slower, and what holds them together gets thinner until it breaks.
f64 came = 0.0
bool folded_before = false
const COMING = 1.0
// The window takes so long to be on the screen.
const UNSEEN = 0.05
// What the buttons show while they do, and where their glass is: of each the middle and the size.
vec<ink.pic_t> soft = []
vec<f32> beads = []
bool beading = false

// Gives how wide the search field's capsule is.
fn draw_buttons(ptr<core.ui_core_t> ui):f32 {
    var all = buttons()
    var n = all.len()
    var wide = pal.W - 64.0 * n as f32
    var t = (pal.now - came) as f32 - UNSEEN
    var out = motion.on && t < COMING && button < 0
    str.clear<f32>(&beads)
    if mac.FRAMED { ink.spot(ui, 0.0, 0.0, glass.whole(pal.W), pal.COMPACT, mac.corner(pal.COMPACT / 2.0), mac.backing()) } else if !mac.GLASS { glass.sheet(ui, 0.0, 0.0, wide, pal.COMPACT, pal.COMPACT / 2.0, mac.backing()) }
    var i = 0
    for i < n {
        var x = wide + 10.0 + 64.0 * i as f32
        var id = items.all[all[i]].id
        var c = ink.secondary()
        if i == button { c = 0xffffffff }
        var p = ink.symbol_pic(line_symbol(id), 22.0, 400, 0, 0.0, c)
        if !mac.GLASS {
            // There the buttons only grow in their places.
            f32 by = 1.0
            if out { by = motion.sprung(t, 0.36 + 0.09 * i as f32, 0.8) }
            var back = mac.backing()
            var side = 54.0 * by
            if mac.FRAMED {
                back = mac.shade()
                side = 40.0 * by
            }
            if i == button { back = ink.accent() }
            glass.sheet(ui, x + 27.0 - side / 2.0, 28.0 - side / 2.0, side, side, mac.corner(side / 2.0), back)
            if by == 1.0 { ink.middle(ui, x, 1.0, 54.0, 54.0, p) } else { ink.scaled(ui, p, x + 27.0, 28.0, by, libc.fminf(by, 1.0)) }
            pal.moving = pal.moving || out
        } else if out {
            // The last one rests at the window's edge, which would cut it if it went further, and they are as high as the window at most.
            f32 slow = 1.0
            f32 calm = 0.65
            if i == n - 1 {
                slow = 0.88
                calm = 0.92
            }
            var mid = wide - 6.0 + (x + 33.0 - wide) * motion.sprung(t, (0.36 + 0.09 * i as f32) * slow, calm)
            var size = libc.fminf(8.0 + 46.0 * motion.sprung(t, (0.42 + 0.13 * i as f32) * slow, calm), 56.0)
            beads.push(mid)
            beads.push(size / 54.0)
            // Beside that by what puts its pixels on the screen's where it rests.
            var aside = ink.half(x + 27.0 - p.width / 2.0) + p.width / 2.0 - x - 27.0
            emerge(ui, i, mid + aside, p, c, size / 54.0, t)
        } else { ink.middle(ui, x, 1.0, 54.0, 54.0, p) }
        if pal.tapped(40 + i, x, 1.0, 54.0, 54.0) { launcher.command(id) }
        i += 1
    }
    all.deinit()
    if beads.len() > 0 {
        pal.moving = true
        mac.compact_shape(pal.W + (wide - pal.W) * motion.sprung(t, 0.38, 0.62), &beads[0] as anyptr, n as i32, libc.fmaxf(72.0 - 156.0 * t, 8.0))
    } else if beading { mac.compact_shape(wide, null, 0, 0.0) }
    beading = beads.len() > 0
    mac.compact(1, n as i32, button as i32)
    return wide
}

// The symbol of button `i`, whose middle is at `x`, `t` seconds after the bar came: it goes with the button, and gets clear and sharp.
fn emerge(ptr<core.ui_core_t> ui, int i, f32 x, ink.pic_t p, u32 c, f32 by, f32 t) {
    var left = 1.0 - libc.fminf(libc.fmaxf((t - 0.2) / 0.32, 0.0), 1.0)
    left = left * left
    if left > 0.0 && left < 1.0 {
        for soft.len() <= i {
            soft.push(ink.pic_t{})
        }
        if soft[i].ok { soft[i].bitmap.rgba.deinit() }
        soft[i] = ink.soft(p, 10.0 * left, c)
        p = soft[i]
    }
    if left < 1.0 { ink.scaled(ui, p, x, ink.half(28.0 - p.height / 2.0) + p.height / 2.0, by, 1.0 - left) }
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

// Over all of the palette while a dialog asks.
const DIM = 0x57000000
motion.value_t dim = motion.value_t{}

fn shadow(ptr<core.ui_core_t> ui, f32 w, f32 h, f32 radius) { ink.spot(ui, 0.0, 0.0, w, h, radius, ink.fade(DIM, dim.now)) }

fn draw_circle(ptr<core.ui_core_t> ui) {
    if pal.over(8.0, 431.0, 36.0, 36.0) { ink.round(ui, 0.0, 0.0, 36.0, 36.0, 18.0, ink.row_hover()) }
    ink.round(ui, 11.0, 15.0, 14.0, 1.5, 0.75, ink.secondary())
    ink.round(ui, 11.0, 19.5, 8.0, 1.5, 0.75, ink.secondary())
    shadow(ui, 36.0, 36.0, 18.0)
}

fn draw_capsule(ptr<core.ui_core_t> ui) {
    f32 x = 4.0
    if verb_w > 0.0 {
        if pal.over(capsule.x + x, 435.0, verb_w, 28.0) { ink.round(ui, x, 4.0, verb_w, 28.0, 14.0, ink.row_hover()) }
        var w = ink.text(ui, x + 8.0, 10.5, verb, 12.0, 500, ink.primary())
        pal.cap(ui, x + 14.0 + w, 9.0, '↵')
        x += verb_w + 2.0
    }
    if has_actions {
        var w = capsule.w - 4.0 - x
        if pal.over(capsule.x + x, 435.0, w, 28.0) { ink.round(ui, x, 4.0, w, 28.0, 14.0, ink.row_hover()) }
        var t = ink.text(ui, x + 8.0, 10.5, words.t('Actions'), 12.0, 500, ink.secondary())
        pal.caps(ui, x + 14.0 + t, 9.0, '⌘K')
    }
    shadow(ui, capsule.w, 36.0, 18.0)
}

fn number(bool b):u64 {
    if b { return 1 }
    return 0
}

fn bottom() {
    // Under a dialog they are dim like the rest.
    var tint = number(ink.dark) | ((dim.now * 255.0) as int) as u64 << 4
    circle.show(tint * 2 + number(pal.over(8.0, 431.0, 36.0, 36.0)), 8.0, 431.0, 36.0, 36.0, 18.0)
    if pal.tapped(10, 8.0, 431.0, 36.0, 36.0) { open_app() }
    str.assign(&verb, verb_of())
    has_actions = acts()
    verb_w = 0.0
    if verb.len() > 0 { verb_w = 40.0 + ink.width(verb, 12.0, 500) }
    if verb_w == 0.0 && !has_actions {
        capsule.hide()
        return
    }
    f32 w = 8.0 + verb_w
    f32 more = 0.0
    if has_actions {
        more = 60.0 + ink.width(words.t('Actions'), 12.0, 500)
        w += more
        if verb_w > 0.0 { w += 2.0 }
    }
    var x = pal.W - 8.0 - w
    var on_verb = verb_w > 0.0 && pal.over(x + 4.0, 435.0, verb_w, 28.0)
    var on_more = has_actions && pal.over(x + w - 4.0 - more, 435.0, more, 28.0)
    capsule.x = x
    capsule.show(str.hash(verb) ^ (tint << 3 | number(on_verb) << 2 | number(on_more) << 1 | number(has_actions)), x, 431.0, w, 36.0, 18.0)
    if verb_w > 0.0 && pal.tapped(11, x + 4.0, 435.0, verb_w, 28.0) { perform(pal.RUN) }
    if has_actions && pal.tapped(12, x + w - 4.0 - more, 435.0, more, 28.0) { open_actions() }
}

// Lets the rows fade where they pass under the header and the bottom bar, the more the further there is to scroll.
fn dissolve(ptr<core.ui_core_t> ui, f32 w) {
    var l = &pal.list
    var most = l.content - l.view
    if most <= 0.0 { return }
    f32 top = 1.0 - 0.85 * smaller(l.at / 78.0, 1.0)
    f32 low = 1.0 - 0.75 * smaller((most - l.at) / 80.0, 1.0)
    band(ui, 0.0, w, 39.0, 0.0, top, 1.0)
    band(ui, pal.H - 80.0, w, 40.0, 1.0, low, 0.0)
}

// Two parts, each `half` high, from `y` on: from `a` to `b` and from there to `c`.
fn band(ptr<core.ui_core_t> ui, f32 y, f32 w, f32 half, f32 a, f32 b, f32 c) {
    // Into the glass behind the engine's picture, or its own background.
    if !mac.GLASS {
        // That has corners, which stay as they are.
        ui.stack().absolute().left(0.0).top(0.0).w_px(glass.whole(pal.W)).h_px(glass.whole(pal.H)).rounded(mac.corner(26.0)).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) { band_into(ui, y, w, half, a, b, c, ink.color(mac.backing())) })
    } else { band_into(ui, y, w, half, a, b, c, render.color_hex(0).alpha(0.0)) }
}

fn band_into(ptr<core.ui_core_t> ui, f32 y, f32 w, f32 half, f32 a, f32 b, f32 c, render.color_t back) {
    ink.paint(ui, 0.0, y, w, half * 2.0, fn(ptr<core.painter_t> p) {
        if a < 1.0 || b < 1.0 { p.dissolve(render.rect_new(0.0, 0.0, w, half), a, b, back) }
        if b < 1.0 || c < 1.0 { p.dissolve(render.rect_new(0.0, half, w, half), b, c, back) }
    })
}

fn smaller(f32 a, f32 b):f32 {
    if a < b { return a }
    return b
}

motion.value_t arrow = motion.value_t{}

// The button at the header's right that says which kinds the list has; gives where it starts.
fn filter(ptr<core.ui_core_t> ui):f32 {
    var name = clips.filter_name(pal.filter)
    var symbol = clips.filter_symbol(pal.filter)
    if pal.mode == pal.EMOJI {
        name = emoji.filter_name(pal.filter)
        symbol = emoji.filter_symbol(pal.filter)
    } else if pal.mode == pal.FILES {
        name = files.filter_name(pal.filter)
        symbol = files.filter_symbol(pal.filter)
    }
    var a = ink.symbol_pic(symbol, 14.0, 500, 0, 0.0, ink.secondary())
    var t = ink.text_pic(name, 12.0, 500, 0, 0.0, ink.secondary())
    var b = ink.turned_pic('chevron.down', 10.0, 600, ink.secondary(), 3.1415927 * arrow.arrow(menu.open == menu.FILTER))
    // The symbol has a place of 14, whatever its own width.
    var w = 42.0 + t.width + b.width
    var x = pal.W - 16.0 - w
    var back = 0 as u32
    if pal.over(x, 14.0, w, 28.0) { back = ink.row_hover() }
    ink.spot(ui, x, 14.0, w, 28.0, 8.0, back)
    ink.put(ui, a, ink.half(x + 14.75 - a.width / 2.0), ink.half(28.0 - a.height / 2.0))
    ink.put(ui, t, x + 28.0, 20.5)
    ink.put(ui, b, x + 34.0 + t.width, ink.half(28.0 - b.height / 2.0))
    if pal.tapped(21, x, 14.0, w, 28.0) { open_filter() }
    return x
}

fn header(ptr<core.ui_core_t> ui, f32 wide, bool folded) {
    if pal.mode == pal.LAUNCHER {
        ink.symbol(ui, 16.0, 10.0, 22.0, 36.0, 'magnifyingglass', 18.0, 500, ink.label2())
    } else {
        var c = ink.between(ink.secondary(), ink.primary(), motion.hover(20, pal.over(16.0, 10.0, 22.0, 36.0)))
        ink.symbol(ui, 16.0, 10.0, 22.0, 36.0, 'chevron.left', 18.0, 500, c)
        if pal.tapped(20, 16.0, 10.0, 22.0, 36.0) && !go_back() { hide(1) }
    }
    var end = wide - 16.0
    if folded { end = wide - 10.0 } else if pal.mode != pal.LAUNCHER && pal.mode != pal.SUMS { end = filter(ui) - 8.0 }
    // Where nothing is in the header, the window can be taken along.
    if store.on('draggable', false) {
        var free = pal.over(0.0, 0.0, wide, 10.0) || pal.over(0.0, 10.0, 16.0, 36.0) || pal.over(38.0, 10.0, 12.0, 36.0)
        if pal.mode == pal.LAUNCHER { free = free || pal.over(16.0, 10.0, 22.0, 36.0) }
        if pal.query.text.len() == 0 && pal.query.part.len() == 0 { free = free || pal.over(50.0, 10.0, end - 50.0, 36.0) }
        if pal.pressed && free && mac.panel_drag() { pal.rest() }
    }
    // A caret stands only where the keyboard is.
    var there = menu.open == menu.NONE
    var caret = pal.query.show(ui, 30, 50.0, 16.0, end - 50.0, 24.0, 20.0, words.t(prompt()), there && !dialog.open)
    var line = render.rect_new(caret, 16.0, 2.0, 24.0)
    if !there { line = render.rect_new(menu.x + 18.0, menu.field_y(), 2.0, 16.0) }
    // What takes the keyboard and tells the input method where to open. It draws nothing, so it has no size.
    var field = ui.canvas(core.sizing_fixed(0.0), core.sizing_fixed(0.0)).ime().pointer_events_none().paint(fn(ptr<core.painter_t> p) { p.ime_caret(line) })
    if !field.focused { ui.focus(field) }
}

fn prompt():string {
    if pal.mode == pal.CLIPS { return 'Type to filter entries…' }
    if pal.mode == pal.EMOJI { return 'Search emoji and symbols…' }
    if pal.mode == pal.FILES { return 'Search files and folders…' }
    if pal.mode == pal.SUMS { return 'Do math, convert units, or search your past calculations…' }
    return 'Search for apps and commands…'
}

fn body(ptr<core.ui_core_t> ui) {
    var w = list_width()
    pal.list.view = pal.BOTTOM - pal.TOP
    if pal.over(0.0, pal.TOP, w, pal.list.view) && ui.ctx.input.scroll != 0.0 {
        pal.list.scroll(ui.ctx.input.scroll)
        pal.rest()
        pal.follow = 0
    }
    if pal.follow == 1 { pal.list.at = 0.0 }
    if pal.follow == 2 || pal.selection > 0 && pal.follow == 1 { reveal() }
    pal.follow = 0
    pal.list.limit()
    if pal.mode == pal.CLIPS { clips.draw(ui) } else if pal.mode == pal.EMOJI { emoji.draw(ui) } else if pal.mode == pal.FILES { files.draw(ui) } else if pal.mode == pal.SUMS { history.draw(ui) } else { launcher.draw(ui) }
    dissolve(ui, w)
    if pal.mode == pal.CLIPS { clips.draw_side(ui) } else if pal.mode == pal.FILES { files.draw_side(ui) }
    pal.list.bar(ui, 70, w, pal.TOP)
}

// Does what the frame's keys and clicks asked of the palette itself.
fn settle() {
    var wish = pal.wish
    pal.wish = 0
    if wish == pal.TO_ACTIONS { open_actions() } else if wish == pal.TO_CLIPS { push(pal.CLIPS, '') } else if wish == pal.TO_SUMS { push(pal.SUMS, '') } else if wish == pal.TO_ASK {
        menu.close()
        asked(pal.query_to_be)
    } else if wish == pal.TO_EMOJI { push(pal.EMOJI, '') } else if wish == pal.TO_FILES { push(pal.FILES, '') } else if wish == pal.TO_FIND { push(pal.FILES, pal.query.text) } else if wish == pal.TO_PASTE_NEXT { clips.paste_next() } else if wish == pal.TO_QUIT { quit = true } else if wish != 0 {
        hide(0)
        var pane = 'general'
        if wish == pal.TO_ABOUT { pane = 'about' } else if wish == pal.TO_FALLBACKS { pane = 'fallbacks' }
        str.assign(&settings, pane)
    }
    var leave = pal.leave
    pal.leave = 0
    if leave > 0 { hide(2 - leave) }
    if pal.action.len() > 0 {
        hide(0)
        actions.run(pal.action)
        str.assign(&pal.action, '')
    }
}

fn under(f32 x, f32 w):bool { return pal.px >= x && pal.px < x + w && pal.py >= 431.0 && pal.py < 467.0 }

pub fn ui(ptr<core.ui_core_t> ui) {
    pal.next_due = 0.0
    pal.moving = false
    pal.again = false
    read(ui)
    pal.covered = under(8.0, 36.0) || (capsule.shown && under(capsule.x, capsule.w))
    if menu.open != menu.NONE {
        menu.place()
        var hit = menu.point()
        if hit == -1 {
            menu.close()
            swallow = true
        } else if hit > 0 { picked(hit) } else if ui.ctx.input.scroll != 0.0 { menu.wheel(ui.ctx.input.scroll) }
    }
    if pal.right && !swallow { pal.rest() }
    pal.blocked = menu.open != menu.NONE || swallow || dialog.open
    if pal.released { swallow = false }
    update()
    if dialog.open { dim.ease(1.0, 0.12) } else { dim.ease(0.0, 0.10) }
    var folded = compact()
    if folded && !folded_before { came = pal.now }
    folded_before = folded
    f32 high = pal.H
    if folded { high = pal.COMPACT }
    mac.panel_height(high)
    ui.stack().absolute().left(0.0).top(0.0).w_px(pal.W).h_px(high).children(fn(ptr<core.ui_core_t> ui) {
        f32 wide = pal.W
        if folded { wide = draw_buttons(ui) } else {
            mac.compact(0, 0, -1)
            if !mac.GLASS { ink.spot(ui, 0.0, 0.0, glass.whole(pal.W), glass.whole(pal.H), mac.corner(26.0), mac.backing()) }
            body(ui)
        }
        header(ui, wide, folded)
        if !mac.GLASS && !mac.FRAMED && !folded { glass.edge(ui, 0.0, 0.0, pal.W, pal.H, 26.0) }
        if mac.GLASS || !folded { shadow(ui, pal.W, pal.H, mac.corner(26.0)) }
    })
    if folded {
        circle.hide()
        capsule.hide()
    } else {
        bottom()
        circle.over(ui)
        // The menu that opens from it covers it.
        if menu.open != menu.ACTIONS { capsule.over(ui) }
    }
    settle()
    if menu.open == menu.NONE { sheet.hide() } else {
        menu.place()
        menu.settle()
        sheet.show(menu.key(), menu.x, menu.y, menu.w, menu.h, 16.0)
        sheet.over(ui)
    }
    if dialog.open { pal.lead(null, 0, 0.0, 0.0) } else if menu.open != menu.NONE { pal.lead(&pal.menu_query, sheet.slot, 0.0, 0.0) } else { pal.lead(&pal.query, 0, 0.0, 0.341 * dim.now) } // as DIM
    if menu.open == menu.NONE { pal.blink(ui, 0.0, 0.0) } else { pal.blink(ui, menu.x, menu.y) }
    pal.next_frame()
}
