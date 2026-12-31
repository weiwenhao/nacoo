// settings.x: the settings' window, a process of its own: the sidebar and its search, the way back and forward, a page, the loop
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.catalog
import nacoo.src.dialog
import nacoo.src.drop
import nacoo.src.entries
import nacoo.src.form
import nacoo.src.glass
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.panes
import nacoo.src.rank
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

const WIDE = 900.0
const HIGH = 700.0
const SIDE = 232.0

// --- the page, and those before and after it --------------------------------------------------------------------------------

int page = 0
vec<int> back = []
vec<int> forward = []

fn turn(int to) {
    page = to
    form.list.at = 0.0
    form.left()
    entries.stop()
    form.filter.write('')
    panes.look(panes.pages[page].id)
    mac.window_name(words.t(panes.pages[page].title))
    pal.again = true
}

fn visit(int to) {
    if to < 0 || to == page { return }
    back.push(page)
    str.clear<int>(&forward)
    turn(to)
}

// One step along the way: from the end of one list to the other.
fn step(ptr<vec<int>> from, ptr<vec<int>> to) {
    var n = from.len()
    if n == 0 { return }
    to.push(page)
    var i = (*from)[n - 1]
    str.cut<int>(from, n - 1)
    turn(i)
}

// --- the search over the settings -------------------------------------------------------------------------------------------

pal.field_t query = pal.field_t{}
// What was looked for last, and the hit that was chosen, -1 for none.
string asked = ''
int chosen = -1
pal.list_t side = pal.list_t{}

fn stay() {}

fn searches():bool { return str.trim(query.text).len() > 0 }

fn update() {
    if query.text == asked { return }
    str.assign(&asked, query.text)
    chosen = -1
    side.at = 0.0
    catalog.search(asked)
}

fn choose(int i) {
    if i < 0 || i >= catalog.found.len() { return }
    chosen = i
    side.reveal(32.0 + 39.0 * i as f32, 71.0 + 39.0 * i as f32)
    var e = &catalog.all[catalog.found[i]]
    visit(e.page)
    if e.leads == catalog.SECTION { form.seek(e.section, true) } else if e.leads == catalog.ROW { form.seek(e.key, false) }
    pal.again = true
}

// --- keys -------------------------------------------------------------------------------------------------------------------

fn escape() {
    if entries.forget_alias() { return }
    if form.typing == 'search' || form.typing.len() == 0 { query.write('') }
    form.left()
}

fn key(core.shortcut_t s) {
    if drop.key(s) { return }
    var m = s.mods
    pal.again = true
    if s.key.kind == 0 && m.cmd && !m.ctrl && !m.alt && !m.shift {
        if s.key.ch == 102 {
            form.enter('search', &query, stay)
            query.select_all()
            return
        }
        if s.key.ch == 119 || s.key.ch == 113 {
            over = true
            return
        }
    }
    if s.key.kind != 0 {
        var k = s.key.named
        if k == core.KEY_ESCAPE {
            escape()
            return
        }
        if k == core.KEY_ENTER {
            panes.returned()
            return
        }
        if (k == core.KEY_UP || k == core.KEY_DOWN) && (form.typing.len() == 0 || form.typing == 'search') {
            var by = 1
            if k == core.KEY_UP { by = -1 }
            if searches() {
                form.left()
                choose(chosen + by)
            } else if page + by >= 0 && page + by < panes.pages.len() { visit(page + by) }
            return
        }
    }
    if form.typed != null { form.typed.key(s) }
}

