// card.x: the calculator's card: what comes of the query, above the rows of the launcher and of the calculator's history
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.calc
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.pal
import nacoo.src.store
import nacoo.src.str
import nacoo.src.sums
import nacoo.src.words

// What the query comes to, its strings kept; not ok: it is no calculation, and there is no card.
pub calc.answer_t now = calc.answer_t{}
string asked = ''
// In whole seconds: no answer has more of the time.
int asked_at = 0
int seen_place = 0
// Counts changes.
pub int version = 1

pub fn start() {
    left.runs = vec<run_t>.alloc(&ac.heap, run_t{}, 0)
    right.runs = vec<run_t>.alloc(&ac.heap, run_t{}, 0)
    carets = vec<f32>.alloc(&ac.heap, 0.0, 0)
}

// --- how numbers are written ------------------------------------------------------------------------------------------------

calc.place_t place = calc.place_t{}
// Counts changes; 0: it has to be asked for.
int placed = 0
int seen_store = 0

// The panel comes: the user may be somewhere else since.
pub fn coming() { seen_store = 0 }

pub fn region_format(vec<string> r):calc.format_t { return calc.format(r[0], r[1], str.number(r[2]), str.number(r[3])) }

fn look() {
    if placed > 0 && seen_store == store.version { return }
    seen_store = store.version
    placed += 1
    var r = str.split(mac.region(), 9)
    str.assign(&place.zone, r[4])
    place.first_day = str.number(r[5])
    place.min_days = str.number(r[6])
    var f = calc.format('.', ',', 3, 0)
    if store.get('calculator.format') != 'english' { f = region_format(r) }
    // What `r` has goes with the frame.
    str.assign(&place.format.decimal, f.decimal)
    str.assign(&place.format.group, f.group)
    place.format.first = f.first
    place.format.other = f.other
    r.deinit()
}

pub fn format():ptr<calc.format_t> {
    look()
    return &place.format
}

// --- the answer -------------------------------------------------------------------------------------------------------------

pub fn there():bool { return now.ok }
// Whether something can be done with it.
pub fn acts():bool { return now.ok && !now.failed }

// Answers the query, or does so again when what the answer depends on is another.
pub fn ask(string query) {
    if query.len() == 0 && !now.ok {
        str.assign(&asked, '')
        return
    }
    look()
    var second = pal.clock() as int
    if asked == query && seen_place == placed && (!now.ok || !now.timed || asked_at == second) { return }
    place.now = pal.clock()
    var a = calc.answer(query, &place)
    str.assign(&asked, query)
    asked_at = second
    var same = seen_place == placed && a.ok == now.ok && a.failed == now.failed && a.expression == now.expression && a.shown == now.shown && a.source == now.source && a.target == now.target
    seen_place = placed
    now.chains = a.chains
    now.timed = a.timed
    str.assign(&now.copied, a.copied)
    if same { return }
    now.ok = a.ok
    now.failed = a.failed
    str.assign(&now.expression, a.expression)
    str.assign(&now.shown, a.shown)
    str.assign(&now.source, a.source)
    str.assign(&now.target, a.target)
    version += 1
    if now.ok { lay_out() }
}

// --- the two sides ----------------------------------------------------------------------------------------------------------

// A part of a text in one color, and where it begins.
type run_t = struct {
    int from
    int to
    f32 x
    bool dim
}

type side_t = struct {
    string text
    f32 size
    f32 wide
    f32 high // of the text
    f32 tall // with what is under it
    vec<run_t> runs
}

side_t left = side_t{}
side_t right = side_t{}
vec<f32> carets = []

// How high the card is.
pub f32 tall = 0.0

const SIZE = 22.0
// A longer text gets smaller, up to this.
const SMALLEST = 13.2
const WIDE = 734.0
const ARROW = 17.0
// How far from the card's edge a side begins, how wide it is, and what its text has of that.
const IN = 12.0
const SIDE = 346.5
const ROOM = 330.5

const JOINS = ' to of off on as from ago at tip ratio average avg mean sum total round nearest and is what the next last + - × ÷ ^ → -> mod '

// Whether the word only joins the values around it. `in` joins two units and follows one: in `10 in in cm` only the second does.
fn joins(vec<string> all, int i):bool {
    var w = str.lower(all[i])
    if w.len() > 0 && str.has(JOINS, str.cat3(' ', w, ' ')) { return true }
    return w == 'in' && i > 0 && i + 1 < all.len() && str.lower(all[i + 1]) != 'in'
}

fn mark(ptr<side_t> s, int from, int to, bool dim) {
    var n = s.runs.len()
    if to == from { return }
    if n > 0 && s.runs[n - 1].dim == dim {
        s.runs[n - 1].to = to
        return
    }
    s.runs.push(run_t{from: from, to: to, x: carets[from], dim: dim})
}

