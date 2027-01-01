// motion.x: values on their way from one to another, on the curves of SwiftUI and with the times of the model's source
import allocator as ac
import nacoo.src.pal
import nacoo.src.str

// The setting `motion`: off, everything jumps.
pub bool on = true

// How long a light under the pointer takes to come and to go.
const HOVER = 0.12
// The time to the next step in the windows of their own, the sound level and the dialog.
pub const FRAME = 1.0 / 120.0

// How far it has come at `t` of its time on the Bézier curve with the handles (x1, y1) and (x2, y2).
fn curve(f32 t, f32 x1, f32 y1, f32 x2, f32 y2):f32 {
    if t <= 0.0 { return 0.0 }
    if t >= 1.0 { return 1.0 }
    f32 low = 0.0
    f32 high = 1.0
    var i = 0
    for i < 12 {
        var s = (low + high) / 2.0
        if bezier(s, x1, x2) < t { low = s } else { high = s }
        i += 1
    }
    return bezier(low, y1, y2)
}

fn bezier(f32 s, f32 a, f32 b):f32 { return s * (3.0 * (1.0 - s) * ((1.0 - s) * a + s * b) + s * s) }

// SwiftUI's easeOut and easeIn.
pub fn ease_out(f32 t):f32 { return curve(t, 0.0, 0.0, 0.58, 1.0) }
pub fn ease_in(f32 t):f32 { return curve(t, 0.42, 0.0, 1.0, 1.0) }

#linkid expf
fn exp(f32 x):f32

#linkid cosf
fn cos(f32 x):f32

#linkid sinf
fn sin(f32 x):f32

#linkid sqrtf
fn sqrt(f32 x):f32

pub type value_t = struct {
    f32 now
    f32 to
    f32 from
    f64 since
    bool moving
}

fn value_t.turn(*self, f32 to):f32 {
    if to != self.to {
        self.to = to
        self.from = self.now
        self.since = pal.now
    }
    return (pal.now - self.since) as f32
}

fn value_t.step(*self, bool moving, f32 way):f32 {
    self.moving = on && moving && self.from != self.to
    if self.moving {
        self.now = self.from + (self.to - self.from) * way
        pal.moving = true
    } else { self.now = self.to }
    return self.now
}

// Call in each frame with where it is to go: eases there in `time` seconds. Gives where it is.
pub fn value_t.ease(*self, f32 to, f32 time):f32 {
    var t = self.turn(to)
    return self.step(t < time, ease_out(t / time))
}

// The same on SwiftUI's spring(response:dampingFraction:).
pub fn value_t.spring(*self, f32 to, f32 response, f32 damping):f32 {
    var t = self.turn(to)
    return self.step(t < response / damping * 1.3, sprung(t, response, damping))
}

// The same on SwiftUI's smooth(duration:), which never goes past.
pub fn value_t.smooth(*self, f32 to, f32 time):f32 {
    var t = self.turn(to)
    var far = 6.2831853 / time * t
    return self.step(t < time * 1.6, 1.0 - exp(-far) * (1.0 + far))
}

// How far such a spring has come after `t` seconds: past 1 before it rests there.
pub fn sprung(f32 t, f32 response, f32 damping):f32 {
    if t <= 0.0 { return 0.0 }
    var pull = 6.2831853 / response
    var turns = pull * sqrt(1.0 - damping * damping)
    var fall = damping * pull
    return 1.0 - exp(-fall * t) * (cos(turns * t) + fall / turns * sin(turns * t))
}

// The arrow of a button that opens a menu: 1 while it is open.
pub fn value_t.arrow(*self, bool open):f32 {
    f32 to = 0.0
    if open { to = 1.0 }
    var t = self.turn(to)
    return self.step(t < 0.34, curve(t / 0.34, 0.16, 1.0, 0.3, 1.0))
}

// What comes up over the rest, and goes again.
pub fn value_t.appear(*self, bool there):f32 {
    if there { return self.ease(1.0, 0.18) }
    var t = self.turn(0.0)
    return self.step(t < 0.12, ease_in(t / 0.12))
}

// The light on what the pointer is `over`, or not.
pub fn value_t.light(*self, bool over):f32 {
    if over { return self.ease(1.0, HOVER) }
    return self.ease(0.0, HOVER)
}

// Without a way there.
pub fn value_t.put(*self, f32 to) {
    self.to = to
    self.now = to
    self.from = to
    self.moving = false
}

type light_t = struct {
    int id
    value_t much
}

vec<light_t> lights = []

// How far the light on part `id` has come, from 0 to 1, now that the pointer is `over` it or not.
pub fn hover(int id, bool over):f32 {
    var i = 0
    for i < lights.len() && lights[i].id != id {
        i += 1
    }
    if i == lights.len() {
        if !over { return 0.0 }
        if lights.cap() == 0 { lights = vec<light_t>.alloc(&ac.heap, light_t{}, 0) }
        lights.push(light_t{id: id})
    }
    var much = lights[i].much.light(over)
    if !over && much == 0.0 { str.remove<light_t>(&lights, i) }
    return much
}