fn typed(string s) {
    if !drop.open && form.typed != null { form.typed.put(s) }
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

ptr<glass.part_t> nav = null

fn draw_nav(ptr<core.ui_core_t> ui) {
    var a = ink.fade(ink.label(), 0.3)
    var b = a
    if back.len() > 0 { a = ink.label() }
    if forward.len() > 0 { b = ink.label() }
    ink.symbol(ui, 7.5, 6.0, 24.0, 24.0, 'chevron.backward', 17.0, 400, a)
    ink.symbol(ui, 41.5, 6.0, 24.0, 24.0, 'chevron.forward', 17.0, 400, b)
    ink.round(ui, 36.0, 8.0, 1.0, 20.0, 0.0, ink.shade(0.05)) // drawn by the system: between two buttons of a toolbar
}

fn bit(bool b):u64 {
    if b { return 1 }
    return 0
}

fn bar(ptr<core.ui_core_t> ui) {
    ink.cut(ui, 333.0, 16.5, form.wide - 353.0, words.t(panes.pages[page].title), 15.0, 700, ink.shade(0.70)) // drawn by the system: a window's title
    nav.show(bit(back.len() > 0) | bit(forward.len() > 0) << 1 | bit(ink.dark) << 2, 248.0, 8.0, 73.0, 36.0, 18.0)
    if pal.tapped(1, 248.0, 8.0, 36.5, 36.0) { step(&back, &forward) }
    if pal.tapped(2, 284.5, 8.0, 36.5, 36.0) { step(&forward, &back) }
}

fn field(ptr<core.ui_core_t> ui) {
    ink.round(ui, 18.0, 61.0 - UP, 212.0, 28.0, 14.0, ink.shade(0.07)) // drawn by the system: a sidebar's search field
    if form.typing == 'search' { pal.border(ui, 15.0, 58.0 - UP, 218.0, 34.0, 17.0, 3.5, ink.focus()) }
    ink.symbol(ui, 23.5, 65.0 - UP, 20.0, 20.0, 'magnifyingglass', 13.0, 400, ink.label2())
    if query.text.len() == 0 { ink.text(ui, 46.0, 67.0 - UP, words.t('Search'), 13.0, 400, ink.shade(0.42)) } // drawn by the system: what it says
    if pal.pressed && pal.over(18.0, 61.0 - UP, 190.0, 28.0) { form.enter('search', &query, stay) }
    form.text(ui, 3, 'search', &query, 46.0, 67.0 - UP, 160.0, 13.0, stay)
    if query.text.len() > 0 {
        ink.symbol(ui, 206.5, 65.5 - UP, 20.0, 20.0, 'xmark.circle.fill', 13.0, 400, ink.label2())
        if pal.tapped(4, 206.0, 65.0 - UP, 20.0, 20.0) {
            query.write('')
            form.enter('search', &query, stay)
        }
    }
}

// Where the window has no buttons of its own in the sidebar, all of it stands higher.
const UP = mac.SIDEBAR
const LIST = 85.0 - UP

// The window has the keyboard.
bool front = true

// A line of the sidebar, `h` high: its tile and its name, over `more` if there is any. Gives whether it was pressed.
fn line(ptr<core.ui_core_t> ui, f32 y, f32 h, bool on, ptr<panes.page_t> of, string name, string more):bool {
    var c = ink.primary()
    var c2 = ink.label2()
    if on && front && form.typing.len() == 0 {
        ink.round(ui, 18.0, y, 212.0, h, 8.0, ink.chosen())
        c = 0xffffffff
        c2 = 0xbfffffff // drawn by the system: what is less important in a chosen line
    } else if on { ink.round(ui, 18.0, y, 212.0, h, 8.0, ink.resting()) }
    ink.put(ui, ink.tile_pic(of.symbol, of.tint, 20.0, 1.0), 24.0, ink.half(y + h / 2.0 - 10.0))
    if more.len() > 0 {
        ink.cut(ui, 52.0, y + 4.0, 172.0, name, 13.0, 400, c)
        ink.put(ui, ink.text_pic(more, 10.0, 400, mac.MIDDLE, 172.0, c2), 52.0, y + 22.0)
    } else { ink.cut(ui, 52.0, y + 7.5, 172.0, name, 13.0, 400, c) }
    return pal.pressed && pal.py >= 93.0 && pal.over(18.0, y, 212.0, h)
}

fn group(ptr<core.ui_core_t> ui, f32 y, string title) {
    ink.text(ui, 22.0, y + 15.5, words.t(title), 11.0, 600, ink.shade(0.32)) // drawn by the system: a title in a sidebar
}

fn sidebar(ptr<core.ui_core_t> ui) {
    var y = LIST - side.at
    if searches() {
        if catalog.found.len() == 0 {
            nothing(ui)
            return
        }
        group(ui, y, 'Results')
        y += 32.0
        var i = 0
        for i < catalog.found.len() {
            var e = &catalog.all[catalog.found[i]]
            if y < form.high && y > 40.0 && line(ui, y, 39.0, i == chosen, &panes.pages[e.page], e.title, e.crumb) {
                form.left()
                choose(i)
            }
            y += 39.0
            i += 1
        }
    } else {
        var i = 0
        for i < panes.pages.len() {
            var p = &panes.pages[i]
            if i == 0 || panes.pages[i - 1].group != p.group {
                group(ui, y, p.group)
                y += 32.0
            }
            if line(ui, y, 32.0, i == page, p, words.t(p.title), '') { visit(i) }
            y += 32.0
            i += 1
        }
    }
    side.view = form.high - 8.0 - LIST
    side.content = y + side.at + 8.0 - LIST
    side.limit()
}

// As the system says that a search found nothing: the words, the places and the sizes are its own.
fn nothing(ptr<core.ui_core_t> ui) {
    f32 left = 40.0
    f32 wide = SIDE - 64.0
    var title = 'No Results for “%@”'
    var more = 'Check the spelling or try a new search.'
    if words.chinese {
        title = '未找到“%@”的相关结果'
        more = '检查拼写或尝试新搜索词。'
    }
    var a = ink.para_pic(words.fill(title, str.trim(query.text)), 26.0, 700, mac.CENTER, wide, 0, 32.0, ink.label2())
    var b = ink.para_pic(more, 13.0, 400, mac.CENTER, wide, 0, 16.0, ink.label2())
    var y = ink.half((form.high + 2.0 - a.height - b.height) / 2.0)
    ink.symbol(ui, left, y, wide, 43.0, 'magnifyingglass', 36.0, 400, ink.label3())
    ink.put(ui, a, left, y + 63.5)
    ink.put(ui, b, left, y + 74.5 + a.height)
}

// What is behind the page: the glass behind the engine's picture, or its own background.
fn behind():render.color_t {
    if mac.GLASS { return render.color_hex(0).alpha(0.0) }
    return ink.color(ink.page())
}

fn dissolve(ptr<core.painter_t> p) {
    p.dissolve(render.rect_new(0.0, 0.0, form.wide - 250.0, 38.0), 0.0, 0.0, behind())
    p.dissolve(render.rect_new(0.0, 38.0, form.wide - 250.0, 12.0), 0.0, 1.0, behind())
}

pub type settings_t:core.app_t = struct {
    bool ready
}

pub fn settings_t.ui(*self, ptr<core.ui_core_t> ui) {
    str.next_frame()
    ink.next_frame()
    pal.next_due = 0.0
    pal.moving = false
    pal.again = false
    var in_ = &ui.ctx.input
    pal.point(in_)
    pal.blocked = dialog.open || drop.open
    if !dialog.open { drop.point(in_.scroll) }
    if !dialog.open && entries.recording.len() == 0 {
        if form.typed != null { pal.keys(in_, form.typed, key, typed) } else { pal.keys(in_, &query, key, typed) }
    }
    update()
    if in_.scroll != 0.0 && !pal.blocked {
        if pal.px < 8.0 + SIDE { side.scroll(in_.scroll) } else {
            form.list.scroll(in_.scroll)
            entries.stop()
        }
    }
    form.glide()
    entries.look()
    form.held = false
    // Its row may be out of sight.
    if form.typed != null { form.typed.bar = render.rect_t{} }
    if !mac.GLASS {
        ink.round(ui, 0.0, 0.0, form.wide, form.high, 0.0, ink.page())
        glass.sheet(ui, 8.0, 8.0, SIDE, form.high - 16.0, 18.0, ink.aside())
    }
    form.page(ui, fn(ptr<core.ui_core_t> ui) { panes.draw(ui, panes.pages[page].id) })
    if form.list.at > 0.0 { ink.paint(ui, 250.0, 0.0, form.wide - 250.0, 50.0, dissolve) }
    form.list.bar(ui, 5, form.wide, form.BAR)
    sidebar(ui)
    field(ui)
    bar(ui)
    nav.over(ui)
    if pal.pressed && !form.held { form.left() }
    entries.show(ui)
    drop.show(ui)
    panes.dialogs(ui)
    if form.typing.len() > 0 {
        var line = form.caret
        // What takes the keyboard and tells the input method where to open. It draws nothing, so it has no size.
        var f = ui.canvas(core.sizing_fixed(0.0), core.sizing_fixed(0.0)).ime().pointer_events_none().paint(fn(ptr<core.painter_t> p) { p.ime_caret(line) })
        if !f.focused { ui.focus(f) }
    }
    // The rows dissolve under the bar.
    if dialog.open { pal.lead(null, 0, 0.0, 0.0) } else { pal.lead(form.typed, 0, 50.0, 0.0) }
    pal.blink(ui, 0.0, 0.0)
    if panes.watches(panes.pages[page].id) { pal.due(1.0) }
    pal.next_frame()
}

// --- the loop ---------------------------------------------------------------------------------------------------------------

bool over = false
int applied = 0
string language = ''

fn look() {
    mac.look(store.num('look', 0) as i32)
    ink.look()
    pal.again = true
}

// The settings in force, for this window.
fn apply() {
    applied = store.version
    motion.on = store.on('motion', true)
    mac.motion(motion.on)
    var now = store.get('language')
    look()
    if applied > 1 && now == language && items.all.len() > 0 { return }
    str.assign(&language, now)
    words.choose(now)
    catalog.forget()
    str.assign(&asked, '')
    items.build()
    mac.window_name(words.t(panes.pages[page].title))
}

fn happened(int what, int value, string text) {
    pal.again = true
    if what == mac.APPS { items.build() } else if what == mac.LOOK { look() } else if what == mac.KEY { entries.pressed(value) } else if what == mac.PRESS { dialog.press(value) } else if what == mac.POINT {
        var gap = str.find(text, ' ', 0)
        dialog.point(value, str.number(text) as f32, str.number(str.sub(text, gap + 1, text.len())) as f32)
    } else if what == mac.TOLD { told(text) }
}

// What the launcher says.
fn told(string text) {
    if text == 'settings' { store.read() } else if text == 'indexed' { panes.walked(true) } else if text == 'unindexed' { panes.walked(false) } else if str.starts(text, 'items:') { panes.counted(str.number(str.sub(text, 6, text.len()))) } else if str.starts(text, 'seen:') { panes.seen(str.number(str.sub(text, 5, text.len()))) } else if text == 'quit' { over = true } else if str.starts(text, 'page:') {
        visit(panes.find(str.sub(text, 5, text.len())))
        mac.panel_show()
    }
}

// `first` is the page to begin with.
// Apart from main, which has a window of its own.
#inline never
pub fn run(string first) {
    back = vec<int>.alloc(&ac.heap, 0, 0)
    forward = vec<int>.alloc(&ac.heap, 0, 0)
    query = pal.field(pal.IN_SIDEBAR)
    nav = ac.new(glass.part_t{slot: 0, draw: draw_nav})
    form.start()
    entries.start()
    items.everything = true
    words.choose(store.get('language'))
    // It looks for the apps by itself while the window is made.
    if mac.scan(store.lines(store.list('scopes', mac.SCOPES))) { items.build() }
    mac.app(1)
    // As in main: the end of the launch, before there is a window.
    core.platform_native_pump()
    var s = settings_t{}
    var nat = pal.window(core.app_runner_app_for(&s), WIDE, HIGH, true, null)
    if !nat.has_window || !mac.window(nat.handle, 'Nacoo', WIDE, HIGH, SIDE) {
        println(mac.NO_WINDOWS)
        return
    }
    nat.view_unhide()
    nat.window_visible = true
    apply()
    if panes.find(first) > 0 { page = panes.find(first) }
    turn(page)
    nat.runner.start()
    f64 wake = 0.0
    for nat.runner.running && nat.runner.window_open {
        var p = mac.pool()
        pal.now = pal.seconds()
        var due = pal.again || (wake > 0.0 && pal.now >= wake)
        if mac.pump(nat) > 0 { due = true }
        var e = mac.next()
        for e[0] != mac.NONE {
            happened(e[0], e[1], e[2])
            e = mac.next()
        }
        if store.version != applied { apply() }
        if panes.watches(panes.pages[page].id) && panes.ask() { mac.tell('allowed') }
        if panes.pages[page].id == 'file-search' { panes.count() }
        if !nat.runner.window_focused { entries.stop() }
        if front != nat.runner.window_focused {
            front = !front
            pal.again = true
        }
        if due || pal.again {
            form.wide = nat.runner.width
            form.high = nat.runner.height
            form.end = form.wide - 30.0
            mac.together(0)
            nat.runner.ui.ctx.repaint = true
            var out = nat.frame_step(pal.now)
            nat.apply_frame_output(&out)
            mac.flush()
            wake = pal.next_due
            if wake == 0.0 || (out.has_wake && out.wake < wake) { wake = out.wake }
            if out.repaint { pal.again = true }
            if pal.moving { if mac.PACED { pal.again = true } else { mac.next_picture() } }
            // The release of the button that opened a menu went to the menu.
            if form.settle() { nat.runner.ui.ctx.input.down = false }
        }
        if over { break }
        var until = pal.now + 3600.0
        if pal.again || store.version != applied { until = pal.now } else if wake > 0.0 { until = wake }
        var beat = dialog.tick()
        if beat > 0.0 && beat < until { until = beat }
        var at = nat.poll(pal.now)
        if at[0] && at[1] < until { until = at[1] }
        var ms = (until - pal.seconds()) * 1000.0 + 1.0
        if ms < 0.0 || until <= pal.now { ms = 0.0 }
        nat.wait_native_events(ms as i32)
        mac.drain(p)
    }
}
