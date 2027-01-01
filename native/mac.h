// mac.h: what nacoo asks of macOS, the same for its nax and its Rust version.
//
// Both draw their interface with their own engine and keep their own logic. From here come only the things that belong to the
// system: the glyphs of its text and symbols, the icons of apps and files, the glass behind a window, the pasteboard,
// shortcuts, and running what was chosen.
//
// Strings are UTF-8. A `char *` that is returned is the caller's to free with mac_free, the pixels of a mac_img with mac_room_free.
// Pictures are RGBA, 8 bits each, not premultiplied, at `scale` pixels to a point. Points run from the top left.
#ifndef MAC_H
#define MAC_H
#include <stdint.h>

typedef struct {
    uint8_t *rgba;
    int32_t w, h;      // pixels
    float x, y;        // where the picture's top left goes from the place asked for, in points
    float width;       // of what is drawn, in points: a text's advance rounded up to a pixel, a symbol's own size
    float height;
} mac_img;

void mac_free(void *p);
// Room for `n` bytes of pixels, clear.
void *mac_room(size_t n);
void mac_room_free(void *p);

// --- text -----------------------------------------------------------------------------------------------------------------

enum { MAC_MONO = 1, MAC_ROUNDED = 2, MAC_DIGITS = 4, MAC_MIDDLE = 8, MAC_CENTER = 16, MAC_SERIF = 32, MAC_PLAIN_BREAK = 64,
       MAC_FIXED = 256 /* the user's font for plain text files */ };

// One line of `s` in the system's font, `weight` 100–900, cut with an ellipsis past `max` points (0: never).
// `color` is 0xAARRGGBB. The picture goes to (x, y) of the text's top left; its first baseline is at a whole point.
void mac_text(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float max, uint32_t color, mac_img *out);
// The width mac_text gives without `max`.
float mac_text_width(const char *s, int32_t n, float size, int32_t weight, int32_t flags);
// Where a caret stands before each byte of `s`, n + 1 numbers: bytes inside a character have that of its start.
void mac_text_carets(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float *out);
// Lines broken at `width`, `lines` at most (0: all), `leading` from one baseline to the next.
void mac_paragraph(const char *s, int32_t n, float size, int32_t weight, int32_t flags, float width, int32_t lines, float leading,
                  uint32_t color, mac_img *out);

// --- pictures -------------------------------------------------------------------------------------------------------------

// An SF Symbol of `size` points; rgba is null when there is none of that name. `fit` > 0 puts it into such a square instead, as
// SwiftUI does with one that is resizable. `flags`: 1–3 the system's small, medium, large (0 medium); MAC_LAYERS its lesser parts
// paler, as SwiftUI's hierarchical (what Tinycast's SymbolImage does unless it is monochrome). With `fit`, ":logo" and ":github"
// are the marks in data/pictures.
enum { MAC_LAYERS = 128 };
void mac_symbol(const char *name, float size, int32_t weight, int32_t flags, float fit, uint32_t color, mac_img *out);
// An icon like those of apps: a symbol on a rounded tile, `side` points with the tile `extent` of it.
void mac_tile(const char *symbol, uint32_t top, uint32_t bottom, float side, float extent, mac_img *out);
// The icon of the app or file at `path`, or of a type ("public.folder") if `path` starts with ':'.
void mac_icon(const char *path, float side, mac_img *out);
// The same scaled so that what is painted of it takes .83 of `side`, as the rows of files show it.
void mac_file_icon(const char *path, float side, mac_img *out);
// The picture in a file, scaled down to fit w × h points. ":compact" and ":expanded" are those of the settings' window mode. Of the guide's, in
// the look of now and w × h without their light or shadow: ":mark" is nacoo's in its colors, ":badge" what a feature's symbol stands on,
// ":key" a key without its letters and ":pressed" the same pressed down.
void mac_picture(const char *path, float w, float h, mac_img *out);

// --- windows --------------------------------------------------------------------------------------------------------------

// Next in main after mac_helper: what the system takes long to answer the first time is asked on other threads, while the program
// reads its files. It is about the displays, the graphics driver, and how often a display shows a picture.
void mac_warm(void);
enum { MAC_LAUNCHER = 0, MAC_SETTINGS = 1, MAC_GUIDE = 2 };
// Takes what the system tells from here on. mac_app does it too, but the link a program was opened with is told only once, at the end of the
// launch: where an engine ends that by itself this has to come before.
void mac_listen(void);
// Before the first window: what kind of program this is.
void mac_app(int32_t role);
// 1 when the system (or what mac_look forced) is dark.
// Whether windows come and go with an animation, as the setting `motion` says; they do until this is called.
void mac_motion(int32_t on);
int32_t mac_dark(void);
// A color of the system by its name in AppKit ("controlAccentColor"), as the user has set it, in the look of now: 0xAARRGGBB, 0 when there
// is none. MAC_LOOK tells when they changed.
uint32_t mac_color(const char *name);
void mac_look(int32_t look); // 0 the system's, 1 light, 2 dark

