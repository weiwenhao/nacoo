// nk.h: what nacoo asks of macOS, the same for its nax and its Rust version.
//
// Both draw their interface with their own engine and keep their own logic. From here come only the things that belong to the
// system: the glyphs of its text and symbols, the icons of apps and files, the glass behind a window, the pasteboard,
// shortcuts, and running what was chosen.
//
// Strings are UTF-8. A `char *` that is returned is the caller's to free with nk_free, the pixels of an nk_img with nk_room_free.
// Pictures are RGBA, 8 bits each, not premultiplied, at `scale` pixels to a point. Points run from the top left.
#ifndef NK_H
#define NK_H
#include <stdint.h>

typedef struct {
    uint8_t *rgba;
    int32_t w, h;      // pixels
    float x, y;        // where the picture's top left goes from the place asked for, in points
    float width;       // of what is drawn, in points: a text's advance rounded up to a pixel, a symbol's own size
    float height;
} nk_img;

void nk_free(void *p);
// Room for `n` bytes of pixels, clear. What takes more than a page goes back to the system as soon as it is free: of what `free`
// gets, macOS 26 leaves the pages with the program.
void *nk_room(size_t n);
void nk_room_free(void *p);

// --- text -----------------------------------------------------------------------------------------------------------------

enum { NK_MONO = 1, NK_ROUNDED = 2, NK_DIGITS = 4, NK_MIDDLE = 8, NK_CENTER = 16, NK_SERIF = 32, NK_PLAIN_BREAK = 64,
       NK_FIXED = 256 /* the user's font for plain text files */ };

// One line of `s` in the system's font, `weight` 100–900, cut with an ellipsis past `max` points (0: never).
// `color` is 0xAARRGGBB. The picture goes to (x, y) of the text's top left; its first baseline is at a whole point.
void nk_text(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float max, uint32_t color, nk_img *out);
// The width nk_text gives without `max`.
float nk_text_width(const char *s, int32_t n, float size, int32_t weight, int32_t flags);
// Where a caret stands before each byte of `s`, n + 1 numbers: bytes inside a character have that of its start.
void nk_text_carets(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float *out);
// Lines broken at `width`, `lines` at most (0: all), `leading` from one baseline to the next.
void nk_paragraph(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float width, int32_t lines, float leading,
                  uint32_t color, nk_img *out);

// --- pictures -------------------------------------------------------------------------------------------------------------

// An SF Symbol of `size` points; rgba is null when there is none of that name. `fit` > 0 puts it into such a square instead, as
// SwiftUI does with one that is resizable. `flags`: 1–3 the system's small, medium, large (0 medium); NK_LAYERS its lesser parts
// paler, as SwiftUI's hierarchical (what Tinycast's SymbolImage does unless it is monochrome). With `fit`, ":logo" and ":github"
// are the marks in data/pictures.
enum { NK_LAYERS = 128 };
void nk_symbol(const char *name, float size, int32_t weight, int32_t flags, float fit, uint32_t color, nk_img *out);
// An icon like those of apps: a symbol on a rounded tile, `side` points with the tile `extent` of it.
void nk_tile(const char *symbol, uint32_t top, uint32_t bottom, float side, float extent, nk_img *out);
// The icon of the app or file at `path`, or of a type ("public.folder") if `path` starts with ':'.
void nk_icon(const char *path, float side, nk_img *out);
// The same scaled so that what is painted of it takes .83 of `side`, as the rows of files show it.
void nk_file_icon(const char *path, float side, nk_img *out);
// The picture in a file, scaled down to fit w × h points. ":compact" and ":expanded" are those of the settings' window mode.
void nk_picture(const char *path, float w, float h, nk_img *out);

// --- windows --------------------------------------------------------------------------------------------------------------

enum { NK_LAUNCHER = 0, NK_SETTINGS = 1 };
// Before the first window: what kind of program this is.
void nk_app(int32_t role);
// 1 when the system (or what nk_look forced) is dark.
// Whether windows come and go with an animation, as the setting `motion` says; they do until this is called.
void nk_motion(int32_t on);
int32_t nk_dark(void);
// A color of the system by its name in AppKit ("controlAccentColor"), as the user has set it, in the look of now: 0xAARRGGBB, 0 when there
// is none. NK_LOOK tells when they changed.
uint32_t nk_color(const char *name);
void nk_look(int32_t look); // 0 the system's, 1 light, 2 dark

