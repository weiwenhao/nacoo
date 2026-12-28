// color.x: what of a copied text is a color, in the notations CSS has
import libc
import nacoo.src.str

// Red, green, blue and alpha, 0 to 1.
pub type color_t = struct {
    bool ok
    f64 r
    f64 g
    f64 b
    f64 a
}

pub fn color_t.argb(self):u32 { return byte(self.a) << 24 | byte(self.r) << 16 | byte(self.g) << 8 | byte(self.b) }

fn byte(f64 v):u32 { return ((v * 255.0 + 0.5) as int) as u32 }

fn clamp(f64 v):f64 {
    if v < 0.0 { return 0.0 }
    if v > 1.0 { return 1.0 }
    if v != v { return 0.0 }
    return v
}

fn rgb(f64 r, f64 g, f64 b, f64 a):color_t { return color_t{ok: true, r: clamp(r), g: clamp(g), b: clamp(b), a: clamp(a)} }

fn hex(int c):int {
    if c >= 48 && c <= 57 { return c - 48 }
    var l = c | 32
    if l >= 97 && l <= 102 { return l - 87 }
    return -1
}

fn letter(int c):bool { return (c | 32) >= 97 && (c | 32) <= 122 }

fn from_hex(string s):color_t {
    var n = s.len()
    if n != 3 && n != 4 && n != 6 && n != 8 { return color_t{} }
    var i = 0
    for i < n {
        if hex(s[i] as int) < 0 { return color_t{} }
        i += 1
    }
    [f64; 4] v = [0.0, 0.0, 0.0, 1.0]
    var each = 2
    if n <= 4 { each = 1 }
    i = 0
    for i * each < n {
        var h = hex(s[i * each] as int)
        if each == 1 { h = h * 17 } else { h = h * 16 + hex(s[i * 2 + 1] as int) }
        v[i] = h as f64 / 255.0
        i += 1
    }
    return rgb(v[0], v[1], v[2], v[3])
}

// A number as CSS writes it: digits, a point, a minus.
fn number(string s):(bool, f64) {
    var i = 0
    var dots = 0
    var digits = 0
    for i < s.len() {
        var c = s[i] as int
        if c == 46 { dots += 1 } else if c >= 48 && c <= 57 { digits += 1 } else if c != 45 || i > 0 { return (false, 0.0) }
        i += 1
    }
    if digits == 0 || dots > 1 { return (false, 0.0) }
    return (true, libc.atof(s.to_cstr()))
}

fn part(string s, f64 scale):(bool, f64) {
    if str.ends(s, '%') {
        var p = number(str.sub(s, 0, s.len() - 1))
        return (p[0], p[1] / 100.0)
    }
    var p = number(s)
    return (p[0], p[1] / scale)
}

fn angle(string s):(bool, f64) {
    var t = s
    if str.ends(t, 'deg') { t = str.sub(t, 0, t.len() - 3) }
    var p = number(t)
    var d = libc.fmod(p[1], 360.0)
    if p[1] < 0.0 { d += 360.0 }
    return (p[0], d)
}

fn from_hsl(f64 h, f64 s, f64 l, f64 a):color_t {
    var chroma = (1.0 - libc.fabs(2.0 * l - 1.0)) * s
    var x = h / 60.0
    var second = chroma * (1.0 - libc.fabs(libc.fmod(x, 2.0) - 1.0))
    var base = l - chroma / 2.0
    if x < 1.0 { return rgb(chroma + base, second + base, base, a) }
    if x < 2.0 { return rgb(second + base, chroma + base, base, a) }
    if x < 3.0 { return rgb(base, chroma + base, second + base, a) }
    if x < 4.0 { return rgb(base, second + base, chroma + base, a) }
    if x < 5.0 { return rgb(second + base, base, chroma + base, a) }
    return rgb(chroma + base, base, second + base, a)
}

fn gamma(f64 v):f64 {
    if v <= 0.0031308 { return v * 12.92 }
    return 1.055 * libc.pow(v, 1.0 / 2.4) - 0.055
}