// The engine's window, the only one so far, becomes the launcher's panel: it takes keys without activating the program, floats, and
// has glass and a scrim of the system's rounded rectangle under the engine's picture. `title` is its name for accessibility. 0 when there is
// no window.
int32_t mac_panel(const char *title, float w, float h, float radius);
void mac_panel_show(void);
// Sends the panel to the screen now. For a loop that shows it between two looks for events: AppKit keeps it back until the next one, which
// first starts the input method (8 ms). Shown from inside the system's own loop it goes there by itself.
void mac_flush(void);
// Before a frame: all it changes, the engine's picture, the glass and what is on it, the caret, comes on the screen in one piece. That goes
// there with mac_flush after the frame, or with `later` by itself, as soon as the work in hand is done.
void mac_together(int32_t later);
void mac_panel_hide(int32_t give_back); // give_back: the app used before becomes active again
int32_t mac_panel_visible(void);
void mac_panel_height(float h);
// From a press: the window follows the pointer, with the guides to its places, until it is released; the engine gets the release. 1 when it
// moved. MAC_MOVED tells where to. The guide's window only follows.
int32_t mac_panel_drag(void);
void mac_panel_follow(int32_t on); // 1 it comes on the display the pointer is on (so until this is called), 0 on that of the menu bar
// Where it comes on a display, as MAC_MOVED told: x right of its left edge, y down from its top; `middle`: open, it stands in its middle,
// whatever x and y are. Elsewhere, and where too little of it would be seen, it has its usual place. Null `display` forgets all.
void mac_panel_at(const char *display, float x, float y, int32_t middle);
// Glass over the engine's picture, with a picture of its own on it: the bottom bar's buttons and the menus. MAC_MENU is a window over
// the launcher's, for the shadow; the pointer goes through it to the engine.
enum { MAC_MENU = 2 };
void mac_glass(int32_t slot, int32_t shown, float x, float y, float w, float h, float radius);
// Pixels as the engine's snapshots have them: 0xAARRGGBB premultiplied.
void mac_glass_pixels(int32_t slot, const uint32_t *px, int32_t w, int32_t h);
// Its size and strength while it comes and goes, scaled around (x, y) of the window; 1, 1 at rest. Not for MAC_MENU.
void mac_glass_pop(int32_t slot, float scale, float opacity, float x, float y);
// Where the next letter goes, as the system marks it: 2 points wide, its middle there, on whole pixels or not. A bar of its own over the engine's picture, on MAC_MENU's when the slot is that, blinked by the window server as
// the system's own is, so that nothing here is drawn or woken for it. Told with every frame, after mac_together.
// `since` is when it was last typed at or moved: from another one on it blinks anew, shown at first. Color 0: there is none. While another
// window has the keyboard it does not show. `under`: it dissolves over the 12 points above that, as rows do that pass below a bar; 0: nowhere.
void mac_caret(int32_t slot, float x, float y, float w, float h, uint32_t color, double since, float under);
// The launcher folded to its search field: instead of one sheet of glass, a capsule and right of it `buttons` round ones of 54
// points, 10 apart; `chosen` of them (-1: none) is tinted. Not `shown`: the one sheet again. Goes with mac_panel_height(56).
void mac_compact(int32_t shown, int32_t buttons, int32_t chosen);
// Tells once, with MAC_PICTURE, when the display begins the next picture: for what moves in the panel or the settings.
void mac_next_picture(void);
// While the buttons come out of the capsule, none of them chosen: its width, and of each button the x of its middle and its scale. Neighbors
// nearer than half of `melt` are one drop. Null `buttons`: as they rest, which also has the window's shadow drawn anew. Stays until it is
// called again.
void mac_compact_shape(float wide, const float *buttons, int32_t n, float melt);

// The engine's window titled `title` becomes that of the settings: the system's title bar with its three buttons lies clear over
// the engine's picture, and a sidebar of glass under it, at 8, 8, `sidebar` points wide and as high as the window less 16.
// mac_glass then puts its glass in this window. 0 when there is no such window.
int32_t mac_window(const char *title, float w, float h, float sidebar);
void mac_window_name(const char *title); // what Mission Control and the Dock call it

