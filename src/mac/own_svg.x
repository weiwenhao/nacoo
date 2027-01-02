#!target linux, windows
mod mac

// own_svg.x: pictures in SVG, as the icons of apps are: shapes and their strokes, gradients, groups, clips, masks and blurs. Text,
// patterns and scripts are left out, as icons do without. It makes no string of the frame, so that any thread can draw.
import allocator as ac
import libc
import nacoo.src.str

// --- limits -----------------------------------------------------------------------------------------------------------------

// A drawing beyond one of these is damaged or means harm, and is not shown at all. librsvg has such ones (limits.rs) for elements,
// references and layers; here one count of steps stands for all that takes time, as a few elements can make as much work as many. It is above
// what the icons of GNOME, KDE and Yaru take at 512 pixels, and a few seconds long.
const MOST_STEPS = 1500000000
// Elements, attributes and rules together.
const MOST_PARTS = 1000000
// Elements in each other, the used ones too. As librsvg's where a thread's stack is small, as it is here.
const DEEPEST = 50
// Points of one shape, and places where its lines cross the rows of pixels.
const MOST_POINTS = 4000000
const MOST_CROSSINGS = 4000000

fn svg_t.takes(*self, int steps) {
    self.steps += steps
    if self.steps > MOST_STEPS { self.beyond = true }
}

fn svg_t.part(*self) {
    self.parts += 1
    if self.parts > MOST_PARTS { self.beyond = true }
}

// --- the document -----------------------------------------------------------------------------------------------------------

// A piece of the document.
type span_t = struct {
    int at
    int n
}

type attr_t = struct {
    span_t name
    span_t value
}

type node_t = struct {
    span_t tag
    int parent
    // Its attributes, from `first` on.
    int first
    int count
    // The node after it that is not in it.
    int next
    // While it is drawn.
    bool busy
}

// A rule of a style sheet: what it is for, with its dot or number sign, and what it says.
type rule_t = struct {
    span_t what
    span_t says
}

type svg_t = struct {
    int text // where the document lies
    int n
    vec<node_t> nodes
    vec<attr_t> attrs
    vec<rule_t> rules
    // The picture's size in pixels.
    int w
    int h
    // And in the document's units, which lengths in per cent are of.
    f32 wide
    f32 high
    // How much of it covers each pixel, for the shape that is being filled; all 0 between two.
    vec<f32> cover
    int depth
    int steps
    int parts
    // Beyond a limit.
    bool beyond
}

fn svg_t.byte(*self, int i):int { return *((self.text + i) as anyptr as ptr<u8>) as int }

fn space(int c):bool { return c == 32 || (c >= 9 && c <= 13) }

fn svg_t.reads(*self, span_t s, string what):bool {
    return s.n == what.len() && libc.memcmp((self.text + s.at) as anyptr, what.ref(), s.n as u64) == 0
}

fn svg_t.same(*self, span_t a, span_t b):bool {
    return a.n == b.n && libc.memcmp((self.text + a.at) as anyptr, (self.text + b.at) as anyptr, a.n as u64) == 0
}

fn svg_t.starts(*self, span_t s, string what):bool { return s.n >= what.len() && self.reads(span_t{at: s.at, n: what.len()}, what) }

fn svg_t.trim(*self, int from, int to):span_t {
    var a = from
    var b = to
    for a < b && space(self.byte(a)) {
        a += 1
    }
    for b > a && space(self.byte(b - 1)) {
        b -= 1
    }
    return span_t{at: a, n: b - a}
}

// Where `c` comes next, from `i` on, or the end.
fn svg_t.until(*self, int i, int c):int {
    var k = i
    for k < self.n && self.byte(k) != c {
        k += 1
    }
    return k
}

// Reads the document into nodes.
fn svg_t.parse(*self) {
    var open = -1
    var i = 0
    self.takes(self.n)
    for !self.beyond {
        i = self.until(i, 60)
        if i + 1 >= self.n { break }
        var c = self.byte(i + 1)
        if c == 33 && self.starts(span_t{at: i, n: self.n - i}, '<!--') {
            i += 4
            for i + 2 < self.n && !(self.byte(i) == 45 && self.byte(i + 1) == 45 && self.byte(i + 2) == 62) {
                i += 1
            }
            continue
        }
        if c == 33 && self.starts(span_t{at: i, n: self.n - i}, '<![CDATA[') {
            i += 9
            continue
        }
        if c == 33 || c == 63 {
            // A declaration may hold others in brackets.
            var inside = 0
            for i < self.n && (inside > 0 || self.byte(i) != 62) {
                if self.byte(i) == 91 { inside += 1 } else if self.byte(i) == 93 { inside -= 1 }
                i += 1
            }
            continue
        }
        if c == 47 {
            if open >= 0 {
                self.nodes[open].next = self.nodes.len()
                if self.reads(self.nodes[open].tag, 'style') { self.sheet(self.nodes[open].first, i) }
                open = self.nodes[open].parent
            }
            i = self.until(i, 62)
            continue
        }
        i += 1
        var tag = i
        for i < self.n && !space(self.byte(i)) && self.byte(i) != 62 && self.byte(i) != 47 {
            i += 1
        }
        // Without the prefix of its name space.
        var k = tag
        for k < i {
            if self.byte(k) == 58 { tag = k + 1 }
            k += 1
        }
        var node = node_t{tag: span_t{at: tag, n: i - tag}, parent: open, first: self.attrs.len()}
        var alone = false
        for i < self.n && self.byte(i) != 62 && !self.beyond {
            if space(self.byte(i)) {
                i += 1
                continue
            }
            if self.byte(i) == 47 {
                alone = true
                i += 1
                continue
            }
            var name = i
            for i < self.n && self.byte(i) != 61 && self.byte(i) != 62 && !space(self.byte(i)) {
                i += 1
            }
            var name_end = i
            for i < self.n && self.byte(i) != 34 && self.byte(i) != 39 && self.byte(i) != 62 {
                i += 1
            }
            if i >= self.n || self.byte(i) == 62 { break }
            var end = self.until(i + 1, self.byte(i))
            if end == self.n {
                i = end
                break
            }
            self.part()
            self.attrs.push(attr_t{name: span_t{at: name, n: name_end - name}, value: self.trim(i + 1, end)})
            i = end + 1
        }
        i += 1
        node.count = self.attrs.len() - node.first
        node.next = self.nodes.len() + 1
        self.part()
        self.nodes.push(node)
        if !alone {
            open = self.nodes.len() - 1
            // Where a style sheet's text begins, for its end.
            if self.reads(node.tag, 'style') { self.nodes[open].first = i }
            if self.reads(node.tag, 'style') { self.nodes[open].count = 0 }
        }
    }
    // What was not closed ends with the document.
    for open >= 0 {
        self.nodes[open].next = self.nodes.len()
        open = self.nodes[open].parent
    }
}

fn svg_t.sheet(*self, int from, int to) {
    var i = from
    for i < to && !self.beyond {
        var brace = self.until(i, 123)
        var end = self.until(brace, 125)
        self.takes(end - i)
        if brace >= to { return }
        if end > to { return }
        var a = i
        var k = i
        for k <= brace {
            if k == brace || self.byte(k) == 44 {
                self.part()
                self.rules.push(rule_t{what: self.trim(a, k), says: span_t{at: brace + 1, n: end - brace - 1}})
                a = k + 1
            }
            k += 1
        }
        i = end + 1
    }
}

fn svg_t.attr(*self, int node, string name):span_t {
    var n = &self.nodes[node]
    self.takes(1 + n.count)
    var i = n.first
    for i < n.first + n.count {
        if self.reads(self.attrs[i].name, name) {
            // It is read by whoever asks.
            self.takes(self.attrs[i].value.n)
            return self.attrs[i].value
        }
        i += 1
    }
    return span_t{at: -1}
}

// What a list `name: value; …` says of `name`.
fn svg_t.told(*self, span_t list, string name):span_t {
    var i = list.at
    var end = list.at + list.n
    var found = span_t{at: -1}
    self.takes(list.n)
    for i < end {
        var stop = i
        var colon = -1
        for stop < end && self.byte(stop) != 59 {
            if colon < 0 && self.byte(stop) == 58 { colon = stop }
            stop += 1
        }
        if colon >= 0 && self.reads(self.trim(i, colon), name) { found = self.trim(colon + 1, stop) }
        i = stop + 1
    }
    return found
}

