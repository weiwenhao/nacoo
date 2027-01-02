#!target windows
mod mac

// windows_symbols.x: the symbols and the tiles with one. Their names are those of SF Symbols; each is drawn as the nearest of Segoe Fluent
// Icons, the font of the system's own symbols
import cpui.src.font as fonts
import cpui.src.render
import libc
import nacoo.src.str

// Names without what says that they are filled, and the characters of the font.
const SYMBOLS = 'accessibility E776|archivebox E7B8|arrow.clockwise E72C|arrow.counterclockwise E777|arrow.down E74B|arrow.right E72A|arrow.right.doc.on.clipboard E77F|arrow.turn.down.right EE35|arrow.up E74A|arrow.up.forward.app E8A7|arrow.up.right E8AD|at E910|backward.end E892|bell.slash E7ED|bluetooth E702|bolt E945|checkmark E73E|checkmark.circle E930|chevron.backward E76B|chevron.down E70D|chevron.forward E76C|chevron.left E76B|chevron.up E70E|chevron.up.chevron.down EC8F|circle.dashed E9F3|circle.lefthalf.filled E7A1|display E7F4|doc E7C3|doc.badge.exclamationmark E7C3|doc.on.clipboard F0E3|doc.on.doc E8C8|doc.plaintext F000|doc.richtext E8A1|doc.text F000|doc.text.magnifyingglass EE1A|eject F847|exclamationmark EDB1|exclamationmark.triangle E7BA|externaldrive E88E|eye E7B3|eye.circle E7B3|eye.slash ED1A|eye.slash.circle ED1A|eyedropper EF3C|face.smiling E76E|face.smiling.inverse E76E|film E8B2|folder E8B7|forward.end E893|gearshape E713|info EA1F|info.circle E946|internaldrive EDA2|keyboard E765|link E71B|list.bullet E8FD|list.bullet.rectangle E9A4|list.clipboard F0E3|list.dash.header.rectangle E9A4|lock E72E|lock.shield EA18|macwindow E737|macwindow.on.rectangle EE40|magnifyingglass E721|mic E720|mic.slash F781|minus.circle ECC9|minus.magnifyingglass E71F|moon.zzz E708|pencil E70F|photo EB9F|pin E718|pin.slash E77A|playpause E768|plus E710|plus.forwardslash.minus E8EF|plus.magnifyingglass E8A3|power E7E8|rectangle.inset.filled E7F4|rectangle.portrait.and.arrow.right F3B1|slider.horizontal.3 E9E9|speaker E992|speaker.minus E993|speaker.plus E995|speaker.slash E74F|speaker.wave.1 E993|speaker.wave.2 E994|speaker.wave.3 E995|square.and.arrow.up E72D|square.grid.2x2 E8A9|squares.leading.rectangle E7C4|star E734|star.fill E735|star.slash E8D9|switch.2 E9E9|terminal E756|text.cursor E8AC|textformat E8D2|trash E74D|trash.slash E74D|waveform F61F|xmark E8BB|xmark.circle EA39|xmark.circle.fill EB90|checkmark.circle.fill EC61'

// The character for a symbol, '' when there is none.
fn symbol_for(string name):string {
    var code = looked_up(SYMBOLS, 0, name, 1)
    if code.len() == 0 && str.ends(name, '.fill') { code = looked_up(SYMBOLS, 0, str.sub(name, 0, name.len() - 5), 1) }
    if code.len() == 0 { return '' }
    var c = 0
    for i in 0..4 { c = c << 4 | hex(code[i] as int) }
    var o = str.buf()
    put_rune(&o, c)
    return o.done()
}

pub fn has_symbol(string name):bool { return symbol_for(name).len() > 0 }

// The font's symbols fill a square as high as the font. SF Symbols are as large as the letters beside them, which makes a round one 1.2 of the
// text's size.
const OVER_TEXT = 1.2

fn put_symbol(ptr<render.frame_t> frame, string symbol, f32 x, f32 y, f32 side, u32 color) { frame.text(fonts.font_custom(0, side), x, y + side, symbol, color_of(color), frame.bounds) }

pub fn symbol(string name, f32 size, int weight, int flags, f32 fit, u32 color):img_t {
    if name.len() > 0 && name[0] == 58 { return mark(str.sub(name, 1, name.len()), fit, color) }
    var symbol = symbol_for(name)
    if symbol.len() == 0 { return img_t{} }
    var side = fit > 0.0 ? fit : up(size * OVER_TEXT)
    var out = drawn(side, side, color, fn(ptr<render.frame_t> frame) { put_symbol(frame, symbol, PAD, PAD, side, color) })
    out.width = side
    out.height = side
    return out
}

// A symbol on a rounded tile, `side` points with the tile `extent` of it.
pub fn tile(string name, u32 top, u32 bottom, f32 side, f32 extent):img_t {
    var symbol = symbol_for(name)
    var wide = libc.roundf(side * extent * scale) / scale
    var from = libc.floorf((side - wide) / 2.0 * scale) / scale
    var grid = libc.roundf(wide * 0.6 * scale) / scale
    var inner = from + libc.roundf((wide - grid) / 2.0 * scale) / scale
    var out = drawn(side, side, 0xff000000, fn(ptr<render.frame_t> frame) {
        [render.color_stop_t; 2] stops = [render.color_stop_new(color_of(top), 0.0), render.color_stop_new(color_of(bottom), 1.0)]
        var area = render.rect_new(PAD + from, PAD + from, wide, wide)
        frame.fill_gradient(area, render.corners_all(wide * 0.2237), render.gradient_linear(180.0), &stops[0], 2, frame.bounds)
        put_symbol(frame, symbol, PAD + inner, PAD + inner, grid, 0xffffffff)
    })
    out.width = side
    out.height = side
    return out
}