// The engine's window titled `title` becomes that of the guide a first launch opens with: where the launcher comes, with the system's three
// buttons, and under the engine's picture the light of nacoo's color. 0 when there is no such window. It stays away until the next call.
int32_t mac_guide(const char *title, float w, float h);
// Shows it once its first page is drawn: with `opening`, and unless the system is to move little, out of a dark screen and the mark,
// which then stands `side` high with its middle at (x, y) of the page. How many seconds that takes until the window comes, 0 when it is there.
float mac_guide_open(int32_t opening, float x, float y, float side);
int32_t mac_still(void); // 1 when the system is to move little
// The glass of a slot in a color, 0xAARRGGBB, 0 for none.
void mac_glass_tint(int32_t slot, uint32_t color);

// Windows of their own, over all others, with glass and a scrim like the panel's; what is on them comes with mac_float_pixels.
enum {
    MAC_DIALOG = 0, // in the middle of the screen the pointer is on, takes the keyboard: MAC_PRESS, and MAC_POINT for the pointer
    MAC_NOTE = 1,   // a line of text 48 points over the lower edge
    MAC_LEVEL = 2   // the volume, at 12 % of the screen's height
};
void mac_float(int32_t which, int32_t shown, float w, float h, float radius); // comes and goes with a fade of 0.18 and 0.12 s
void mac_float_pixels(int32_t which, const uint32_t *px, int32_t w, int32_t h);
// The system's field for text of many lines, in the dialog, with its margins inside the box given, in the font for code; null text takes it away. mac_field_text is what stands in it.
void mac_field(const char *text, float x, float y, float w, float h, float size);
char *mac_field_text(void);

// A menu of the system at (x, y) of the window that has the keyboard: `items` one on a line, "-" a rule, `chosen` has the mark.
// Returns when it closes: the line that was chosen or -1.
int32_t mac_popup(const char *items, int32_t chosen, float x, float y);
// The system's window to choose files: 0 one app, 1 folders, 2 any. Their paths, one on a line; empty when it was cancelled.
char *mac_choose(int32_t kind);
// The program's icon in the menu bar with a menu: title, tab, key ("," for ⌘,), tab, link on a line, "-" a rule. What is chosen
// comes as MAC_OPEN with the link. Null takes the icon away.
void mac_menu_bar(const char *items);

// --- words ----------------------------------------------------------------------------------------------------------------

// What is built into the library, not to be freed: 0 the interface's words in each language, 1 the emoji and their names,
// 2 the tables of the calculator.
const char *mac_data(int32_t which, int64_t *n);
void mac_language(const char *name);         // the one the settings ask for, "" or "system" for the system's: dates, sizes, kinds of files and
                                             // the order of names go by it at once, why something failed when the program starts again
char *mac_languages(void);                    // the user's, the preferred first, one on a line
char *mac_fold(const char *s, int32_t n);     // without case, accents and width, for comparing
char *mac_fold_name(const char *s, int32_t n); // the same for the names of files, which keep their width
char *mac_latin(const char *s, int32_t n);    // how it reads in latin letters, folded; empty when it is in them already
int32_t mac_compare(const char *a, int32_t na, const char *b, int32_t nb);       // in the order Finder lists names, 25 before 100
int32_t mac_compare_plain(const char *a, int32_t na, const char *b, int32_t nb); // the same without reading numbers, as entries are listed

// --- events ---------------------------------------------------------------------------------------------------------------

enum {
    MAC_NONE = 0,
    MAC_HOTKEY,   // value: its id
    MAC_CLIP,     // something was copied; text: a letter for what (T text, F files, I image), the app's bundle id, a line end, and it
    MAC_APPS,     // mac_apps has something new
    MAC_RUNNING,  // mac_running has another answer
    MAC_RESIGN,   // the panel lost the keyboard to another window
    MAC_LOOK,     // light or dark, or other colors of the system
    MAC_TOLD,     // text: what the program's other process said with mac_tell
    MAC_OPEN,     // the program was opened again, or with a link: text; value: 1 when the link is from outside (a web page may open it)
    MAC_ACTED,    // an action ended: value 0 well, 1 nothing to do, 2 failed, 3 volume, 4 microphone; text: a line of mac_data's words, then what goes in it
    MAC_KEY,      // while mac_record: value: key code | modifiers << 16; text: its name
    MAC_INDEXED,  // all was read anew for mac_index; value: how many, -1 when that failed
    MAC_READY,    // a picture asked for with mac_thumb is there; text: its path
    MAC_CHANGED,  // the index has something new since it was last held
    MAC_PRESS,    // a key in the dialog; value: 0 Esc, 1 Return, 2 Tab, 3 ⇧Tab, 4 less (← ↓), 5 more (→ ↑)
    MAC_POINT,    // the pointer in the dialog; value: 0 moved, 1 pressed, 2 dragged, 3 released, 4 left; text: x, a space, y
    MAC_UNOPENED, // what mac_open was given did not open; text: its path, tab, the system's words for why
    MAC_MOVED,    // the panel was dragged; value: 0 to a place, 1 back to its usual one (nothing to keep), 2 to the middle; text: the display, x, y
    MAC_PICTURE,  // what mac_next_picture was called for
    // 19 and 20 are the nax version's on Linux.
    MAC_COUNT = 21 // asked for with mac_index_count; value: how many files and folders there are, or while all is read -1 - how many were seen
};
// The next event, 0 when there is none; `text` is for the caller to free, null when there is none.
int32_t mac_next(int32_t *value, char **text);
void mac_tell(const char *what);
void mac_tick(int32_t ms); // wakes the engine's loop once, `ms` from now

