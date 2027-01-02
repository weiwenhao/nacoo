// hud.x: the windows that only tell something and go by themselves: a line of text, and the volume
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.glass
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.str
import nacoo.src.words

// Tones of a message.
pub const PLAIN = 0
pub const GOOD = 1
pub const BAD = 2

ptr<glass.part_t> note = null
ptr<glass.part_t> sound = null
string said = ''
int tone = PLAIN
// When each goes, 0 while it is away.
f64 note_end = 0.0
f64 sound_end = 0.0
f32 level = 0.0
// How far the bar is filled.
motion.value_t filled = motion.value_t{}
bool muted = false
bool microphone = false

pub fn start() {
    note = ac.new(glass.part_t{slot: mac.NOTE, window: true, draw: draw_note})
    sound = ac.new(glass.part_t{slot: mac.LEVEL, window: true, draw: draw_sound})
}

fn number(bool b):u64 {
    if b { return 1 }
    return 0
}

pub fn say(string text, int how) {
    str.assign(&said, text)
    tone = how
    note_end = pal.now + 2.4
    var w = ink.width(text, 12.0, 500) + 52.0
    if w > 420.0 { w = 420.0 }
    note.show(str.hash(text) ^ ((how as u64) << 1 | number(ink.dark)), 0.0, 0.0, w, 40.0, 20.0)
}

pub fn volume(f32 to, bool off) {
    level = to
    muted = off
    microphone = false
    show_sound()
}

pub fn heard(bool off) {
    muted = off
    microphone = true
    show_sound()
}

fn show_sound() {
    if sound_end == 0.0 { filled.put(fill()) }
    sound_end = pal.now + 1.6
    fill_sound()
}

fn fill():f32 {
    if muted { return 0.0 }
    return level
}

fn fill_sound() {
    var way = filled.ease(fill(), 0.12)
    var key = ((level * 1000.0) as int) as u64 << 3 | number(muted) << 2 | number(microphone) << 1 | number(ink.dark)
    sound.show(key ^ (((way * 1000.0) as int) as u64 << 20), 0.0, 0.0, 200.0, 100.0, 20.0)
}

// Takes away what has been there long enough; gives when to look again, 0 for never.
pub fn tick():f64 {
    f64 next = 0.0
    if note_end > 0.0 {
        if pal.now >= note_end {
            note.hide()
            note_end = 0.0
        } else { next = note_end }
    }
    if sound_end > 0.0 {
        if pal.now >= sound_end {
            sound.hide()
            sound_end = 0.0
        } else if filled.moving {
            fill_sound()
            next = pal.now + motion.FRAME
        } else if next == 0.0 || sound_end < next { next = sound_end }
    }
    return next
}

fn tint():u32 {
    if tone == GOOD { return ink.green() }
    if tone == BAD { return ink.danger() }
    return ink.label2()
}

// `c` in a gradient, `a` of it and at `at`.
fn stop(u32 c, f32 a, f32 at):render.color_stop_t { return render.color_stop_new(ink.color(ink.fade(c, a)), at) }

fn draw_note(ptr<core.ui_core_t> ui) {
    var w = note.w
    var c = tint()
    ui.canvas(core.sizing_fixed(w), core.sizing_fixed(40.0)).paint(fn(ptr<core.painter_t> p) {
        // A glow around the mark, and a rim that fades to the right.
        [render.color_stop_t; 3] glow = [stop(c, 0.14, 0.0), stop(c, 0.03, 0.5), stop(c, 0.0, 1.0)]
        p.fill_gradient(render.rect_new(22.0 - 150.0, 20.0 - 150.0, 300.0, 300.0), 0.0, render.gradient_radial(), &glow[0], 3)
        [render.color_stop_t; 3] rim = [stop(c, 0.25, 0.0), stop(c, 0.06, 0.5), stop(c, 0.0, 1.0)]
        var path = render.path_new()
        path.rounded_rect(render.rect_new(0.0, 0.0, w, 40.0), render.corners_all(mac.corner(20.0)))
        path.rounded_rect(render.rect_new(1.0, 1.0, w - 2.0, 38.0), render.corners_all(mac.corner(20.0) - 1.0))
        p.fill_path_gradient(path, render.FILL_RULE_EVEN_ODD, render.gradient_linear(90.0), &rim[0], 3, render.rect_new(0.0, 0.0, w, 40.0))
    })
    var mark = 'info'
    if tone == GOOD { mark = 'checkmark' } else if tone == BAD { mark = 'exclamationmark' }
    ink.symbol(ui, 12.0, 10.0, 20.0, 20.0, mark, 13.0, 400, c)
    ink.cut(ui, 40.0, 12.5, w - 52.0, said, 12.0, 500, ink.primary())
}

pub fn symbol_of(f32 v, bool off):string {
    if off || v <= 0.0 { return 'speaker.slash.fill' }
    if v < 0.5 { return 'speaker.wave.1.fill' }
    return 'speaker.wave.2.fill'
}

pub fn percent(f32 v):string { return str.cat(str.of((v * 100.0 + 0.5) as int), '%') }

fn draw_sound(ptr<core.ui_core_t> ui) {
    var name = symbol_of(level, muted)
    var c = ink.primary()
    if microphone {
        name = 'mic.fill'
        if muted {
            name = 'mic.slash.fill'
            c = ink.danger()
        }
    }
    var p = ink.symbol_pic(name, 32.0, 400, mac.LAYERS, 0.0, c)
    var y = ink.half((100.0 - p.height - 25.0) / 2.0)
    ink.put(ui, p, ink.half(100.0 - p.width / 2.0), y)
    y += p.height + 10.0
    if microphone {
        var text = words.t('Microphone Unmuted')
        if muted { text = words.t('Microphone Muted') }
        ink.center(ui, 100.0, y, text, 12.0, 400, ink.secondary())
        return
    }
    ink.round(ui, 12.0, y + 4.5, 130.0, 6.0, 3.0, ink.surface())
    var text = percent(level)
    f32 much = 0.85
    if muted {
        text = words.t('Muted')
        much = 0.35
    }
    if filled.now > 0.0 { ink.round(ui, 12.0, y + 4.5, 130.0 * filled.now, 6.0, 3.0, ink.fade(ink.primary(), much)) }
    var t = ink.text_pic(text, 12.0, 400, mac.DIGITS, 0.0, ink.secondary())
    ink.put(ui, t, 188.0 - t.width, y)
}