fn svg_t.matches(*self, int node, span_t what):bool {
    if what.n < 2 { return false }
    var rest = span_t{at: what.at + 1, n: what.n - 1}
    if self.byte(what.at) == 35 { return self.same(self.attr(node, 'id'), rest) }
    if self.byte(what.at) != 46 { return self.same(self.nodes[node].tag, what) }
    var all = self.attr(node, 'class')
    var i = all.at
    for all.at >= 0 && i < all.at + all.n {
        var k = i
        for k < all.at + all.n && !space(self.byte(k)) {
            k += 1
        }
        if self.same(span_t{at: i, n: k - i}, rest) { return true }
        i = k + 1
    }
    return false
}

// A property of a node: of its own style, of the style sheet, or its attribute.
fn svg_t.prop(*self, int node, string name):span_t {
    var own = self.attr(node, 'style')
    if own.at >= 0 {
        var s = self.told(own, name)
        if s.at >= 0 { return s }
    }
    var i = self.rules.len() - 1
    self.takes(self.rules.len())
    for i >= 0 && !self.beyond {
        if self.matches(node, self.rules[i].what) {
            var s = self.told(self.rules[i].says, name)
            if s.at >= 0 { return s }
        }
        i -= 1
    }
    return self.attr(node, name)
}

// The node that `#name` or `url(#name)` names, or -1. One that is being drawn is none: it would be a part of itself.
fn svg_t.named(*self, span_t s):int {
    if s.at < 0 { return -1 }
    var a = s.at
    for a < s.at + s.n && self.byte(a) != 35 {
        a += 1
    }
    a += 1
    var b = a
    for b < s.at + s.n && self.byte(b) != 41 && self.byte(b) != 34 && self.byte(b) != 39 {
        b += 1
    }
    if b <= a { return -1 }
    var id = span_t{at: a, n: b - a}
    var i = 0
    for i < self.nodes.len() {
        if self.same(self.attr(i, 'id'), id) {
            if self.nodes[i].busy { return -1 }
            return i
        }
        i += 1
    }
    return -1
}

fn svg_t.href(*self, int node):int {
    var s = self.attr(node, 'href')
    if s.at < 0 { s = self.attr(node, 'xlink:href') }
    return self.named(s)
}

// --- numbers ----------------------------------------------------------------------------------------------------------------

// Reads the next number from `at` on, which moves behind it; false when there is none before `end`.
fn svg_t.number(*self, ptr<int> at, int end, ptr<f32> out):bool {
    var i = *at
    for i < end && (space(self.byte(i)) || self.byte(i) == 44) {
        i += 1
    }
    var from = i
    var minus = false
    if i < end && (self.byte(i) == 45 || self.byte(i) == 43) {
        minus = self.byte(i) == 45
        i += 1
    }
    f64 v = 0.0
    var digits = 0
    for i < end && self.byte(i) >= 48 && self.byte(i) <= 57 {
        v = v * 10.0 + (self.byte(i) - 48) as f64
        i += 1
        digits += 1
    }
    if i < end && self.byte(i) == 46 {
        i += 1
        f64 unit = 0.1
        for i < end && self.byte(i) >= 48 && self.byte(i) <= 57 {
            v += unit * (self.byte(i) - 48) as f64
            unit = unit / 10.0
            i += 1
            digits += 1
        }
    }
    if digits == 0 {
        *at = from
        return false
    }
    if i + 1 < end && (self.byte(i) == 101 || self.byte(i) == 69) {
        var k = i + 1
        var down = self.byte(k) == 45
        if down || self.byte(k) == 43 { k += 1 }
        if k < end && self.byte(k) >= 48 && self.byte(k) <= 57 {
            var e = 0
            for k < end && self.byte(k) >= 48 && self.byte(k) <= 57 {
                // Beyond any number there is.
                if e < 1000 { e = e * 10 + self.byte(k) - 48 }
                k += 1
            }
            for e > 0 {
                if down { v = v / 10.0 } else { v = v * 10.0 }
                e -= 1
            }
            i = k
        }
    }
    if minus { v = -v }
    *out = v as f32
    *at = i
    return true
}

// A length; one in per cent is that part of `of`.
fn svg_t.length(*self, span_t s, f32 of, f32 other):f32 {
    if s.at < 0 { return other }
    f32 v = 0.0
    var at = s.at
    if !self.number(&at, s.at + s.n, &v) { return other }
    if at < s.at + s.n && self.byte(at) == 37 { return v / 100.0 * of }
    if s.at + s.n - at == 2 {
        if self.reads(span_t{at: at, n: 2}, 'mm') { return v * 3.7795 }
        if self.reads(span_t{at: at, n: 2}, 'pt') { return v * 1.3333 }
        if self.reads(span_t{at: at, n: 2}, 'cm') { return v * 37.795 }
        if self.reads(span_t{at: at, n: 2}, 'in') { return v * 96.0 }
    }
    return v
}

// x' = a x + c y + e, y' = b x + d y + f.
type matrix_t = struct {
    f32 a
    f32 b
    f32 c
    f32 d
    f32 e
    f32 f
}

fn matrix_t.then(self, matrix_t m):matrix_t {
    // First `m`, then this one.
    return matrix_t{
        a: self.a * m.a + self.c * m.b,
        b: self.b * m.a + self.d * m.b,
        c: self.a * m.c + self.c * m.d,
        d: self.b * m.c + self.d * m.d,
        e: self.a * m.e + self.c * m.f + self.e,
        f: self.b * m.e + self.d * m.f + self.f,
    }
}

fn matrix_t.back(self):matrix_t {
    var by = self.a * self.d - self.b * self.c
    if by == 0.0 { return matrix_t{} }
    var m = matrix_t{a: self.d / by, b: -self.b / by, c: -self.c / by, d: self.a / by}
    m.e = -(m.a * self.e + m.c * self.f)
    m.f = -(m.b * self.e + m.d * self.f)
    return m
}

// How much longer it makes things.
fn matrix_t.size(self):f32 { return libc.sqrtf(libc.fabsf(self.a * self.d - self.b * self.c)) }

fn same_place():matrix_t { return matrix_t{a: 1.0, d: 1.0} }
fn moved_by(f32 x, f32 y):matrix_t { return matrix_t{a: 1.0, d: 1.0, e: x, f: y} }

const TO_ARC = 0.017453293

fn svg_t.transform(*self, span_t s):matrix_t {
    var m = same_place()
    if s.at < 0 { return m }
    var end = s.at + s.n
    var i = s.at
    for i < end {
        for i < end && (space(self.byte(i)) || self.byte(i) == 44) {
            i += 1
        }
        var name = i
        for i < end && self.byte(i) != 40 {
            i += 1
        }
        var what = self.trim(name, i)
        i += 1
        [f32; 6] v = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        var n = 0
        for n < 6 && self.number(&i, end, &v[n]) {
            n += 1
        }
        if self.reads(what, 'matrix') { m = m.then(matrix_t{a: v[0], b: v[1], c: v[2], d: v[3], e: v[4], f: v[5]}) } else if self.reads(what, 'translate') { m = m.then(moved_by(v[0], v[1])) } else if self.reads(what, 'scale') {
            if n == 1 { v[1] = v[0] }
            m = m.then(matrix_t{a: v[0], d: v[1]})
        } else if self.reads(what, 'rotate') {
            var a = libc.cosf(v[0] * TO_ARC)
            var b = libc.sinf(v[0] * TO_ARC)
            m = m.then(moved_by(v[1], v[2])).then(matrix_t{a: a, b: b, c: -b, d: a}).then(moved_by(-v[1], -v[2]))
        } else if self.reads(what, 'skewX') { m = m.then(matrix_t{a: 1.0, d: 1.0, c: libc.tanf(v[0] * TO_ARC)}) } else if self.reads(what, 'skewY') { m = m.then(matrix_t{a: 1.0, d: 1.0, b: libc.tanf(v[0] * TO_ARC)}) }
        for i < end && self.byte(i) != 41 {
            i += 1
        }
        i += 1
    }
    return m
}

// --- colors -----------------------------------------------------------------------------------------------------------------