// The engine's window titled `title` becomes the launcher's panel: it takes keys without activating the program, floats, and
// has glass and a scrim of the system's rounded rectangle under the engine's picture. 0 when there is no such window.
int32_t nk_panel(const char *title, float w, float h, float radius);
void nk_panel_show(void);
// Sends the panel to the screen now. For a loop that shows it between two looks for events: AppKit keeps it back until the next one, which
// first starts the input method (8 ms). Shown from inside the system's own loop it goes there by itself.
void nk_flush(void);
// Before a frame: all it changes, the engine's picture, the glass and what is on it, the caret, comes on the screen in one piece. That goes
// there with nk_flush after the frame, or with `later` by itself, as soon as the work in hand is done.
void nk_together(int32_t later);
void nk_panel_hide(int32_t give_back); // give_back: the app used before becomes active again
int32_t nk_panel_visible(void);
void nk_panel_height(float h);
// From a press: the window follows the pointer, with the guides to its places, until it is released; the engine gets the release. 1 when it
// moved. NK_MOVED tells where to.
int32_t nk_panel_drag(void);
void nk_panel_follow(int32_t on); // 1 it comes on the display the pointer is on (so until this is called), 0 on that of the menu bar
// Where it comes on a display, as NK_MOVED told: x right of its left edge, y down from its top; `middle`: open, it stands in its middle,
// whatever x and y are. Elsewhere, and where too little of it would be seen, it has its usual place. Null `display` forgets all.
void nk_panel_at(const char *display, float x, float y, int32_t middle);
// Glass over the engine's picture, with a picture of its own on it: the bottom bar's buttons and the menus. NK_MENU is a window over
// the launcher's, for the shadow; the pointer goes through it to the engine.
enum { NK_MENU = 2 };
void nk_glass(int32_t slot, int32_t shown, float x, float y, float w, float h, float radius);
// Pixels as the engine's snapshots have them: 0xAARRGGBB premultiplied.
void nk_glass_pixels(int32_t slot, const uint32_t *px, int32_t w, int32_t h);
// Its size and strength while it comes and goes, scaled around (x, y) of the window; 1, 1 at rest. Not for NK_MENU.
void nk_glass_pop(int32_t slot, float scale, float opacity, float x, float y);
// Where the next letter goes, as the system marks it: 2 points wide, its middle there, on whole pixels or not. A bar of its own over the engine's picture, on NK_MENU's when the slot is that, blinked by the window server as
// the system's own is, so that nothing here is drawn or woken for it. Told with every frame, after nk_together.
// `since` is when it was last typed at or moved: from another one on it blinks anew, shown at first. Color 0: there is none. While another
// window has the keyboard it does not show. `under`: it dissolves over the 12 points above that, as rows do that pass below a bar; 0: nowhere.
void nk_caret(int32_t slot, float x, float y, float w, float h, uint32_t color, double since, float under);
// The launcher folded to its search field: instead of one sheet of glass, a capsule and right of it `buttons` round ones of 54
// points, 10 apart; `chosen` of them (-1: none) is tinted. Not `shown`: the one sheet again. Goes with nk_panel_height(56).
void nk_compact(int32_t shown, int32_t buttons, int32_t chosen);
// Tells once, with NK_PICTURE, when the display begins the next picture: for what moves in the panel or the settings.
void nk_next_picture(void);
// While the buttons come out of the capsule, none of them chosen: its width, and of each button the x of its middle and its scale. Neighbors
// nearer than half of `melt` are one drop. Null `buttons`: as they rest, which also has the window's shadow drawn anew. Stays until it is
// called again.
void nk_compact_shape(float wide, const float *buttons, int32_t n, float melt);

// The engine's window titled `title` becomes that of the settings: the system's title bar with its three buttons lies clear over
// the engine's picture, and a sidebar of glass under it, at 8, 8, `sidebar` points wide and as high as the window less 16.
// nk_glass then puts its glass in this window. 0 when there is no such window.
int32_t nk_window(const char *title, float w, float h, float sidebar);
void nk_window_name(const char *title); // what Mission Control and the Dock call it

// Windows of their own, over all others, with glass and a scrim like the panel's; what is on them comes with nk_float_pixels.
enum {
    NK_DIALOG = 0, // in the middle of the screen the pointer is on, takes the keyboard: NK_PRESS, and NK_POINT for the pointer
    NK_NOTE = 1,   // a line of text 48 points over the lower edge
    NK_LEVEL = 2   // the volume, at 12 % of the screen's height
};
void nk_float(int32_t which, int32_t shown, float w, float h, float radius); // comes and goes with a fade of 0.18 and 0.12 s
void nk_float_pixels(int32_t which, const uint32_t *px, int32_t w, int32_t h);
// The system's field for text of many lines, in the dialog, with its margins inside the box given, in the font for code; null text takes it away. nk_field_text is what stands in it.
void nk_field(const char *text, float x, float y, float w, float h, float size);
char *nk_field_text(void);

