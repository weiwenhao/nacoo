#!target linux
mod mac

// linux_symbols.x: the symbols and the tiles with one. Their names are those of SF Symbols; Linux has none of these, so each is drawn as
// the nearest of the engine's icons, which are lines on a grid of 24.
import cpui.src.core
import cpui.src.icons
import cpui.src.render
import libc
import nacoo.src.str

// The icon for a symbol, -1 when there is none.
fn icon_for(string name):int {
    // What is filled or in a shape of its own looks like the rest.
    var s = name
    if str.ends(s, '.fill') { s = str.sub(s, 0, s.len() - 5) }
    if s == 'accessibility' { return icons.ICON_USER }
    if s == 'archivebox' { return icons.ICON_ARCHIVE }
    if s == 'arrow.clockwise' { return icons.ICON_REFRESH }
    if s == 'arrow.counterclockwise' { return icons.ICON_ROTATE_CCW }
    if s == 'arrow.down' { return icons.ICON_ARROW_DOWN }
    if s == 'arrow.right' { return icons.ICON_ARROW_RIGHT }
    if s == 'arrow.right.doc.on.clipboard' { return icons.ICON_CLIPBOARD_CHECK }
    if s == 'arrow.turn.down.right' { return icons.ICON_INDENT }
    if s == 'arrow.up' { return icons.ICON_ARROW_UP }
    if s == 'arrow.up.forward.app' { return icons.ICON_EXTERNAL_LINK }
    if s == 'arrow.up.right' { return icons.ICON_ARROW_UP_RIGHT }
    if s == 'at' { return icons.ICON_AT_SIGN }
    if s == 'backward.end' { return icons.ICON_SKIP_BACK }
    if s == 'bell.slash' { return icons.ICON_BELL_OFF }
    if s == 'bluetooth' { return icons.ICON_BLUETOOTH }
    if s == 'bolt' { return icons.ICON_ZAP }
    if s == 'checkmark' { return icons.ICON_CHECK }
    if s == 'checkmark.circle' { return icons.ICON_SUCCESS }
    if s == 'chevron.backward' || s == 'chevron.left' { return icons.ICON_CHEVRON_LEFT }
    if s == 'chevron.down' { return icons.ICON_CHEVRON_DOWN }
    if s == 'chevron.forward' { return icons.ICON_CHEVRON_RIGHT }
    if s == 'chevron.up' { return icons.ICON_CHEVRON_UP }
    if s == 'chevron.up.chevron.down' { return icons.ICON_CHEVRON_UP_DOWN }
    if s == 'circle.lefthalf.filled' { return icons.ICON_CONTRAST }
    if s == 'display' || s == 'rectangle.inset.filled' { return icons.ICON_MONITOR }
    if s == 'doc' { return icons.ICON_FILE }
    if s == 'doc.badge.exclamationmark' { return icons.ICON_FILE_INFO }
    if s == 'doc.on.clipboard' || s == 'list.clipboard' { return icons.ICON_CLIPBOARD }
    if s == 'doc.on.doc' { return icons.ICON_COPY }
    if s == 'doc.plaintext' || s == 'doc.text' { return icons.ICON_FILE_TEXT }
    if s == 'doc.richtext' { return icons.ICON_FILE_IMAGE }
    if s == 'doc.text.magnifyingglass' { return icons.ICON_FOLDER_OPEN }
    if s == 'eject' { return icons.ICON_UPLOAD_LINE }
    if s == 'exclamationmark' || s == 'exclamationmark.triangle' { return icons.ICON_WARNING }
    if s == 'externaldrive' { return icons.ICON_HARD_DRIVE }
    if s == 'eye' || s == 'eye.circle' { return icons.ICON_EYE }
    if s == 'eye.slash' || s == 'eye.slash.circle' { return icons.ICON_EYE_OFF }
    if s == 'eyedropper' { return icons.ICON_PIPETTE }
    if s == 'face.smiling' || s == 'face.smiling.inverse' { return icons.ICON_SMILE }
    if s == 'film' { return icons.ICON_FILM }
    if s == 'folder' { return icons.ICON_FOLDER }
    if s == 'forward.end' { return icons.ICON_SKIP_FORWARD }
    if s == 'gearshape' { return icons.ICON_GEAR }
    if s == 'info' { return icons.ICON_INFO_LETTER }
    if s == 'info.circle' { return icons.ICON_INFO }
    if s == 'internaldrive' { return icons.ICON_HARD_DRIVE }
    if s == 'link' { return icons.ICON_LINK }
    if s == 'list.bullet' { return icons.ICON_LIST }
    if s == 'list.bullet.rectangle' || s == 'list.dash.header.rectangle' { return icons.ICON_FLOATING_WINDOW }
    if s == 'lock' { return icons.ICON_LOCK }
    if s == 'lock.shield' { return icons.ICON_SHIELD }
    if s == 'macwindow' { return icons.ICON_FLOATING_WINDOW }
    if s == 'macwindow.on.rectangle' { return icons.ICON_WINDOW_RESTORE }
    if s == 'magnifyingglass' { return icons.ICON_SEARCH }
    if s == 'mic' { return icons.ICON_MIC }
    if s == 'mic.slash' { return icons.ICON_MIC_OFF }
    if s == 'minus.circle' { return icons.ICON_MINUS_CIRCLE }
    if s == 'minus.magnifyingglass' { return icons.ICON_ZOOM_OUT }
    if s == 'moon.zzz' { return icons.ICON_MOON }
    if s == 'pencil' { return icons.ICON_EDIT }
    if s == 'photo' { return icons.ICON_IMAGE }
    if s == 'pin' || s == 'pin.slash' { return icons.ICON_PIN }
    if s == 'playpause' { return icons.ICON_PLAY }
    if s == 'plus' { return icons.ICON_PLUS }
    if s == 'plus.forwardslash.minus' { return icons.ICON_PERCENT }
    if s == 'plus.magnifyingglass' { return icons.ICON_ZOOM_IN }
    if s == 'power' { return icons.ICON_POWER }
    if s == 'rectangle.portrait.and.arrow.right' { return icons.ICON_LOG_OUT }
    if s == 'slider.horizontal.3' || s == 'switch.2' { return icons.ICON_SETTINGS }
    if s == 'speaker' || s == 'speaker.minus' || s == 'speaker.wave.1' { return icons.ICON_VOLUME }
    if s == 'speaker.plus' || s == 'speaker.wave.2' || s == 'speaker.wave.3' { return icons.ICON_VOLUME_HIGH }
    if s == 'speaker.slash' { return icons.ICON_VOLUME_OFF }
    if s == 'square.and.arrow.up' { return icons.ICON_SHARE }
    if s == 'square.grid.2x2' { return icons.ICON_MODULES }
    if s == 'squares.leading.rectangle' { return icons.ICON_LAYERS }
    if s == 'star' || s == 'star.slash' { return icons.ICON_STAR }
    if s == 'terminal' { return icons.ICON_TERMINAL }
    if s == 'text.cursor' || s == 'textformat' { return icons.ICON_TYPE }
    if s == 'trash' || s == 'trash.slash' { return icons.ICON_TRASH }
    if s == 'waveform' { return icons.ICON_MUSIC_NOTE }
    if s == 'xmark' { return icons.ICON_CLOSE }
    if s == 'xmark.circle' { return icons.ICON_ERROR }
    return -1
}