const NO_PAINT = 0
const PLAIN_PAINT = 1
const GRADIENT = 2

type paint_t = struct {
    int kind
    // Red, green, blue and how strong, 0 to 1.
    [f32; 4] color
    int node
}

// -1 for what is no digit.
fn hex(int c):int {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 97 && c <= 102 { return c - 87 }
    if c >= 65 && c <= 70 { return c - 55 }
    return -1
}

const NAMES = 'black 000000 white ffffff red ff0000 green 008000 blue 0000ff yellow ffff00 cyan 00ffff aqua 00ffff magenta ff00ff fuchsia ff00ff gray 808080 grey 808080 silver c0c0c0 maroon 800000 olive 808000 lime 00ff00 teal 008080 navy 000080 purple 800080 orange ffa500 pink ffc0cb brown a52a2a gold ffd700 indigo 4b0082 violet ee82ee crimson dc143c coral ff7f50 tomato ff6347 salmon fa8072 khaki f0e68c orchid da70d6 plum dda0dd tan d2b48c turquoise 40e0d0 skyblue 87ceeb steelblue 4682b4 royalblue 4169e1 dodgerblue 1e90ff lightblue add8e6 darkblue 00008b lightgray d3d3d3 lightgrey d3d3d3 darkgray a9a9a9 darkgrey a9a9a9 dimgray 696969 dimgrey 696969 whitesmoke f5f5f5 gainsboro dcdcdc darkred 8b0000 firebrick b22222 darkgreen 006400 forestgreen 228b22 seagreen 2e8b57 limegreen 32cd32 lightgreen 90ee90 darkorange ff8c00 orangered ff4500 chocolate d2691e beige f5f5dc ivory fffff0 snow fffafa slategray 708090 darkslategray 2f4f4f midnightblue 191970 hotpink ff69b4 deeppink ff1493 deepskyblue 00bfff '

// The color `s` is, as 0xRRGGBB; -1: none known.
fn svg_t.known_color(*self, span_t s):int {
    var i = 0
    for i < NAMES.len() {
        var k = i
        for NAMES[k] != 32 {
            k += 1
        }
        if k - i == s.n && libc.memcmp((NAMES.ref() as int + i) as anyptr, (self.text + s.at) as anyptr, s.n as u64) == 0 {
            var v = 0
            var d = 1
            for d <= 6 {
                v = v << 4 | hex(NAMES[k + d] as int)
                d += 1
            }
            return v
        }
        i = k + 8
    }
    return -1
}

fn color_paint(int v, f32 strength):paint_t {
    return paint_t{kind: PLAIN_PAINT, color: [(v >> 16 & 255) as f32 / 255.0, (v >> 8 & 255) as f32 / 255.0, (v & 255) as f32 / 255.0, strength]}
}

fn svg_t.paint(*self, span_t s, paint_t was, paint_t current):paint_t {
    if s.at < 0 || self.reads(s, 'inherit') { return was }
    if self.reads(s, 'none') || self.reads(s, 'transparent') { return paint_t{} }
    if self.reads(s, 'currentColor') || self.reads(s, 'currentcolor') || self.reads(s, 'context-fill') { return current }
    if self.starts(s, 'url(') {
        var node = self.named(s)
        if node >= 0 && (self.reads(self.nodes[node].tag, 'linearGradient') || self.reads(self.nodes[node].tag, 'radialGradient')) { return paint_t{kind: GRADIENT, node: node} }
        // The color behind it is for when there is no such thing.
        var close = s.at
        for close < s.at + s.n && self.byte(close) != 41 {
            close += 1
        }
        var rest = self.trim(close + 1, s.at + s.n)
        if rest.n <= 0 || self.starts(rest, 'url(') { return paint_t{} }
        return self.paint(rest, paint_t{}, current)
    }
    if self.byte(s.at) == 35 {
        [int; 8] d = [0, 0, 0, 0, 0, 0, 15, 15]
        var i = 0
        var n = s.n - 1
        if n > 8 { n = 8 }
        for i < n {
            var v = hex(self.byte(s.at + 1 + i))
            if v < 0 { return paint_t{} }
            if n <= 4 {
                d[i * 2] = v
                d[i * 2 + 1] = v
            } else { d[i] = v }
            i += 1
        }
        return color_paint(d[0] << 20 | d[1] << 16 | d[2] << 12 | d[3] << 8 | d[4] << 4 | d[5], (d[6] * 16 + d[7]) as f32 / 255.0)
    }
    if self.starts(s, 'rgb') {
        var end = s.at + s.n
        var i = s.at
        for i < end && self.byte(i) != 40 {
            i += 1
        }
        i += 1
        var p = paint_t{kind: PLAIN_PAINT, color: [0.0, 0.0, 0.0, 1.0]}
        var k = 0
        for k < 4 && self.number(&i, end, &p.color[k]) {
            if i < end && self.byte(i) == 37 {
                p.color[k] = p.color[k] / 100.0
                i += 1
            } else if k < 3 { p.color[k] = p.color[k] / 255.0 }
            for i < end && (space(self.byte(i)) || self.byte(i) == 47) {
                i += 1
            }
            k += 1
        }
        return p
    }
    var v = self.known_color(s)
    if v < 0 { return was }
    return color_paint(v, 1.0)
}

// --- shapes -----------------------------------------------------------------------------------------------------------------

// Lines through points; each begins at one of `starts`.
type lines_t = struct {
    vec<f32> xs
    vec<f32> ys
    vec<int> starts
    vec<bool> closed
    // How many pixels a unit has, for how finely a curve is broken up.
    f32 fine
    // There are more points than MOST_POINTS.
    bool full
}

fn lines_new(f32 fine):lines_t {
    return lines_t{xs: vec<f32>.alloc(&ac.heap, 0.0, 0), ys: vec<f32>.alloc(&ac.heap, 0.0, 0), starts: vec<int>.alloc(&ac.heap, 0, 0), closed: vec<bool>.alloc(&ac.heap, false, 0), fine: fine}
}

fn lines_t.free(*self) {
    self.xs.deinit()
    self.ys.deinit()
    self.starts.deinit()
    self.closed.deinit()
}

fn lines_t.start(*self, f32 x, f32 y) {
    if self.full { return }
    self.starts.push(self.xs.len())
    self.closed.push(false)
    self.to(x, y)
}

fn lines_t.to(*self, f32 x, f32 y) {
    if self.xs.len() == MOST_POINTS {
        self.full = true
        return
    }
    self.xs.push(x)
    self.ys.push(y)
}

fn lines_t.close(*self) { if self.closed.len() > 0 { self.closed[self.closed.len() - 1] = true } }

fn lines_t.end(*self, int i):int {
    if i + 1 < self.starts.len() { return self.starts[i + 1] }
    return self.xs.len()
}

fn lines_t.cubic(*self, f32 x1, f32 y1, f32 x2, f32 y2, f32 x3, f32 y3) {
    var n = self.xs.len()
    var x0 = self.xs[n - 1]
    var y0 = self.ys[n - 1]
    var long = libc.fabsf(x1 - x0) + libc.fabsf(y1 - y0) + libc.fabsf(x2 - x1) + libc.fabsf(y2 - y1) + libc.fabsf(x3 - x2) + libc.fabsf(y3 - y2)
    var steps = 2 + (libc.sqrtf(long * self.fine) * 1.2) as int
    if steps > 100 { steps = 100 }
    var i = 1
    for i <= steps {
        var t = i as f32 / steps as f32
        var u = 1.0 - t
        var a = u * u * u
        var b = 3.0 * u * u * t
        var c = 3.0 * u * t * t
        var d = t * t * t
        self.to(a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3)
        i += 1
    }
}

// An arc of an ellipse around (cx, cy), turned by `turn`, from `from` over `by`.
fn lines_t.arc(*self, f32 cx, f32 cy, f32 rx, f32 ry, f32 turn, f32 from, f32 by) {
    var most = rx
    if ry > most { most = ry }
    var steps = 2 + (libc.fabsf(by) * libc.sqrtf(most * self.fine) * 1.2) as int
    if steps > 200 { steps = 200 }
    var c = libc.cosf(turn)
    var s = libc.sinf(turn)
    var i = 1
    for i <= steps {
        var a = from + by * i as f32 / steps as f32
        var x = rx * libc.cosf(a)
        var y = ry * libc.sinf(a)
        self.to(cx + c * x - s * y, cy + s * x + c * y)
        i += 1
    }
}