fn from_oklch(f64 l, f64 c, f64 h, f64 alpha):color_t {
    var r = h * 3.14159265358979 / 180.0
    var a = c * libc.cos(r)
    var b = c * libc.sin(r)
    var x = l + 0.3963377774 * a + 0.2158037573 * b
    var y = l - 0.1055613458 * a - 0.0638541728 * b
    var z = l - 0.0894841775 * a - 1.2914855480 * b
    x = x * x * x
    y = y * y * y
    z = z * z * z
    return rgb(gamma(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z), gamma(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z), gamma(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z), alpha)
}

// The parts between the brackets: with commas, or with spaces and a slash before the alpha.
fn parts(string s, ptr<[string; 4]> out):int {
    var comma = str.has(s, ',')
    if comma && str.has(s, '/') { return 0 }
    var n = 0
    var slash = -1
    var i = 0
    for i < s.len() {
        for i < s.len() && str.blank(s[i] as int) {
            i += 1
        }
        if i == s.len() { break }
        if !comma && s[i] == 47 {
            if slash >= 0 { return 0 }
            slash = n
            i += 1
            continue
        }
        var from = i
        for i < s.len() && s[i] != 44 && (comma || (s[i] != 47 && !str.blank(s[i] as int))) {
            i += 1
        }
        if n == 4 { return 0 }
        var got = str.trim(str.sub(s, from, i))
        if got.len() == 0 { return 0 }
        (*out)[n] = got
        n += 1
        if comma { i += 1 }
    }
    if !comma && ((n == 4 && slash != 3) || (n == 3 && slash >= 0)) { return 0 }
    if comma && s.len() > 0 && s[s.len() - 1] == 44 { return 0 }
    return n
}

fn from_call(string s):color_t {
    var open = str.find(s, '(', 0)
    if open < 0 { return color_t{} }
    var o = str.buf()
    var i = 0
    for i < open {
        o.byte((s[i] as int) | 32)
        i += 1
    }
    var name = o.done()
    [string; 4] p = ['', '', '', '']
    var n = parts(str.sub(s, open + 1, s.len() - 1), &p)
    if n < 3 { return color_t{} }
    var alpha = (true, 1.0)
    if n == 4 { alpha = part(p[3], 1.0) }
    if !alpha[0] { return color_t{} }
    if name == 'rgb' || name == 'rgba' {
        var r = part(p[0], 255.0)
        var g = part(p[1], 255.0)
        var b = part(p[2], 255.0)
        if r[0] && g[0] && b[0] { return rgb(r[1], g[1], b[1], alpha[1]) }
    } else if name == 'hsl' || name == 'hsla' {
        var h = angle(p[0])
        var sat = part(p[1], 1.0)
        var l = part(p[2], 1.0)
        if h[0] && sat[0] && l[0] && str.ends(p[1], '%') && str.ends(p[2], '%') { return from_hsl(h[1], clamp(sat[1]), clamp(l[1]), alpha[1]) }
    } else if name == 'oklch' {
        var l = part(p[0], 1.0)
        var c = part(p[1], 1.0)
        var h = angle(p[2])
        if l[0] && c[0] && h[0] {
            var chroma = c[1]
            if str.ends(p[1], '%') { chroma = chroma * 0.4 }
            return from_oklch(l[1], chroma, h[1], alpha[1])
        }
    }
    return color_t{}
}

pub fn parse(string text):color_t {
    if text.len() > 2048 { return color_t{} }
    var s = str.trim(text)
    var n = s.len()
    if n == 0 || n > 64 { return color_t{} }
    if s[n - 1] == 41 && letter(s[0] as int) { return from_call(s) }
    if s[0] == 35 { return from_hex(str.sub(s, 1, n)) }
    if n != 6 { return color_t{} }
    // Six digits alone are a number.
    var i = 0
    for i < n && !letter(s[i] as int) {
        i += 1
    }
    if i == n { return color_t{} }
    return from_hex(s)
}
