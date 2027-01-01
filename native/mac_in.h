// mac_in.h: what the files of the system layer share
#import <AppKit/AppKit.h>
#import "mac.h"

char *mac_give(NSString *s);
NSString *mac_folded(NSString *s); // as mac_fold has it
void mac_post(int32_t kind, int32_t value, NSString *text);
void mac_wake(void);
void mac_listen_again(void); // for when the program is opened again; after finishLaunching, which puts AppKit's own in its place
NSLocale *mac_locale(void); // of the user's region, in the language the settings ask for
void mac_speak(void); // makes the process speak the language of the settings; before the system is asked for a text
int mac_second(void); // 1: a launcher with the same files runs already, and was told to show itself
NSRunningApplication *mac_before(void); // the app used before the panel came
NSImage *mac_mark(const char *name); // "logo", "github"
void mac_pixels(CGImageRef i, mac_img *out);
CGImageRef mac_decoded(const char *path, float w, float h) CF_RETURNS_RETAINED; // the picture in a file, at most w × h points; 0: none
extern BOOL mac_recording; // mac_record is on
extern NSWindow *mac_window_of; // the engine's window
@class CALayer;
NSView *mac_glass_view(NSRect r, CGFloat radius);
CGColorRef mac_scrim(void);
void mac_recolor(void); // after light turned to dark or back
void mac_layer_pixels(CALayer *to, const uint32_t *px, int32_t w, int32_t h); // as the engine's snapshots have them
extern BOOL mac_moves;
void mac_running_known(void); // waits until mac_running has been told for the first time
extern int mac_shown; // how often the panel came
BOOL mac_guide_picture(const char *name, CGFloat w, CGFloat h, mac_img *out); // NO: it is none of the guide's
CGPathRef mac_smooth(CGRect r, CGFloat radius) CF_RETURNS_RETAINED; // the system's rounded rectangle
CGImageRef mac_atmosphere(CGFloat w, CGFloat h) CF_RETURNS_RETAINED; // what lies behind the guide's pages, in the look of now
double mac_opening(NSWindow *w, CGPoint mark, CGFloat side); // shows it after the guide's opening, which lasts as long as is given
void mac_index_open(int open); // the panel came, or went
void mac_follow_motion(NSWindow *w); // the panel, its menu and the dialog: AppKit animates them as document windows
void mac_floats_motion(void);
// What a picture is asked for by, beside its name or text; see early.m.
typedef struct {
    int32_t kind, weight, flags;
    float size, more;
    uint32_t color, other;
} mac_ask;
enum { MAC_ASK_TEXT = 1, MAC_ASK_SYMBOL, MAC_ASK_TILE, MAC_ASK_ICON };
void mac_early_read(void);
void mac_early_start(void);
int mac_early(const mac_ask *a, const char *s, int32_t n, mac_img *out); // the picture was made already
void mac_early_end(void);
// Pictures kept on disk; see kept.m. The icon of an app counts for the app `of` alone (mac_app_as_it_is), and once it came out the
// same twice some time apart, as the first one may be a stand-in; other pictures have 0 there and count at once.
int mac_kept(const mac_ask *a, const char *s, int32_t n, uint64_t of, mac_img *out);
void mac_keep(const mac_ask *a, const char *s, int32_t n, uint64_t of, const mac_img *made);
uint64_t mac_app_as_it_is(const char *path); // 0: no app, or it cannot be told