// --- apps -----------------------------------------------------------------------------------------------------------------

// Looks for the apps below `folders`, one on a line, and the panes of System Settings, away from the main thread.
// When no folder and no app has changed since the last time it ends after a stat of each. The first time in a process it looks at once whether
// they are as the program found them when it ran before: 1 when so, and mac_apps has them already.
int32_t mac_scan(const char *folders);
// What was found, one on a line, tabs between: a (app) or p (pane), path, name, bundle id, subtitle, other names (0x1f between),
// further words (the same), when it was put there (seconds since 1970), the path of the first with the same bundle id.
char *mac_apps(void);
char *mac_running(void);         // the paths of the apps that run, from the first MAC_RUNNING on
char *mac_target(void);          // the app a paste goes to: name, tab, path; empty when none. While the panel is hidden the one in front
int32_t mac_quits(void);         // how many apps the action "quit-all-apps" would quit
int32_t mac_open(const char *what);  // a file, an app, a folder or a link; MAC_UNOPENED comes later for a file or folder that does not open
void mac_toggle(const char *path);   // an app: opens it, or hides it when it is in front
void mac_reveal(const char *path);
void mac_quit(const char *path, int32_t force);
void mac_restart(const char *path);
int32_t mac_trash(const char *path);
char *mac_why(void);             // the system's words for why the last mac_trash gave 0

// --- files ----------------------------------------------------------------------------------------------------------------

// First thing in main: 1 when this process has done what it was started for, else 0. That is a second launcher with the same files: the first
// is told MAC_OPEN in its place.
int32_t mac_helper(int32_t argc, char **argv);
// Keeps an index of what is below `roots` (one on a line, "~" is home), from now on; `ignores` one on a line: a name, "*.ext", or a path.
// The file `out` has it as it was when all was read, which FileIndexHelper does, a process of its own; MAC_INDEXED tells when. That is
// done when there is no such file or it is of other arguments, and when more happened than can be told one by one. What comes and goes
// after that, also while the program does not run, is kept in memory; MAC_CHANGED tells. Null `roots`: no more, and the file goes.
void mac_index(const char *roots, const char *ignores, int32_t hidden, const char *out);
void mac_index_anew(void); // reads all again
void mac_index_count(void); // MAC_COUNT tells, if there is an index or one is made, or MAC_INDEXED again that there is none
// To search: hold it, take part 0, the file, and part 1, what came since (null: there is none), and let go soon. Little endian:
//   "NKI1", names u32, entries u32, bytes of names u32, bytes of folded names u32, u32 of its own, made f64 (seconds since 1970)
//   name_at u32[names + 1], fold_at u32[names + 1]   where each name begins in the two blocks of text at the end
//   mask u64[names]      a bit for each letter (a–z 0–25), digit (26–35), other ASCII (36 + c % 12), and beyond ASCII (48 + c % 16)
//   name u32[entries], parent u32[entries], mtime u32[entries], flags u8[entries] + 0–3 zeros
//   the names, the folded names, and 8 bytes of its own
// Each name is there once. Entries come after their parents; the parent of a root is itself and its name is its whole path.
// flags: 1 a folder, 2 | 4 how likely it is meant (0 system, 1 elsewhere, 2 the user's own) << 1,
// 8–32 what it is: 0 other, 1 document, 2 image, 3 audio, 4 video, 5 archive, 6 another package, 7 a document that is an image << 3, 128 not to be found: it is gone, or a folder of the file
// that part 1 has once more for what came in it.
void mac_index_hold(void);
const uint8_t *mac_index_part(int32_t part, int64_t *n);
void mac_index_release(void);
// A file's bytes without reading them in; null when there are none or they are only in the cloud. mac_unmap when done.
const uint8_t *mac_map(const char *path, int64_t *n);
void mac_unmap(const uint8_t *p, int64_t n);
// What is known of a file: d (folder), f (file) or - (nothing there), tab, bytes, tab, when made, tab, when changed
// (seconds since 1970), tab, what kind in the user's language, tab, its flags as the index has them, but for how likely it is.
char *mac_facts(const char *path);
// The path as the disk has it; a link in the end of it stays what it is. Empty when nothing is there.
char *mac_real(const char *path);
// The picture Quick Look has of a file, at most w × h points, or with `own` the picture that the file is, one that nacoo wrote; it is
// made away from the main thread. MAC_READY tells when.
void mac_thumb(const char *path, float w, float h, int32_t own);
int32_t mac_thumb_take(const char *path, mac_img *out); // 0: none
void mac_quick_look(const char *path); // the system's preview; null closes it
int32_t mac_quick_looking(void);
void mac_share(const char *path, float x, float y, float w, float h); // the system's menu, right of that place in the panel (Tinycast: 750, 237.5, 0, 0)
void mac_drag_out(const char *paths); // from a press: what is dragged from the panel is these files