// The arc of a path to (x, y), as the specification of SVG works it out (F.6).
fn lines_t.arc_to(*self, f32 rx_in, f32 ry_in, f32 degrees, bool large, bool sweep, f32 x, f32 y) {
    var n = self.xs.len()
    var x0 = self.xs[n - 1]
    var y0 = self.ys[n - 1]
    var rx = libc.fabsf(rx_in)
    var ry = libc.fabsf(ry_in)
    if rx == 0.0 || ry == 0.0 || (x == x0 && y == y0) {
        self.to(x, y)
        return
    }
    var turn = degrees * TO_ARC
    var c = libc.cosf(turn)
    var s = libc.sinf(turn)
    var dx = (x0 - x) / 2.0
    var dy = (y0 - y) / 2.0
    var px = c * dx + s * dy
    var py = c * dy - s * dx
    var over = px * px / (rx * rx) + py * py / (ry * ry)
    if over > 1.0 {
        rx = rx * libc.sqrtf(over)
        ry = ry * libc.sqrtf(over)
    }
    var below = rx * rx * py * py + ry * ry * px * px
    var k = libc.sqrtf(libc.fmaxf((rx * rx * ry * ry - below) / below, 0.0))
    if large == sweep { k = -k }
    var qx = k * rx * py / ry
    var qy = -k * ry * px / rx
    var from = libc.atan2f((py - qy) / ry, (px - qx) / rx)
    var to = libc.atan2f((-py - qy) / ry, (-px - qx) / rx)
    var by = to - from
    if sweep && by < 0.0 { by += 6.2831853 } else if !sweep && by > 0.0 { by -= 6.2831853 }
    self.arc(c * qx - s * qy + (x0 + x) / 2.0, s * qx + c * qy + (y0 + y) / 2.0, rx, ry, turn, from, by)
}

fn svg_t.path(*self, span_t d, ptr<lines_t> out) {
    if d.at < 0 { return }
    var end = d.at + d.n
    var i = d.at
    var last = 0
    f32 x = 0.0
    f32 y = 0.0
    f32 first_x = 0.0
    f32 first_y = 0.0
    // The handle before, which a smooth curve goes on from.
    f32 hx = 0.0
    f32 hy = 0.0
    var ended = true
    for true {
        for i < end && (space(self.byte(i)) || self.byte(i) == 44) {
            i += 1
        }
        if i >= end { return }
        var c = self.byte(i)
        if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) {
            i += 1
        } else {
            // The same again; a move goes on with lines.
            c = last
            if c == 77 { c = 76 } else if c == 109 { c = 108 }
            if c == 0 || c == 90 || c == 122 { return }
        }
        var near = c >= 97
        var what = c
        if near { what = c - 32 }
        var before = last
        if before >= 97 { before -= 32 }
        last = c
        if what == 90 {
            out.close()
            x = first_x
            y = first_y
            hx = x
            hy = y
            ended = true
            continue
        }
        [f32; 7] v = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        var need = 2
        if what == 72 || what == 86 { need = 1 } else if what == 67 { need = 6 } else if what == 83 || what == 81 { need = 4 } else if what == 65 { need = 7 }
        var k = 0
        for k < need {
            if what == 65 && (k == 3 || k == 4) {
                // A flag is one digit and may stand right before the next number.
                for i < end && (space(self.byte(i)) || self.byte(i) == 44) {
                    i += 1
                }
                if i >= end { return }
                v[k] = (self.byte(i) - 48) as f32
                i += 1
            } else if !self.number(&i, end, &v[k]) { return }
            k += 1
        }
        if near {
            if what == 72 { v[0] += x } else if what == 86 { v[0] += y } else if what == 65 {
                v[5] += x
                v[6] += y
            } else {
                k = 0
                for k < need {
                    v[k] += x
                    v[k + 1] += y
                    k += 2
                }
            }
        }
        if what == 77 {
            x = v[0]
            y = v[1]
            first_x = x
            first_y = y
            hx = x
            hy = y
            out.start(x, y)
            ended = false
            continue
        }
        if ended {
            out.start(x, y)
            ended = false
        }
        if what == 76 || what == 72 || what == 86 {
            if what == 76 {
                x = v[0]
                y = v[1]
            } else if what == 72 { x = v[0] } else { y = v[0] }
            out.to(x, y)
            hx = x
            hy = y
        } else if what == 67 || what == 83 {
            if what == 83 {
                v[5] = v[3]
                v[4] = v[2]
                v[3] = v[1]
                v[2] = v[0]
                v[0] = x
                v[1] = y
                if before == 67 || before == 83 {
                    v[0] = 2.0 * x - hx
                    v[1] = 2.0 * y - hy
                }
            }
            out.cubic(v[0], v[1], v[2], v[3], v[4], v[5])
            hx = v[2]
            hy = v[3]
            x = v[4]
            y = v[5]
        } else if what == 81 || what == 84 {
            if what == 84 {
                v[2] = v[0]
                v[3] = v[1]
                v[0] = x
                v[1] = y
                if before == 81 || before == 84 {
                    v[0] = 2.0 * x - hx
                    v[1] = 2.0 * y - hy
                }
            }
            hx = v[0]
            hy = v[1]
            out.cubic(x + (hx - x) * 0.6666667, y + (hy - y) * 0.6666667, v[2] + (hx - v[2]) * 0.6666667, v[3] + (hy - v[3]) * 0.6666667, v[2], v[3])
            x = v[2]
            y = v[3]
        } else if what == 65 {
            out.arc_to(v[0], v[1], v[2], v[3] != 0.0, v[4] != 0.0, v[5], v[6])
            x = v[5]
            y = v[6]
            hx = x
            hy = y
        } else { return }
    }
}

// The lines of a shape; false when the node is none.
fn svg_t.shape(*self, int node, ptr<lines_t> out):bool {
    var tag = self.nodes[node].tag
    if self.reads(tag, 'path') {
        self.path(self.prop(node, 'd'), out)
        return true
    }
    if self.reads(tag, 'rect') {
        var x = self.length(self.prop(node, 'x'), self.wide, 0.0)
        var y = self.length(self.prop(node, 'y'), self.high, 0.0)
        var w = self.length(self.prop(node, 'width'), self.wide, 0.0)
        var h = self.length(self.prop(node, 'height'), self.high, 0.0)
        var rx = self.length(self.prop(node, 'rx'), w, -1.0)
        var ry = self.length(self.prop(node, 'ry'), h, rx)
        if rx < 0.0 { rx = ry }
        rx = libc.fminf(libc.fmaxf(rx, 0.0), w / 2.0)
        ry = libc.fminf(libc.fmaxf(ry, 0.0), h / 2.0)
        if w <= 0.0 || h <= 0.0 { return true }
        out.start(x + rx, y)
        out.to(x + w - rx, y)
        if rx > 0.0 { out.arc(x + w - rx, y + ry, rx, ry, 0.0, -1.5707963, 1.5707963) }
        out.to(x + w, y + h - ry)
        if rx > 0.0 { out.arc(x + w - rx, y + h - ry, rx, ry, 0.0, 0.0, 1.5707963) }
        out.to(x + rx, y + h)
        if rx > 0.0 { out.arc(x + rx, y + h - ry, rx, ry, 0.0, 1.5707963, 1.5707963) }
        out.to(x, y + ry)
        if rx > 0.0 { out.arc(x + rx, y + ry, rx, ry, 0.0, 3.1415927, 1.5707963) }
        out.close()
        return true
    }
    if self.reads(tag, 'circle') || self.reads(tag, 'ellipse') {
        var cx = self.length(self.prop(node, 'cx'), self.wide, 0.0)
        var cy = self.length(self.prop(node, 'cy'), self.high, 0.0)
        var r = self.length(self.prop(node, 'r'), self.wide, 0.0)
        var rx = self.length(self.prop(node, 'rx'), self.wide, r)
        var ry = self.length(self.prop(node, 'ry'), self.high, r)
        if rx <= 0.0 || ry <= 0.0 { return true }
        out.start(cx + rx, cy)
        out.arc(cx, cy, rx, ry, 0.0, 0.0, 6.2831853)
        out.close()
        return true
    }
    if self.reads(tag, 'line') {
        out.start(self.length(self.attr(node, 'x1'), self.wide, 0.0), self.length(self.attr(node, 'y1'), self.high, 0.0))
        out.to(self.length(self.attr(node, 'x2'), self.wide, 0.0), self.length(self.attr(node, 'y2'), self.high, 0.0))
        return true
    }
    if self.reads(tag, 'polygon') || self.reads(tag, 'polyline') {
        var s = self.attr(node, 'points')
        if s.at < 0 { return true }
        var i = s.at
        f32 x = 0.0
        f32 y = 0.0
        for self.number(&i, s.at + s.n, &x) && self.number(&i, s.at + s.n, &y) {
            if out.xs.len() == 0 { out.start(x, y) } else { out.to(x, y) }
        }
        if self.reads(tag, 'polygon') { out.close() }
        return true
    }
    return false
}

