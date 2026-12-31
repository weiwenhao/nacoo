// history.x: the page of the calculator: what was calculated before, below the answer to what is typed
import allocator as ac
import cpui.src.core
import nacoo.src.calc
import nacoo.src.card
import nacoo.src.clips
import nacoo.src.dialog
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.pal
import nacoo.src.str
import nacoo.src.sums
import nacoo.src.words

const SYMBOL = 'plus.forwardslash.minus'

type line_t = struct {
    int at // which sum, or HEAD or CARD
    int title // of a section, as clips has them, or CARD
    f32 y
}

const HEAD = -1
const CARD = -2

vec<line_t> lines = []
// Those that can be selected, as places in `lines`.
vec<int> picks = []
string asked = ''
int seen_sums = 0
int seen_card = 0
int seen_day = 0

pub fn start() {
    lines = vec<line_t>.alloc(&ac.heap, line_t{}, 0)
    picks = vec<int>.alloc(&ac.heap, 0, 0)
}

// How high the list is, with its margins.
pub f32 tall = 0.0

pub fn update() {
    sums.load()
    card.ask(pal.query.text)
    var now = clips.day_of(pal.clock())
    if asked == pal.query.text && seen_sums == sums.version && seen_card == card.version && seen_day == now.day { return }
    str.assign(&asked, pal.query.text)
    seen_sums = sums.version
    seen_card = card.version
    seen_day = now.day
    str.clear<line_t>(&lines)
    str.clear<int>(&picks)
    var y = 4.0 as f32
    if card.there() {
        lines.push(line_t{at: HEAD, title: CARD, y: y})
        y += pal.section_height(true)
        picks.push(lines.len())
        lines.push(line_t{at: CARD, y: y})
        y += card.tall + 4.0
    }
    // They are kept as in English, so they are looked for like that.
    var q = str.trim(asked)
    var as_english = calc.canonical(q, card.format())
    if as_english[0] { q = str.trim(as_english[1]) }
    q = str.lower(q)
    var title = -1
    var i = sums.all.len() - 1
    for i >= 0 {
        var s = &sums.all[i]
        if q.len() == 0 || str.holds(s.expression, q) || str.holds(s.shown, q) || str.holds(s.copied, q) {
            var of = clips.bucket(s.at, now)
            if of != title {
                y += pal.section_height(lines.len() == 0)
                lines.push(line_t{at: HEAD, title: of, y: y - pal.section_height(lines.len() == 0)})
                title = of
            }
            picks.push(lines.len())
            lines.push(line_t{at: i, y: y})
            y += 38.0
        }
        i -= 1
    }
    tall = y + 8.0
}

pub fn count():int { return picks.len() }

// Which sum is selected, or CARD.
fn chosen():int { return lines[picks[pal.selection]].at }

pub fn acts():bool { return picks.len() > 0 && (chosen() != CARD || card.acts()) }

pub fn verb():string {
    if !acts() { return '' }
    return words.t('Copy Answer')
}

pub fn reveal() {
    if picks.len() == 0 { return }
    var y = lines[picks[pal.selection]].y
    if pal.selection == 0 { pal.list.at = 0.0 } else { pal.list.reveal(y, y + 38.0) }
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

fn row(ptr<core.ui_core_t> ui, ptr<sums.sum_t> s, f32 y) {
    ink.plate(ui, 16.0, y + 6.0, SYMBOL)
    var said = calc.localized_expression(s.expression, card.format())
    var shown = calc.localized(s.shown, card.format())
    // The shorter one gets what it needs, up to a half.
    const ROOM = 650.0
    var a = ink.width(said, 13.0, 400)
    var b = ink.width(shown, 13.0, 600)
    if a + b > ROOM { if a < ROOM / 2.0 { b = ROOM - a } else if b < ROOM / 2.0 { a = ROOM - b } else {
        a = ROOM / 2.0
        b = ROOM / 2.0
    } }
    ink.cut(ui, 52.0, y + 11.0, a + 1.0, said, 13.0, 400, ink.label2())
    var p = ink.text_pic(shown, 13.0, 600, 0, b + 1.0, ink.label())
    ink.put(ui, p, 734.0 - p.width, y + 11.0)
}

pub fn draw(ptr<core.ui_core_t> ui) {
    if picks.len() == 0 {
        var none = words.t('No matching calculations')
        if str.trim(asked).len() == 0 { none = words.t('No calculations yet') }
        pal.nothing(ui, 0.0, pal.W, pal.TOP, pal.BOTTOM, 'magnifyingglass', none, '')
        return
    }
    var n = 0
    var i = 0
    for i < lines.len() {
        var l = lines[i]
        var y = pal.TOP + l.y - pal.list.at
        if y > pal.H { break }
        if l.at == HEAD {
            var title = words.t('Calculator')
            if l.title != CARD { title = clips.title_of(l.title) }
            if y > -40.0 { pal.section(ui, 16.0, y, title, i == 0) }
        } else if l.at == CARD {
            if y > 0.0 - card.tall { card.draw(ui, y) }
            n += 1
        } else {
            if y > -40.0 {
                pal.row_back(ui, 8.0, y, 734.0, 38.0, n == pal.selection)
                row(ui, &sums.all[l.at], y)
                if pal.over_row(8.0, y, 734.0, 38.0) {
                    if pal.pressed || pal.right { pal.selection = n }
                    if pal.right { pal.wish = pal.TO_ACTIONS }
                    if pal.pressed && pal.clicks == 2 { perform(pal.RUN) }
                }
            }
            n += 1
        }
        i += 1
    }
}

// --- what can be done -------------------------------------------------------------------------------------------------------

pub fn actions() {
    if chosen() == CARD {
        card.actions()
        return
    }
    menu.begin(calc.localized_expression(sums.all[chosen()].expression, card.format()))
    menu.add(pal.RUN, words.t('Copy Answer'), 'doc.on.doc', '↵')
    menu.add(pal.SECOND, words.t('Copy Expression'), 'doc.on.doc.fill', '⌘↵')
    menu.add(pal.DELETE, words.t('Delete Entry'), 'trash', '⌃X')
    menu.part()
    menu.danger()
    menu.add(pal.DELETE_ALL, words.t('Delete All Entries'), 'trash', '⌃⇧X')
    menu.danger()
}

pub fn perform(int what):bool {
    if what == pal.DELETE_ALL {
        dialog.ask(dialog.NO_MORE, SYMBOL, words.t('Clear calculation history?'), words.t("Every past calculation goes. This can't be undone."), words.t('Clear History'), words.t('Cancel'), dialog.GRAVE, sums.clear)
        return true
    }
    if picks.len() == 0 { return false }
    var i = chosen()
    if i == CARD { return card.perform(what) || what == pal.DELETE }
    if what == pal.DELETE {
        sums.remove(i)
        return true
    }
    if what != pal.RUN && what != pal.SECOND { return false }
    var text = calc.localized(sums.all[i].copied, card.format())
    if what == pal.SECOND { text = calc.localized_expression(sums.all[i].expression, card.format()) }
    pal.leave = 2
    mac.clip_text(text)
    return true
}
