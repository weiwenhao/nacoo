// nk_in.h: what the files of the system layer share
#import <AppKit/AppKit.h>
#import "nk.h"

char *nk_give(NSString *s);
void nk_post(int32_t kind, int32_t value, NSString *text);
void nk_wake(void);
void nk_listen(void);
NSRunningApplication *nk_before(void); // the app used before the panel came
NSImage *nk_mark(const char *name); // "logo", "github"
void nk_pixels(CGImageRef i, nk_img *out);
CGImageRef nk_decoded(const char *path, float w, float h) CF_RETURNS_RETAINED; // the picture in a file, at most w × h points; 0: none
extern BOOL nk_recording; // nk_record is on
extern NSWindow *nk_window_of; // the engine's window
@class CALayer;
NSView *nk_glass_view(NSRect r, CGFloat radius);
CGColorRef nk_scrim(void);
void nk_recolor(void); // after light turned to dark or back
void nk_layer_pixels(CALayer *to, const uint32_t *px, int32_t w, int32_t h); // as the engine's snapshots have them
extern BOOL nk_moves;
extern int nk_shown; // how often the panel came
void nk_follow_motion(NSWindow *w); // the panel, its menu and the dialog: AppKit animates them as document windows
void nk_floats_motion(void);
// What a picture is asked for by, beside its name or text; see early.m.
typedef struct {
    int32_t kind, weight, flags;
    float size, more;
    uint32_t color, other;
} nk_ask;
enum { NK_ASK_TEXT = 1, NK_ASK_SYMBOL, NK_ASK_TILE, NK_ASK_ICON };
void nk_early_read(void);
void nk_early_start(void);
int nk_early(const nk_ask *a, const char *s, int32_t n, nk_img *out); // the picture was made already
void nk_early_end(void);
// Pictures kept on disk; see kept.m. The icon of an app counts for the app `of` alone (nk_app_as_it_is), and once it came out the
// same twice some time apart, as the first one may be a stand-in; other pictures have 0 there and count at once.
int nk_kept(const nk_ask *a, const char *s, int32_t n, uint64_t of, nk_img *out);
void nk_keep(const nk_ask *a, const char *s, int32_t n, uint64_t of, const nk_img *made);
uint64_t nk_app_as_it_is(const char *path); // 0: no app, or it cannot be told