// --- strokes ----------------------------------------------------------------------------------------------------------------

const BUTT = 0
const ROUND = 1
const SQUARE = 2
const MITER = 0
const BEVEL = 2

// A shape with its points one way around, so that what lies over another adds to it.
fn lines_t.block(*self, vec<f32> p) {
    f32 area = 0.0
    var n = p.len() / 2
    var i = 0
    for i < n {
        var k = (i + 1) % n
        area += p[i * 2] * p[k * 2 + 1] - p[k * 2] * p[i * 2 + 1]
        i += 1
    }
    i = 0
    for i < n {
        var k = i
        if area < 0.0 { k = n - 1 - i }
        if i == 0 { self.start(p[k * 2], p[k * 2 + 1]) } else { self.to(p[k * 2], p[k * 2 + 1]) }
        i += 1
    }
    self.close()
}

fn lines_t.disc(*self, f32 x, f32 y, f32 r) {
    self.start(x + r, y)
    self.arc(x, y, r, r, 0.0, 0.0, 6.2831853)
    self.close()
}

// What a pen of the width `wide` leaves that goes along `self`.
fn lines_t.stroked(*self, f32 wide, int cap, int join, f32 most):lines_t {
    var out = lines_new(self.fine)
    var r = wide / 2.0
    var p = vec<f32>.alloc(&ac.heap, 0.0, 0)
    var i = 0
    for i < self.starts.len() && !out.full {
        // Without points that are where the one before is.
        var from = self.starts[i]
        var to = self.end(i)
        str.clear<f32>(&p)
        var k = from
        for k < to {
            var n = p.len()
            if n == 0 || p[n - 2] != self.xs[k] || p[n - 1] != self.ys[k] {
                p.push(self.xs[k])
                p.push(self.ys[k])
            }
            k += 1
        }
        var closed = self.closed[i]
        var n = p.len() / 2
        if closed && n > 1 && p[0] == p[n * 2 - 2] && p[1] == p[n * 2 - 1] { n -= 1 }
        i += 1
        if n == 1 {
            if cap == ROUND { out.disc(p[0], p[1], r) }
            continue
        }
        var parts = n
        if !closed { parts = n - 1 }
        k = 0
        for k < parts && !out.full {
            var a = k * 2
            var b = (k + 1) % n * 2
            var ax = p[a]
            var ay = p[a + 1]
            var bx = p[b]
            var by = p[b + 1]
            var long = libc.hypotf(bx - ax, by - ay)
            var ux = (bx - ax) / long * r
            var uy = (by - ay) / long * r
            if !closed && cap == SQUARE {
                if k == 0 {
                    ax -= ux
                    ay -= uy
                }
                if k == parts - 1 {
                    bx += ux
                    by += uy
                }
            }
            var q = vec<f32>.alloc(&ac.heap, 0.0, 0)
            push_point(&q, ax - uy, ay + ux)
            push_point(&q, ax + uy, ay - ux)
            push_point(&q, bx + uy, by - ux)
            push_point(&q, bx - uy, by + ux)
            out.block(q)
            if closed || k < parts - 1 {
                var c = (k + 2) % n * 2
                self.corner(&out, &q, p[b], p[b + 1], ux, uy, p[c] - p[b], p[c + 1] - p[b + 1], r, join, most)
            }
            q.deinit()
            k += 1
        }
        if !closed && cap == ROUND {
            out.disc(p[0], p[1], r)
            out.disc(p[n * 2 - 2], p[n * 2 - 1], r)
        }
    }
    p.deinit()
    return out
}

// What fills the corner at (x, y) between a line that came along u, as long as the pen's half width, and one that goes along v.
fn lines_t.corner(*self, ptr<lines_t> out, ptr<vec<f32>> q, f32 x, f32 y, f32 ux, f32 uy, f32 vx_in, f32 vy_in, f32 r, int join, f32 most) {
    var long = libc.hypotf(vx_in, vy_in)
    if long == 0.0 { return }
    var vx = vx_in / long * r
    var vy = vy_in / long * r
    var turn = ux * vy - uy * vx
    // The parts of a curve meet nearly straight.
    if ux * vx + uy * vy > 0.0 && libc.fabsf(turn) < 0.0001 * r * r { return }
    if join == ROUND {
        out.disc(x, y, r)
        return
    }
    // The outer side is where it does not turn to.
    f32 side = 1.0
    if turn > 0.0 { side = -1.0 }
    str.clear<f32>(q)
    push_point(q, x, y)
    push_point(q, x - uy * side, y + ux * side)
    if join == MITER {
        // The half angle between the lines: the tip is r / sin(half) away.
        var mx = -(uy + vy) * side
        var my = (ux + vx) * side
        var m = libc.hypotf(mx, my)
        if m > 0.0 {
            var tip = 2.0 * r * r / m
            if tip / r <= most { push_point(q, x + mx / m * tip, y + my / m * tip) }
        }
    }
    push_point(q, x - vy * side, y + vx * side)
    out.block(*q)
}

fn push_point(ptr<vec<f32>> p, f32 x, f32 y) {
    p.push(x)
    p.push(y)
}


// The same lines in dashes.
fn lines_t.dashed(*self, vec<f32> dashes, f32 offset):lines_t {
    var out = lines_new(self.fine)
    f32 whole = 0.0
    var i = 0
    for i < dashes.len() {
        whole += dashes[i]
        i += 1
    }
    // Each of the lines begins in the same dash, with the same much `left` of it. They are on and off by turns.
    var first = 0
    var first_left = libc.fmodf(offset, whole)
    if first_left < 0.0 { first_left += whole }
    for first_left >= dashes[first] && first + 1 < dashes.len() {
        first_left -= dashes[first]
        first += 1
    }
    first_left = dashes[first] - first_left
    i = 0
    for i < self.starts.len() && !out.full {
        var which = first
        var left = first_left
        var from = self.starts[i]
        var n = self.end(i) - from
        var parts = n
        if !self.closed[i] { parts = n - 1 }
        if which % 2 == 0 { out.start(self.xs[from], self.ys[from]) }
        var k = 0
        for k < parts && !out.full {
            var ax = self.xs[from + k]
            var ay = self.ys[from + k]
            var bx = self.xs[from + (k + 1) % n]
            var by = self.ys[from + (k + 1) % n]
            var long = libc.hypotf(bx - ax, by - ay)
            f32 at = 0.0
            for long - at > left && !out.full {
                at += left
                var x = ax + (bx - ax) * at / long
                var y = ay + (by - ay) * at / long
                if which % 2 == 0 { out.to(x, y) } else { out.start(x, y) }
                which = (which + 1) % dashes.len()
                left = dashes[which]
            }
            left -= long - at
            if which % 2 == 0 && long > 0.0 { out.to(bx, by) }
            k += 1
        }
        i += 1
    }
    return out
}

// --- filling ----------------------------------------------------------------------------------------------------------------

// Lines looked at in each row of pixels.
const FINE = 8

type cross_t = struct {
    f32 x
    int way
}