// --- the pasteboard -------------------------------------------------------------------------------------------------------

// Tells of what is copied (MAC_CLIP); images go to files in `folder`. `except`: bundle ids to leave alone, one on a line.
void mac_clip_watch(int32_t on, const char *folder, const char *except);
void mac_clip_text(const char *s, int32_t n);
int32_t mac_clip_files(const char *paths);
int32_t mac_clip_image(const char *path);
// ⌘V in the app mac_target names. 0 when the system does not let us; it then asks the user.
int32_t mac_paste(int32_t delay_ms);

// --- keys -----------------------------------------------------------------------------------------------------------------

enum { MAC_CMD = 1, MAC_SHIFT = 2, MAC_OPT = 4, MAC_CTRL = 8 };
int32_t mac_hotkey(int32_t id, int32_t code, int32_t mods); // code < 0 takes it away; 0 when the system has given it to another
char *mac_key_name(int32_t code);
// The next keys go to MAC_KEY and nowhere else; so do modifiers alone as they go down and up, with the key code 0xffff. Until it ends, or
// the process does, the launcher's shortcuts do not answer; MAC_TOLD says "held" when they have stopped.
void mac_record(int32_t on);
int32_t mac_key_taken(int32_t code, int32_t mods); // 0 free, 1 the system or another program has it, 2 Spotlight does; only while the launcher's are held
// What opens Spotlight, code | modifiers << 16, -1 when that is turned off; `set` 1 turns it on, 0 off, -1 only tells.
int32_t mac_spotlight(int32_t set);

// --- the calculator -------------------------------------------------------------------------------------------------------

// How the user's region writes, tabs between: decimal separator, grouping separator (may be empty), digits in the first group, in those left
// of it (0: the same), time zone, first day of the week (1 Sunday), days that its first week of a year has at least.
char *mac_region(void);
// How many seconds the clocks of `zone` are ahead of UTC at `when` (seconds since 1970); INT32_MIN: there is no such zone.
int32_t mac_ahead(const char *zone, double when);
// `when` in `zone`, in the letters of Unicode's date formats. With `fit` they only say what is shown: the order, the signs, and with j whether
// there are 12 or 24 hours, are the region's. `locale` is for tests; null: the user's.
char *mac_moment(double when, const char *zone, const char *letters, int32_t fit, const char *locale);
char *mac_days_away(int32_t days, const char *locale); // "tomorrow", "in 2 days", "2 days ago"

// --- the system -----------------------------------------------------------------------------------------------------------

void mac_action(const char *id, float value); // as in the list of system actions; ends with MAC_ACTED
int32_t mac_volume(float *level);             // 1 muted
int32_t mac_trash_asks(void);                 // whether Finder asks before it empties the trash
int32_t mac_allowed(int32_t what, int32_t ask); // 0 accessibility, 1 all files
int32_t mac_login_item(int32_t set);          // 1 on, 0 off, -1 only tells
// A date as the system writes it: 0 today's as a word and the time to a second, 1 the same to a minute, 2 how long ago,
// 3 as 1 in the middle of a sentence.
char *mac_date(double when, int32_t style);
char *mac_bytes(int64_t n);
char *mac_kind(const char *path);             // what kind of file, in the user's language
char *mac_app_named(const char *bundle);      // name, tab, path of the app with that bundle id; empty when none
char *mac_folder(int32_t which);              // 0 where the program keeps its files, made if it is not there; 1 home

#endif