// A menu of the system at (x, y) of the window that has the keyboard: `items` one on a line, "-" a rule, `chosen` has the mark.
// Returns when it closes: the line that was chosen or -1.
int32_t nk_popup(const char *items, int32_t chosen, float x, float y);
// The system's window to choose files: 0 one app, 1 folders, 2 any. Their paths, one on a line; empty when it was cancelled.
char *nk_choose(int32_t kind);
// The program's icon in the menu bar with a menu: title, tab, key ("," for ⌘,), tab, link on a line, "-" a rule. What is chosen
// comes as NK_OPEN with the link. Null takes the icon away.
void nk_menu_bar(const char *items);

// --- words ----------------------------------------------------------------------------------------------------------------

// What is built into the library, not to be freed: 0 the interface's words in each language, 1 the emoji and their names.
const char *nk_data(int32_t which, int64_t *n);
char *nk_languages(void);                    // the user's, the preferred first, one on a line
char *nk_fold(const char *s, int32_t n);     // without case, accents and width, for comparing
char *nk_latin(const char *s, int32_t n);    // how it reads in latin letters, folded; empty when it is in them already
int32_t nk_compare(const char *a, int32_t na, const char *b, int32_t nb);       // in the order Finder lists names, 25 before 100
int32_t nk_compare_plain(const char *a, int32_t na, const char *b, int32_t nb); // the same without reading numbers, as entries are listed

// --- events ---------------------------------------------------------------------------------------------------------------

enum {
    NK_NONE = 0,
    NK_HOTKEY,   // value: its id
    NK_CLIP,     // something was copied; text: a letter for what (T text, F files, I image), the app's bundle id, a line end, and it
    NK_APPS,     // nk_apps has something new
    NK_RUNNING,  // nk_running has another answer
    NK_RESIGN,   // the panel lost the keyboard to another window
    NK_LOOK,     // light or dark, or other colors of the system
    NK_TOLD,     // text: what the program's other process said with nk_tell
    NK_OPEN,     // the program was opened again, or with a link: text; value: 1 when the link is from outside (a web page may open it)
    NK_ACTED,    // an action ended: value 0 well, 1 nothing to do, 2 failed, 3 volume, 4 microphone; text: a line of nk_data's words, then what goes in it
    NK_KEY,      // while nk_record: value: key code | modifiers << 16; text: its name
    NK_INDEXED,  // nk_walk ended; value: how many
    NK_READY,    // a picture asked for with nk_thumb is there; text: its path
    NK_CHANGED,  // files changed below the folders of nk_watch
    NK_PRESS,    // a key in the dialog; value: 0 Esc, 1 Return, 2 Tab, 3 ⇧Tab, 4 less (← ↓), 5 more (→ ↑)
    NK_POINT,    // the pointer in the dialog; value: 0 moved, 1 pressed, 2 dragged, 3 released, 4 left; text: x, a space, y
    NK_UNOPENED, // what nk_open was given did not open; text: its path, tab, the system's words for why
    NK_MOVED,    // the panel was dragged; value: 0 to a place, 1 back to its usual one (nothing to keep), 2 to the middle; text: the display, x, y
    NK_PICTURE   // what nk_next_picture was called for
};
// The next event, 0 when there is none; `text` is for the caller to free, null when there is none.
int32_t nk_next(int32_t *value, char **text);
void nk_tell(const char *what);
void nk_tick(int32_t ms); // wakes the engine's loop once, `ms` from now

// --- apps -----------------------------------------------------------------------------------------------------------------

// Looks for the apps below `folders`, one on a line, and the panes of System Settings, away from the main thread.
// When no folder and no app has changed since the last time it ends after a stat of each.
void nk_scan(const char *folders);
// What was found, one on a line, tabs between: a (app) or p (pane), path, name, bundle id, subtitle, other names (0x1f between),
// further words (the same), when it was put there (seconds since 1970), the path of the first with the same bundle id.
char *nk_apps(void);
char *nk_running(void);         // the paths of the apps that run, from the first NK_RUNNING on
char *nk_target(void);          // the app a paste goes to: name, tab, path; empty when none. While the panel is hidden the one in front
int32_t nk_quits(void);         // how many apps the action "quit-all-apps" would quit
int32_t nk_open(const char *what);  // a file, an app, a folder or a link; NK_UNOPENED comes later for a file or folder that does not open
void nk_toggle(const char *path);   // an app: opens it, or hides it when it is in front
void nk_reveal(const char *path);
void nk_quit(const char *path, int32_t force);
void nk_restart(const char *path);
int32_t nk_trash(const char *path);
char *nk_why(void);             // the system's words for why the last nk_trash gave 0

// --- files ----------------------------------------------------------------------------------------------------------------