pub fn has_symbol(string name):bool { return icon_for(name) >= 0 }

// How wide the grid is for a symbol of one point. SF Symbols are as large as the letters beside them: a round one is 1.2 of the text's size,
// and the engine's has 20 of its 24. The arrows of buttons fill little of the grid.
fn grid_of(string name):f32 {
    if str.starts(name, 'chevron.') { return 1.75 }
    if name == 'checkmark' || name == 'plus' || name == 'info' { return 1.5 }
    return 1.4
}

fn stroke_icon(ptr<render.frame_t> frame, int icon, render.rect_t at, f32 weight, u32 color) {
    var shapes = core.ui_icon_shapes_t{}
    core.ui_icon_shapes_of(icon, at, scale, &shapes)
    if shapes.len > 0 { frame.stroke(&shapes.items[0], shapes.len, shapes.width * weight, color_of(color), frame.bounds) }
}

// As thick as the letters of that weight.
fn thickness(int weight):f32 {
    if weight <= 400 { return 0.8 }
    if weight <= 500 { return 0.9 }
    return 1.05
}

pub fn symbol(string name, f32 size, int weight, int flags, f32 fit, u32 color):img_t {
    if name.len() > 0 && name[0] == 58 { return mark(str.sub(name, 1, name.len()), fit, color) }
    var icon = icon_for(name)
    if icon < 0 { return img_t{} }
    var side = up(size * grid_of(name))
    if fit > 0.0 { side = fit }
    var out = drawn(side, side, color, fn(ptr<render.frame_t> frame) { stroke_icon(frame, icon, render.rect_new(PAD, PAD, side, side), thickness(weight), color) })
    out.width = side
    out.height = side
    return out
}

// A symbol on a rounded tile, `side` points with the tile `extent` of it.
pub fn tile(string name, u32 top, u32 bottom, f32 side, f32 extent):img_t {
    var icon = icon_for(name)
    var wide = libc.roundf(side * extent * scale) / scale
    var from = libc.floorf((side - wide) / 2.0 * scale) / scale
    var grid = libc.roundf(wide * 0.66 * scale) / scale
    var inner = from + libc.roundf((wide - grid) / 2.0 * scale) / scale
    var out = drawn(side, side, 0xff000000, fn(ptr<render.frame_t> frame) {
        [render.color_stop_t; 2] stops = [render.color_stop_new(color_of(top), 0.0), render.color_stop_new(color_of(bottom), 1.0)]
        var area = render.rect_new(PAD + from, PAD + from, wide, wide)
        frame.fill_gradient(area, render.corners_all(wide * 0.2237), render.gradient_linear(180.0), &stops[0], 2, frame.bounds)
        if icon >= 0 { stroke_icon(frame, icon, render.rect_new(PAD + inner, PAD + inner, grid, grid), 0.95, 0xffffffff) }
    })
    out.width = side
    out.height = side
    return out
}