fn lay(ptr<side_t> s, string text, string under, int weight) {
    var size = SIZE as f32
    var wide = ink.width(text, size, weight)
    for wide > ROOM && size > SMALLEST {
        size = libc.fmaxf(libc.fminf(size - 0.25, size * (ROOM / wide + 0.02)), SMALLEST)
        wide = ink.width(text, size, weight)
    }
    var shown = text
    if wide > ROOM { shown = mac.shortened_text(text, size, weight, 0, ROOM) }
    str.assign(&s.text, shown)
    s.size = size
    s.wide = ink.width(shown, size, weight)
    mac.text_carets(shown, size, weight, 0, &carets)
    str.clear<run_t>(&s.runs)
    var all = str.split(shown, 32)
    var at = 0
    var i = 0
    for i < all.len() {
        var end = at + all[i].len()
        if joins(all, i) { mark(s, at, end, true) } else {
            var from = at
            var k = at
            for k < end {
                if shown[k] == 40 || shown[k] == 41 {
                    mark(s, from, k, false)
                    mark(s, k, k + 1, true)
                    from = k + 1
                }
                k += 1
            }
            mark(s, from, end, false)
        }
        at = end + 1
        i += 1
    }
    all.deinit()
    s.high = ink.text_pic(shown, size, weight, 0, 0.0, ink.label()).height
    s.tall = s.high
    if under.len() > 0 { s.tall += 25.0 }
}

fn lay_out() {
    if now.failed {
        tall = 72.0
        return
    }
    var f = format()
    lay(&left, calc.localized_expression(now.expression, f), now.source, 500)
    lay(&right, calc.localized(now.shown, f), now.target, 600)
    tall = 56.0 + libc.ceilf(libc.fmaxf(left.tall, right.tall))
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

fn draw_side(ptr<core.ui_core_t> ui, ptr<side_t> s, string under, int weight, f32 middle, f32 y) {
    var x = ink.half(middle - s.wide / 2.0)
    var top = ink.half(y - s.tall / 2.0)
    var i = 0
    for i < s.runs.len() {
        var r = s.runs[i]
        var c = ink.label()
        if r.dim { c = ink.tertiary() }
        ink.text(ui, ink.half(x + r.x), top, str.sub(s.text, r.from, r.to), s.size, weight, c)
        i += 1
    }
    if under.len() == 0 { return }
    var size = 10.0 as f32
    for ink.width(under, size, 400) > ROOM - 12.0 && size > 6.0 {
        size -= 0.25
    }
    var p = ink.text_pic(under, size, 400, 0, ROOM - 12.0, ink.label2())
    x = ink.half(middle - p.width / 2.0)
    top += s.high + 8.0
    ink.round(ui, x - 6.0, top, p.width + 12.0, 17.0, 6.0, ink.surface())
    ink.put(ui, p, x, top + 2.0)
}

fn message(ptr<core.ui_core_t> ui, f32 x, f32 y) {
    var t = ink.text_pic(now.shown, 13.0, 400, 0, WIDE - 60.0, ink.label2())
    var p = ink.symbol_pic('exclamationmark.triangle', 13.0, 400, mac.LAYERS, 0.0, ink.label2())
    var wide = p.width + 8.0 + t.width
    // The empty half of a full stop at the end does not count.
    if str.ends(now.shown, '。') { wide -= 6.5 }
    var from = ink.half(x + (WIDE - wide) / 2.0)
    ink.put(ui, p, from, ink.half(y + 36.0 - p.height / 2.0))
    ink.put(ui, t, from + p.width + 8.0, y + 28.0)
}

// The part 990 of the page and its first row; it does what the pointer asks of it.
pub fn draw(ptr<core.ui_core_t> ui, f32 y) {
    var x = 8.0 as f32
    pal.row_back(ui, x, y, WIDE, tall, pal.selection == 0)
    ink.round(ui, x, y, WIDE, tall, 10.0, ink.box())
    if now.failed { message(ui, x, y) } else {
        var line = y + tall / 2.0
        draw_side(ui, &left, now.source, 500, x + IN + SIDE / 2.0, line)
        ink.symbol(ui, x + IN + SIDE, line - 10.0, ARROW, 20.0, 'arrow.right', 15.0, 600, ink.label3())
        draw_side(ui, &right, now.target, 600, x + WIDE - IN - SIDE / 2.0, line)
    }
    var tapped = pal.tapped_row(990, x, y, WIDE, tall)
    if pal.right && acts() && pal.over_row(x, y, WIDE, tall) {
        pal.selection = 0
        pal.wish = pal.TO_ACTIONS
    } else if tapped {
        pal.selection = 0
        perform(pal.RUN)
    }
}

// --- what can be done -------------------------------------------------------------------------------------------------------

pub fn actions() {
    menu.begin(calc.localized_expression(now.expression, format()))
    menu.add(pal.RUN, words.t('Copy Answer'), 'doc.on.doc', '↵')
    if now.chains { menu.add(pal.SECOND, words.t('Put Answer in Search Bar'), 'text.cursor', '⌘↵') }
    menu.add(pal.COPY_SUM, words.t('Copy Calculation'), 'doc.on.doc.fill', '⇧⌘↵')
}

pub fn perform(int what):bool {
    if !acts() || (what != pal.RUN && what != pal.SECOND && what != pal.COPY_SUM) { return false }
    if what == pal.SECOND && (!now.chains || pal.query.part.len() > 0) { return false }
    sums.record(now.expression, now.shown, now.copied)
    var copied = calc.localized(now.copied, format())
    if what == pal.SECOND {
        str.assign(&pal.query_to_be, copied)
        pal.wish = pal.TO_ASK
        return true
    }
    if what == pal.COPY_SUM { copied = str.cat3(calc.localized_expression(now.expression, format()), ' = ', copied) }
    pal.leave = 2
    mac.clip_text(copied)
    return true
}