// Puts into `cover` how much of each pixel the shape covers, after `m`. Gives the first row of pixels with something and the one after
// the last.
fn svg_t.covers(*self, ptr<lines_t> shape, matrix_t m, bool even_odd):(int, int) {
    var w = self.w
    var rows = self.h * FINE
    self.takes(shape.xs.len() * 2 + rows)
    var crossings = 0
    // Where the crossings of each line begin among all.
    var from = vec<int>.alloc(&ac.heap, 0, rows + 1)
    var all = vec<cross_t>.alloc(&ac.heap, cross_t{}, 0)
    var pass = 0
    for pass < 2 && !self.beyond {
        var i = 0
        for i < shape.starts.len() && !self.beyond {
            var a = shape.starts[i]
            var end = shape.end(i)
            var k = a
            for k < end {
                var b = k + 1
                if b == end { b = a }
                var x0 = m.a * shape.xs[k] + m.c * shape.ys[k] + m.e
                var y0 = (m.b * shape.xs[k] + m.d * shape.ys[k] + m.f) * FINE as f32 - 0.5
                var x1 = m.a * shape.xs[b] + m.c * shape.ys[b] + m.e
                var y1 = (m.b * shape.xs[b] + m.d * shape.ys[b] + m.f) * FINE as f32 - 0.5
                k += 1
                if y0 == y1 || !(y0 - y0 == 0.0) || !(y1 - y1 == 0.0) { continue }
                var way = 1
                if y0 > y1 {
                    way = -1
                    var t = y0
                    y0 = y1
                    y1 = t
                    t = x0
                    x0 = x1
                    x1 = t
                }
                var low = libc.ceilf(libc.fminf(libc.fmaxf(y0, 0.0), rows as f32)) as int
                var high = libc.ceilf(libc.fminf(libc.fmaxf(y1, 0.0), rows as f32)) as int
                if pass == 0 { crossings += high - low }
                if crossings > MOST_CROSSINGS {
                    self.beyond = true
                    break
                }
                for low < high {
                    if pass == 0 { from[low + 1] += 1 } else {
                        all[from[low]] = cross_t{x: x0 + (x1 - x0) * (low as f32 - y0) / (y1 - y0), way: way}
                        from[low] += 1
                    }
                    low += 1
                }
            }
            i += 1
        }
        if pass == 0 {
            i = 0
            for i < rows {
                from[i + 1] += from[i]
                i += 1
            }
            all.deinit()
            all = vec<cross_t>.alloc(&ac.heap, cross_t{}, from[rows])
        }
        pass += 1
    }
    self.takes(crossings)
    // Now each `from` is where those of the next line begin.
    var first = rows
    var last = 0
    var row = 0
    for row < rows && !self.beyond {
        var a = 0
        if row > 0 { a = from[row - 1] }
        var b = from[row]
        if b > a {
            if first == rows { first = row }
            last = row + 1
        }
        // In order from the left.
        var i = a + 1
        for i < b && !self.beyond {
            var c = all[i]
            var k = i
            for k > a && all[k - 1].x > c.x {
                all[k] = all[k - 1]
                k -= 1
            }
            self.takes(i - k)
            all[k] = c
            i += 1
        }
        var wind = 0
        i = a
        for i < b {
            wind += all[i].way
            var on = wind != 0
            if even_odd { on = (i - a) % 2 == 0 }
            if on && i + 1 < b { span(&self.cover, row / FINE * w, w, all[i].x, all[i + 1].x) }
            i += 1
        }
        row += 1
    }
    from.deinit()
    all.deinit()
    return (first / FINE, (last + FINE - 1) / FINE)
}

fn span(ptr<vec<f32>> out, int row, int w, f32 from, f32 to) {
    var a = libc.fmaxf(from, 0.0)
    var b = libc.fminf(to, w as f32)
    if b <= a { return }
    const PART = 0.125
    var i = a as int
    var last = b as int
    if i == last {
        (*out)[row + i] += (b - a) * PART
        return
    }
    (*out)[row + i] += ((i + 1) as f32 - a) * PART
    i += 1
    for i < last {
        (*out)[row + i] += PART
        i += 1
    }
    if last < w { (*out)[row + last] += (b - last as f32) * PART }
}

// --- gradients --------------------------------------------------------------------------------------------------------------

type stop_t = struct {
    f32 at
    [f32; 4] color
}

type gradient_t = struct {
    bool radial
    [f32; 5] v // x1 y1 x2 y2, or cx cy r fx fy
    // From the picture's pixels to the gradient's own place.
    matrix_t back
    vec<stop_t> stops
    int spread // 0 pad, 1 reflect, 2 repeat
}

// An attribute of a gradient, or of the one it is made after.
fn svg_t.of_gradient(*self, int node, string name):span_t {
    var at = node
    var steps = 0
    for at >= 0 && steps < DEEPEST {
        var s = self.attr(at, name)
        if s.at >= 0 { return s }
        at = self.href(at)
        steps += 1
    }
    if at >= 0 { self.beyond = true }
    return span_t{at: -1}
}

fn svg_t.gradient(*self, int node, matrix_t m, [f32; 4] box):gradient_t {
    var g = gradient_t{radial: self.reads(self.nodes[node].tag, 'radialGradient'), stops: vec<stop_t>.alloc(&ac.heap, stop_t{}, 0)}
    var in_box = !self.reads(self.of_gradient(node, 'gradientUnits'), 'userSpaceOnUse')
    f32 w = 1.0
    f32 h = 1.0
    if !in_box {
        w = self.wide
        h = self.high
    }
    if g.radial {
        g.v[0] = self.length(self.of_gradient(node, 'cx'), w, w / 2.0)
        g.v[1] = self.length(self.of_gradient(node, 'cy'), h, h / 2.0)
        g.v[2] = self.length(self.of_gradient(node, 'r'), w, w / 2.0)
        g.v[3] = self.length(self.of_gradient(node, 'fx'), w, g.v[0])
        g.v[4] = self.length(self.of_gradient(node, 'fy'), h, g.v[1])
    } else {
        g.v[0] = self.length(self.of_gradient(node, 'x1'), w, 0.0)
        g.v[1] = self.length(self.of_gradient(node, 'y1'), h, 0.0)
        g.v[2] = self.length(self.of_gradient(node, 'x2'), w, w)
        g.v[3] = self.length(self.of_gradient(node, 'y2'), h, 0.0)
    }
    var to = m
    if in_box { to = to.then(matrix_t{a: box[2] - box[0], d: box[3] - box[1], e: box[0], f: box[1]}) }
    g.back = to.then(self.transform(self.of_gradient(node, 'gradientTransform'))).back()
    var way = self.of_gradient(node, 'spreadMethod')
    if self.reads(way, 'reflect') { g.spread = 1 } else if self.reads(way, 'repeat') { g.spread = 2 }
    // The first of those it goes back to that has stops.
    var at = node
    var steps = 0
    for at >= 0 && steps < DEEPEST && g.stops.len() == 0 {
        var i = at + 1
        self.takes(self.nodes[at].next - at)
        for i < self.nodes[at].next && !self.beyond {
            if self.reads(self.nodes[i].tag, 'stop') {
                var black = color_paint(0, 1.0)
                var own = self.paint(self.prop(i, 'color'), black, black)
                var p = self.paint(self.prop(i, 'stop-color'), black, own)
                var s = stop_t{at: self.length(self.prop(i, 'offset'), 1.0, 0.0), color: p.color}
                s.color[3] = s.color[3] * self.length(self.prop(i, 'stop-opacity'), 1.0, 1.0)
                if g.stops.len() > 0 && s.at < g.stops[g.stops.len() - 1].at { s.at = g.stops[g.stops.len() - 1].at }
                g.stops.push(s)
            }
            i += 1
        }
        at = self.href(at)
        steps += 1
    }
    return g
}

