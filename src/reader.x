// reader.x: a long text in a box: laid out in pieces, only as far as it shows
import allocator as ac
import cpui.core as core
import nacoo.src.ink
import nacoo.src.pal
import nacoo.src.str

// The bytes from `from` to `to`, at `y` of the whole.
type block_t = struct {
    int from
    int to
    f32 y
}

pub type reader_t = struct {
    vec<block_t> blocks
    int end // of what is laid out
    f32 high
    pal.list_t pane
}

pub fn reader():reader_t { return reader_t{blocks: vec<block_t>.alloc(&ac.heap, block_t{}, 0), pane: pal.list_t{}} }

// The next text is another one.
pub fn reader_t.begin(*self) {
    str.clear<block_t>(&self.blocks)
    self.end = 0
    self.high = 0.0
    self.pane.at = 0.0
}

fn piece(string s, block_t b, int flags, f32 wide, f32 leading, u32 color):ink.pic_t {
    return ink.para_pic(str.sub(s, b.from, b.to), 11.0, 400, flags, wide, 0, leading, color)
}

pub fn reader_t.show(*self, ptr<core.ui_core_t> ui, string s, f32 x, f32 y, f32 w, f32 h, int flags, f32 leading, u32 color) {
    self.pane.view = h
    // More pieces until they reach below what shows.
    for self.end < s.len() && self.high < self.pane.at + h + 200.0 {
        var to = str.find(s, '\n', self.end)
        if to < 0 { to = s.len() }
        if to - self.end > 3000 { to = self.end + str.runes(str.sub(s, self.end, self.end + 3000), 700).len() }
        var b = block_t{from: self.end, to: to, y: self.high}
        self.blocks.push(b)
        if to > self.end { self.high += piece(s, b, flags, w, leading, color).height } else { self.high += leading }
        self.end = to
        if to < s.len() && s[to] == 10 { self.end += 1 }
    }
    self.pane.content = self.high
    if self.end < s.len() { self.pane.content += h }
    self.pane.limit()
    var me = self
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
        var i = 0
        for i < me.blocks.len() {
            var b = me.blocks[i]
            var at = b.y - me.pane.at
            if at >= h { break }
            if b.to > b.from && (i + 1 == me.blocks.len() || me.blocks[i + 1].y > me.pane.at) { ink.put(ui, piece(s, b, flags, w, leading, color), 0.0, at) }
            i += 1
        }
    })
}