// First thing in main: does the work and returns 1 when this process was started by nk_walk to read the disk, else 0.
int32_t nk_helper(int32_t argc, char **argv);
// Has another process list what is below `roots` (one on a line, "~" is home) in the file `out`; NK_INDEXED tells when it is
// there, value -1 when it failed. `ignores` one on a line: a name, "*.ext", or a path. The file, little endian:
//   "NKI1", names u32, entries u32, bytes of names u32, bytes of folded names u32, u32 of nk_walk's own, made f64 (seconds since 1970)
//   name_at u32[names + 1], fold_at u32[names + 1]   where each name begins in the two blocks of text at the end
//   mask u64[names]      a bit for each letter (a–z 0–25), digit (26–35), other ASCII (36 + c % 12), and beyond ASCII (48 + c % 16)
//   name u32[entries], parent u32[entries], mtime u32[entries], flags u8[entries] + 0–3 zeros
//   the names, the folded names, and something of nk_walk's own
// Each name is there once. Entries come after their parents; the parent of a root is itself and its name is its whole path.
// flags: 1 a folder (a package is a file), 2 | 4 how likely it is meant (0 system, 1 elsewhere, 2 the user's own) << 1,
// 8–64 what it is: 0 other, 1 document, 2 image, 3 audio, 4 video, 5 archive << 3.
void nk_walk(const char *roots, const char *ignores, int32_t hidden, const char *out);
// Later nk_walk with the same arguments reads only the folders that changed, if nk_watch saw it all.
// NK_CHANGED after files came or went where nk_walk looked; one is told until the next nk_walk. Nothing needs to be done until someone
// wants to search: then call nk_walk. Changes from before this start are told too. Null `roots`: no more.
void nk_watch(const char *roots, const char *ignores, int32_t hidden, const char *out);
// A file's bytes without reading them in; null when there is none. nk_unmap when done.
const uint8_t *nk_map(const char *path, int64_t *n);
void nk_unmap(const uint8_t *p, int64_t n);
// What is known of a file: d (folder), f (file), p (package) or - (nothing there), tab, bytes, tab, when made, tab, when changed
// (seconds since 1970), tab, what kind in the user's language.
char *nk_facts(const char *path);
// The picture Quick Look has of a file, at most w × h points, or with `own` the picture that the file is, one that nacoo wrote; it is
// made away from the main thread. NK_READY tells when.
void nk_thumb(const char *path, float w, float h, int32_t own);
int32_t nk_thumb_take(const char *path, nk_img *out); // 0: none
void nk_quick_look(const char *path); // the system's preview; null closes it
int32_t nk_quick_looking(void);
void nk_share(const char *path, float x, float y, float w, float h); // the system's menu, right of that place in the panel (Tinycast: 750, 237.5, 0, 0)
void nk_drag_out(const char *paths); // from a press: what is dragged from the panel is these files

// --- the pasteboard -------------------------------------------------------------------------------------------------------

// Tells of what is copied (NK_CLIP); images go to files in `folder`. `except`: bundle ids to leave alone, one on a line.
void nk_clip_watch(int32_t on, const char *folder, const char *except);
void nk_clip_text(const char *s, int32_t n);
int32_t nk_clip_files(const char *paths);
int32_t nk_clip_image(const char *path);
// ⌘V in the app nk_target names. 0 when the system does not let us; it then asks the user.
int32_t nk_paste(int32_t delay_ms);

// --- keys -----------------------------------------------------------------------------------------------------------------

enum { NK_CMD = 1, NK_SHIFT = 2, NK_OPT = 4, NK_CTRL = 8 };
int32_t nk_hotkey(int32_t id, int32_t code, int32_t mods); // code < 0 takes it away; 0 when the system has given it to another
char *nk_key_name(int32_t code);
// The next keys go to NK_KEY and nowhere else; so do modifiers alone as they go down and up, with the key code 0xffff.
void nk_record(int32_t on);

// --- the system -----------------------------------------------------------------------------------------------------------

void nk_action(const char *id, float value); // as in the list of system actions; ends with NK_ACTED
int32_t nk_volume(float *level);             // 1 muted
int32_t nk_trash_asks(void);                 // whether Finder asks before it empties the trash
int32_t nk_allowed(int32_t what, int32_t ask); // 0 accessibility, 1 all files
int32_t nk_login_item(int32_t set);          // 1 on, 0 off, -1 only tells
// A date as the system writes it: 0 today's as a word and the time to a second, 1 the same to a minute, 2 how long ago.
char *nk_date(double when, int32_t style);
char *nk_bytes(int64_t n);
char *nk_kind(const char *path);             // what kind of file, in the user's language
char *nk_app_named(const char *bundle);      // name, tab, path of the app with that bundle id; empty when none
char *nk_folder(int32_t which);              // 0 where the program keeps its files, made if it is not there; 1 home

#endif