fn gradient_t.at(*self, f32 px, f32 py, ptr<[f32; 4]> out) {
    var x = self.back.a * px + self.back.c * py + self.back.e
    var y = self.back.b * px + self.back.d * py + self.back.f
    f32 t = 0.0
    if self.radial {
        // How far along the line from the focus through the point to the edge of the circle.
        var r = self.v[2]
        var dx = x - self.v[3]
        var dy = y - self.v[4]
        var ex = self.v[3] - self.v[0]
        var ey = self.v[4] - self.v[1]
        var a = dx * dx + dy * dy
        var b = dx * ex + dy * ey
        var c = ex * ex + ey * ey - r * r
        var root = b * b - a * c
        if r <= 0.0 { t = 1.0 } else if a > 0.0 && root >= 0.0 {
            var s = (libc.sqrtf(root) - b) / a
            if s > 0.0 { t = 1.0 / s }
        }
    } else {
        var dx = self.v[2] - self.v[0]
        var dy = self.v[3] - self.v[1]
        var long = dx * dx + dy * dy
        if long > 0.0 { t = ((x - self.v[0]) * dx + (y - self.v[1]) * dy) / long } else { t = 1.0 }
    }
    if self.spread == 2 { t = t - libc.floorf(t) } else if self.spread == 1 {
        t = t - libc.floorf(t / 2.0) * 2.0
        if t > 1.0 { t = 2.0 - t }
    }
    var n = self.stops.len()
    if t <= self.stops[0].at {
        *out = self.stops[0].color
        return
    }
    var i = 1
    for i < n && self.stops[i].at < t {
        i += 1
    }
    if i == n {
        *out = self.stops[n - 1].color
        return
    }
    var a = &self.stops[i - 1]
    var b = &self.stops[i]
    var way = (t - a.at) / (b.at - a.at)
    var k = 0
    for k < 4 {
        (*out)[k] = a.color[k] + (b.color[k] - a.color[k]) * way
        k += 1
    }
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

// What a node gives those in it.
type pen_t = struct {
    matrix_t m
    paint_t fill
    paint_t stroke
    paint_t color
    f32 fill_much
    f32 stroke_much
    f32 width
    int cap
    int join
    f32 miter
    bool even_odd
    bool clip_even_odd
    span_t dashes
    f32 dash_at
}

fn svg_t.kept(*self, int node, string name, f32 was):f32 { return self.length(self.prop(node, name), 1.0, was) }

fn svg_t.pen(*self, int node, pen_t was):pen_t {
    var p = was
    p.m = was.m.then(self.transform(self.prop(node, 'transform')))
    p.color = self.paint(self.prop(node, 'color'), was.color, was.color)
    p.fill = self.paint(self.prop(node, 'fill'), was.fill, p.color)
    p.stroke = self.paint(self.prop(node, 'stroke'), was.stroke, p.color)
    p.fill_much = self.kept(node, 'fill-opacity', was.fill_much)
    p.stroke_much = self.kept(node, 'stroke-opacity', was.stroke_much)
    p.width = self.kept(node, 'stroke-width', was.width)
    p.miter = self.kept(node, 'stroke-miterlimit', was.miter)
    p.dash_at = self.kept(node, 'stroke-dashoffset', was.dash_at)
    var s = self.prop(node, 'stroke-linecap')
    if s.at >= 0 {
        p.cap = BUTT
        if self.reads(s, 'round') { p.cap = ROUND } else if self.reads(s, 'square') { p.cap = SQUARE }
    }
    s = self.prop(node, 'stroke-linejoin')
    if s.at >= 0 {
        p.join = MITER
        if self.reads(s, 'round') { p.join = ROUND } else if self.reads(s, 'bevel') { p.join = BEVEL }
    }
    s = self.prop(node, 'fill-rule')
    if s.at >= 0 { p.even_odd = self.reads(s, 'evenodd') }
    s = self.prop(node, 'clip-rule')
    if s.at >= 0 { p.clip_even_odd = self.reads(s, 'evenodd') }
    s = self.prop(node, 'stroke-dasharray')
    if s.at >= 0 {
        p.dashes = s
        if self.reads(s, 'none') { p.dashes = span_t{} }
    }
    return p
}

// Colors times how strong they are, and that: 4 numbers a pixel.
fn svg_t.layer(*self):vec<f32> {
    self.takes(self.w * self.h * 4)
    return vec<f32>.alloc(&ac.heap, 0.0, self.w * self.h * 4)
}

fn over(ptr<vec<f32>> onto, int at, [f32; 4] c, f32 much) {
    var a = c[3] * much
    if a <= 0.0 { return }
    var i = 0
    for i < 3 {
        (*onto)[at + i] = c[i] * a + (*onto)[at + i] * (1.0 - a)
        i += 1
    }
    (*onto)[at + 3] = a + (*onto)[at + 3] * (1.0 - a)
}

fn svg_t.fill(*self, ptr<vec<f32>> onto, ptr<lines_t> shape, pen_t p, paint_t paint, f32 much, bool even_odd, [f32; 4] box) {
    if paint.kind == NO_PAINT || much <= 0.0 || shape.xs.len() == 0 { return }
    var g = gradient_t{}
    if paint.kind == GRADIENT {
        g = self.gradient(paint.node, p.m, box)
        if g.stops.len() == 0 {
            g.stops.deinit()
            return
        }
    }
    var rows = self.covers(shape, p.m, even_odd)
    var c = paint.color
    var i = rows[0] * self.w
    var end = rows[1] * self.w
    if end > i { self.takes((end - i) * (4 + g.stops.len())) }
    for i < end {
        var cover = self.cover[i]
        if cover > 0.0 {
            if paint.kind == GRADIENT { g.at((i % self.w) as f32 + 0.5, (i / self.w) as f32 + 0.5, &c) }
            over(onto, i * 4, c, libc.fminf(cover, 1.0) * much)
            self.cover[i] = 0.0
        }
        i += 1
    }
    if paint.kind == GRADIENT { g.stops.deinit() }
}

fn bounds(ptr<lines_t> s):[f32; 4] {
    [f32; 4] b = [0.0, 0.0, 0.0, 0.0]
    var i = 0
    for i < s.xs.len() {
        if i == 0 || s.xs[i] < b[0] { b[0] = s.xs[i] }
        if i == 0 || s.ys[i] < b[1] { b[1] = s.ys[i] }
        if i == 0 || s.xs[i] > b[2] { b[2] = s.xs[i] }
        if i == 0 || s.ys[i] > b[3] { b[3] = s.ys[i] }
        i += 1
    }
    return b
}

fn svg_t.draw_shape(*self, int node, pen_t p, ptr<vec<f32>> onto) {
    var s = lines_new(p.m.size())
    if self.shape(node, &s) && s.full { self.beyond = true }
    if s.xs.len() > 0 && !self.beyond {
        var box = bounds(&s)
        self.fill(onto, &s, p, p.fill, p.fill_much, p.even_odd, box)
        if p.stroke.kind != NO_PAINT && p.width > 0.0 {
            var way = s
            var dashes = vec<f32>.alloc(&ac.heap, 0.0, 0)
            f32 whole = 0.0
            var wrong = false
            f32 v = 0.0
            var i = p.dashes.at
            self.takes(p.dashes.n)
            for self.number(&i, p.dashes.at + p.dashes.n, &v) {
                dashes.push(v)
                whole += v
                if v < 0.0 { wrong = true }
            }
            // As if there were none.
            if wrong { whole = 0.0 }
            // One of an odd number goes on with itself.
            if dashes.len() % 2 == 1 {
                var n = dashes.len()
                i = 0
                for i < n {
                    dashes.push(dashes[i])
                    i += 1
                }
            }
            if whole > 0.0 { way = s.dashed(dashes, p.dash_at) }
            var line = way.stroked(p.width, p.cap, p.join, p.miter)
            if way.full || line.full { self.beyond = true } else { self.fill(onto, &line, p, p.stroke, p.stroke_much, false, box) }
            line.free()
            if whole > 0.0 { way.free() }
            dashes.deinit()
        }
    }
    s.free()
}

fn svg_t.draw(*self, int node, pen_t was, ptr<vec<f32>> onto) {
    if self.depth == DEEPEST { self.beyond = true }
    if self.beyond { return }
    self.depth += 1
    self.nodes[node].busy = true
    self.draw_node(node, was, onto)
    self.nodes[node].busy = false
    self.depth -= 1
}

// With what it is cut to and how strong it is.
fn svg_t.draw_node(*self, int node, pen_t was, ptr<vec<f32>> onto) {
    var tag = self.nodes[node].tag
    if self.reads(self.prop(node, 'display'), 'none') || self.reads(self.prop(node, 'visibility'), 'hidden') { return }
    // What is only there to be used, and what is not a picture.
    var group = self.reads(tag, 'g') || self.reads(tag, 'svg') || self.reads(tag, 'a') || self.reads(tag, 'switch')
    var use = self.reads(tag, 'use')
    if !group && !use && !self.reads(tag, 'path') && !self.reads(tag, 'rect') && !self.reads(tag, 'circle') && !self.reads(tag, 'ellipse') && !self.reads(tag, 'line') && !self.reads(tag, 'polygon') && !self.reads(tag, 'polyline') { return }
    var p = self.pen(node, was)
    var much = self.kept(node, 'opacity', 1.0)
    if much <= 0.0 { return }
    var clip = self.named(self.prop(node, 'clip-path'))
    var mask = self.named(self.prop(node, 'mask'))
    var soft = self.blur(self.named(self.prop(node, 'filter'))) * p.m.size()
    if much >= 1.0 && clip < 0 && mask < 0 && soft <= 0.0 {
        self.inside(node, p, group, use, onto)
        return
    }
    var own = self.layer()
    self.inside(node, p, group, use, &own)
    if soft > 0.0 { self.blurs(&own, soft) }
    if clip >= 0 && self.reads(self.nodes[clip].tag, 'clipPath') { self.cut_to(&own, clip, p, false) }
    if mask >= 0 && self.reads(self.nodes[mask].tag, 'mask') { self.cut_to(&own, mask, p, true) }
    var i = 0
    for i < own.len() {
        var a = own[i + 3] * much
        if a > 0.0 {
            var k = 0
            for k < 4 {
                (*onto)[i + k] = own[i + k] * much + (*onto)[i + k] * (1.0 - a)
                k += 1
            }
        }
        i += 4
    }
    own.deinit()
}

fn svg_t.inside(*self, int node, pen_t p, bool group, bool use, ptr<vec<f32>> onto) {
    if use {
        var of = self.href(node)
        if of < 0 { return }
        var q = p
        q.m = p.m.then(moved_by(self.length(self.attr(node, 'x'), self.wide, 0.0), self.length(self.attr(node, 'y'), self.high, 0.0)))
        if self.reads(self.nodes[of].tag, 'symbol') { self.children(of, self.pen(of, q), onto) } else { self.draw(of, q, onto) }
    } else if group { self.children(node, p, onto) } else { self.draw_shape(node, p, onto) }
}

fn svg_t.children(*self, int node, pen_t p, ptr<vec<f32>> onto) {
    self.nodes[node].busy = true
    var i = node + 1
    for i < self.nodes[node].next && !self.beyond {
        self.draw(i, p, onto)
        i = self.nodes[i].next
    }
    self.nodes[node].busy = false
}

// Leaves of a layer what the shapes in `node` cover, or with `light` as much as they are light.
fn svg_t.cut_to(*self, ptr<vec<f32>> own, int node, pen_t p, bool light) {
    var cover = self.layer()
    var q = self.fresh(p.m)
    q = self.pen(node, q)
    if !light { q.even_odd = q.clip_even_odd }
    self.children(node, q, &cover)
    var i = 0
    for i < cover.len() {
        var much = cover[i + 3]
        if light { much = 0.2126 * cover[i] + 0.7152 * cover[i + 1] + 0.0722 * cover[i + 2] }
        var k = 0
        for k < 4 {
            (*own)[i + k] = (*own)[i + k] * much
            k += 1
        }
        i += 4
    }
    cover.deinit()
}

fn svg_t.fresh(*self, matrix_t m):pen_t {
    var black = color_paint(0, 1.0)
    return pen_t{m: m, fill: black, color: black, fill_much: 1.0, stroke_much: 1.0, width: 1.0, miter: 4.0}
}

// How far a filter blurs, 0 for one that does not.
fn svg_t.blur(*self, int node):f32 {
    if node < 0 { return 0.0 }
    self.takes(self.nodes[node].next - node)
    var i = node + 1
    for i < self.nodes[node].next {
        if self.reads(self.nodes[i].tag, 'feGaussianBlur') { return self.length(self.attr(i, 'stdDeviation'), 1.0, 0.0) }
        i += 1
    }
    return 0.0
}

// Three means over a box one after the other are nearly a bell.
fn svg_t.blurs(*self, ptr<vec<f32>> own, f32 sigma) {
    var r = (sigma * 0.94) as int
    if r < 1 { return }
    self.takes(self.w * self.h * 4 * 6 * 2)
    var line = vec<f32>.alloc(&ac.heap, 0.0, 0)
    var turn = 0
    for turn < 6 {
        var n = self.w
        var lines = self.h
        var step = 4
        var next = self.w * 4
        if turn % 2 == 1 {
            n = self.h
            lines = self.w
            step = self.w * 4
            next = 4
        }
        var i = 0
        for i < lines * 4 {
            var at = i / 4 * next + i % 4
            str.clear<f32>(&line)
            var k = 0
            for k < n {
                line.push((*own)[at + k * step])
                k += 1
            }
            f32 sum = 0.0
            k = 0
            for k < r && k < n {
                sum += line[k]
                k += 1
            }
            k = 0
            for k < n {
                if k + r < n { sum += line[k + r] }
                if k > r { sum -= line[k - r - 1] }
                (*own)[at + k * step] = sum / (2 * r + 1) as f32
                k += 1
            }
            i += 1
        }
        turn += 1
    }
    line.deinit()
}

// The picture in the `n` bytes at `text`, as large as fits into w × h pixels, RGBA and not premultiplied, in room of `room`. Null when it is
// none or beyond the limits. `color` is for a mark of one color, which is filled with it; 0 leaves the document's.
fn svg_draw(anyptr text, int n, int w, int h, u32 color, ptr<img_t> out) {
    var s = svg_t{text: text as int, n: n, nodes: vec<node_t>.alloc(&ac.heap, node_t{}, 0), attrs: vec<attr_t>.alloc(&ac.heap, attr_t{}, 0), rules: vec<rule_t>.alloc(&ac.heap, rule_t{}, 0)}
    s.parse()
    var root = 0
    for root < s.nodes.len() && !s.reads(s.nodes[root].tag, 'svg') {
        root += 1
    }
    if root < s.nodes.len() && !s.beyond {
        [f32; 4] box = [0.0, 0.0, 0.0, 0.0]
        var view = s.attr(root, 'viewBox')
        var i = view.at
        var k = 0
        for view.at >= 0 && k < 4 && s.number(&i, view.at + view.n, &box[k]) {
            k += 1
        }
        if k < 4 {
            box[0] = 0.0
            box[1] = 0.0
            box[2] = s.length(s.attr(root, 'width'), 100.0, 0.0)
            box[3] = s.length(s.attr(root, 'height'), 100.0, 0.0)
        }
        if box[2] > 0.0 && box[3] > 0.0 {
            var by = libc.fminf(w as f32 / box[2], h as f32 / box[3])
            s.w = libc.fminf(libc.fmaxf(libc.roundf(box[2] * by), 1.0), w as f32) as int
            s.h = libc.fminf(libc.fmaxf(libc.roundf(box[3] * by), 1.0), h as f32) as int
            s.cover = vec<f32>.alloc(&ac.heap, 0.0, s.w * s.h)
            s.wide = box[2]
            s.high = box[3]
            var m = matrix_t{a: s.w as f32 / box[2], d: s.h as f32 / box[3]}
            var p = s.pen(root, s.fresh(m.then(moved_by(-box[0], -box[1]))))
            if color != 0 {
                p.color = color_paint((color & 0xffffff) as int, 1.0)
                p.fill = p.color
            }
            var onto = s.layer()
            s.children(root, p, &onto)
            if !s.beyond { s.give(onto, out) }
            onto.deinit()
            s.cover.deinit()
        }
    }
    s.nodes.deinit()
    s.attrs.deinit()
    s.rules.deinit()
}

fn svg_t.give(*self, vec<f32> onto, ptr<img_t> out) {
    out.w = self.w as i32
    out.h = self.h as i32
    out.rgba = room((self.w * self.h * 4) as u64)
    var to = out.rgba as int
    var i = 0
    for i < onto.len() {
        var a = onto[i + 3]
        var k = 0
        for k < 3 && a > 0.0 {
            *((to + i + k) as anyptr as ptr<u8>) = (libc.fminf(onto[i + k] / a, 1.0) * 255.0 + 0.5) as u8
            k += 1
        }
        *((to + i + 3) as anyptr as ptr<u8>) = (libc.fminf(a, 1.0) * 255.0 + 0.5) as u8
        i += 4
    }
}
