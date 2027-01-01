// files.m: the list of all files, kept right while the program runs, and what the system knows of one file
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <Quartz/Quartz.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <os/lock.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#import "index.h"
#import "mac.h"
#import "mac_in.h"

int32_t mac_helper(int32_t argc, char **argv) {
    if ((argc < 2 || (strcmp(argv[1], "--settings") && strcmp(argv[1], "--welcome"))) && mac_second()) return 1;
    mac_speak();
    return 0;
}

static void *mapped(const char *path, int how, int64_t *n) {
    *n = 0;
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    struct stat st;
    if (fd < 0) return 0;
    // To read what is only in the cloud would wait for it.
    void *m = fstat(fd, &st) || !S_ISREG(st.st_mode) || !st.st_size || st.st_flags & SF_DATALESS ? MAP_FAILED : mmap(0, st.st_size, how, MAP_PRIVATE, fd, 0);
    close(fd);
    if (m == MAP_FAILED) return 0;
    *n = st.st_size;
    return m;
}

const uint8_t *mac_map(const char *path, int64_t *n) { return mapped(path, PROT_READ, n); }

void mac_unmap(const uint8_t *p, int64_t n) {
    if (p) munmap((void *)p, n);
}

// --- the index ------------------------------------------------------------------------------------------------------------

// What is searched. Only the queue changes it, and then holds the lock.
static os_unfair_lock g_lock = OS_UNFAIR_LOCK_INIT;
static part_t g_file, g_came;
static uint32_t g_away; // how many of the file went
static int g_told; // the program knows that something is new and has not looked since

void mac_index_hold(void) {
    os_unfair_lock_lock(&g_lock);
    g_told = 0;
}

const uint8_t *mac_index_part(int32_t part, int64_t *n) {
    const part_t *x = part ? &g_came : &g_file;
    *n = x->n;
    return x->at;
}

void mac_index_release(void) { os_unfair_lock_unlock(&g_lock); }

static void put(part_t file, const news_t *news) {
    os_unfair_lock_lock(&g_lock);
    part_t before = g_file, came = g_came;
    g_file = file;
    g_came = news->came;
    if (before.at != file.at) g_away = 0;
    for (uint32_t i = 0; i < news->count; i++)
        for (uint32_t k = news->gone[i].from; k < news->gone[i].to; k++) {
            g_away += !(file.flags[k] & INDEX_AWAY);
            file.flags[k] |= INDEX_AWAY; // our own copy of the page
        }
    int told = g_told;
    g_told = 1;
    os_unfair_lock_unlock(&g_lock);
    free(news->gone);
    free(came.at);
    if (before.at != file.at) mac_unmap(before.at, before.n);
    if (!told) mac_post(MAC_CHANGED, 0, nil);
}

static dispatch_queue_t files_queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("nacoo.files", dispatch_queue_attr_make_with_qos_class(0, QOS_CLASS_UTILITY, 0)); });
    return q;
}

// All of these belong to the queue.
static NSString *g_roots, *g_ignores, *g_out;
static rules_t g_rules;
static NSTask *g_task;
static NSPipe *g_seen; // it tells there how much it has seen, each time as four bytes
static uint32_t g_seen_now;
static FSEventStreamRef g_stream;
static NSMutableDictionary<NSString *, NSNumber *> *g_folders; // with news: 1 when all that is in it is to be read
static int g_history; // what happened before the stream began is being told
static int g_open; // the launcher is, so what is found should be right: else the folders wait until it comes
static int g_failed; // the disk could not be read: nothing is done until a root is another

static void unwatch(void) {
    if (g_stream) {
        FSEventStreamStop(g_stream);
        FSEventStreamInvalidate(g_stream);
        FSEventStreamRelease(g_stream);
    }
    g_stream = 0;
    g_folders = nil;
}

static void build(void);

// Reads the folders with news.
static void take(void) {
    int count = 0;
    if (g_history || !g_folders.count) return;
    char **folders = malloc(sizeof *folders * g_folders.count);
    uint8_t *deep = malloc(g_folders.count);
    for (NSString *path in g_folders) {
        deep[count] = g_folders[path].intValue;
        folders[count++] = strdup(path.UTF8String);
    }
    [g_folders removeAllObjects];
    news_t news;
    int some = index_news(&g_rules, &g_file, &g_came, folders, deep, count, &news);
    while (count--) free(folders[count]);
    free(folders);
    free(deep);
    if (some > 0) put(g_file, &news);
    if (some < 0) dispatch_async(files_queue(), ^{ build(); });
}

void mac_index_open(int open) {
    dispatch_async(files_queue(), ^{
        g_open = open;
        if (open) take();
    });
}

void mac_index_count(void) {
    dispatch_async(files_queue(), ^{
        if (g_task) {
            uint32_t told[256];
            for (ssize_t n; (n = read(g_seen.fileHandleForReading.fileDescriptor, told, sizeof told)) >= 4;) g_seen_now = told[n / 4 - 1];
            mac_post(MAC_COUNT, -1 - (int)g_seen_now, nil);
            return;
        }
        if (g_failed) {
            mac_post(MAC_INDEXED, -1, nil);
            return;
        }
        take();
        if (g_task || !g_file.at) return;
        uint32_t n = g_file.head->entries - g_file.roots - g_away;
        for (uint32_t i = 0; g_came.at && i < g_came.head->entries; i++) n += !(g_came.flags[i] & INDEX_AWAY);
        mac_post(MAC_COUNT, (int)n, nil);
    });
}

static void changed(ConstFSEventStreamRef s, void *x, size_t n, void *paths, const FSEventStreamEventFlags *flags, const FSEventStreamEventId *ids) {
    enum { FOLDERS = 4000 };
    int all = 0;
    for (size_t i = 0; i < n; i++) {
        if (flags[i] & kFSEventStreamEventFlagHistoryDone) { g_history = 0; continue; }
        if (flags[i] & (kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagEventIdsWrapped)) all = 1;
        if (all || g_failed) continue;
        NSString *path = @(((char **)paths)[i]);
        if (path.length > 1 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
        int wants = path ? index_wants(&g_rules, path.UTF8String) : 0, deep = (flags[i] & kFSEventStreamEventFlagMustScanSubDirs) != 0;
        if (deep && wants == 2) all = 1;
        else if (wants) g_folders[path] = @(deep || g_folders[path].intValue);
    }
    int many = g_folders.count > FOLDERS;
    if (all || (many && g_history)) { // with so many since the file was made each start would read them: a new file is better
        [g_folders removeAllObjects];
        dispatch_async(files_queue(), ^{ build(); });
    } else if (g_open || many) take();
}

static void watch(uint64_t since) {
    unwatch();
    g_folders = [NSMutableDictionary dictionary];
    g_history = since != kFSEventStreamEventIdSinceNow;
    NSMutableArray *paths = [NSMutableArray array];
    for (int i = 0; i < g_rules.root_count; i++) [paths addObject:@(g_rules.roots[i])];
    g_stream = FSEventStreamCreate(0, changed, 0, (__bridge CFArrayRef)paths, since, 1, kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer);
    if (!g_stream) return;
    FSEventStreamSetDispatchQueue(g_stream, files_queue());
    FSEventStreamStart(g_stream);
}

// Takes the file as it is on disk; 0 when it is not made as the settings say now. What happened since it was made is told by the stream.
static int begin(void) {
    int64_t n;
    uint8_t *m = mapped(g_out.fileSystemRepresentation, PROT_READ | PROT_WRITE, &n);
    part_t file = index_part(m, n);
    if (!file.at || file.head->own != g_rules.hash) {
        mac_unmap(m, n);
        return 0;
    }
    put(file, &(news_t){0});
    watch(index_event(&file));
    return 1;
}

// Nothing is found any more, and no list of files is left behind.
static void drop(void) {
    unlink(g_out.fileSystemRepresentation);
    unlink([g_out stringByAppendingString:@".part"].fileSystemRepresentation);
    if (g_file.at) put((part_t){0}, &(news_t){0});
}

// `status`: how FileIndexHelper ended.
static void built(int status) {
    if (status == INDEX_NO_ROOTS) drop();
    g_failed = status || !begin();
    if (g_failed && g_file.at) watch(kFSEventStreamEventIdSinceNow);
    mac_post(MAC_INDEXED, g_failed ? -1 : (int)g_file.head->entries, nil);
}

// Has the disk read by FileIndexHelper. Until it is through, what there was is searched.
static void build(void) {
    if (g_task || !g_out) return;
    unwatch();
    NSTask *t = [NSTask new];
    t.executableURL = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/FileIndexHelper"];
    t.arguments = @[ g_out, g_rules.hidden ? @"1" : @"0", g_roots, g_ignores ];
    t.qualityOfService = NSQualityOfServiceUtility;
    t.standardOutput = g_seen = [NSPipe pipe];
    fcntl(g_seen.fileHandleForReading.fileDescriptor, F_SETFL, O_NONBLOCK);
    g_seen_now = 0;
    t.terminationHandler = ^(NSTask *done) {
        dispatch_async(files_queue(), ^{
            if (g_task != done) return;
            g_task = nil;
            g_seen = nil;
            built(done.terminationStatus);
        });
    };
    g_task = t;
    if ([t launchAndReturnError:nil]) return;
    g_task = nil;
    g_seen = nil;
    built(-1);
}

static void stop(void) {
    unwatch();
    NSTask *t = g_task;
    g_task = nil;
    g_seen = nil;
    if (!t) return;
    [t terminate];
    [t waitUntilExit];
}

static int same_roots(const rules_t *a, const rules_t *b) {
    int same = a->root_count == b->root_count;
    for (int i = 0; same && i < a->root_count; i++) same = !strcmp(a->roots[i], b->roots[i]);
    return same;
}

void mac_index(const char *roots, const char *ignores, int32_t hidden, const char *out) {
    NSString *r = roots ? @(roots) : nil, *i = @(ignores ?: ""), *o = @(out);
    dispatch_async(files_queue(), ^{
        stop();
        g_out = o;
        g_failed = 0;
        if (!r) {
            drop();
            g_out = nil;
            return;
        }
        rules_t rules = index_rules(r.UTF8String, i.UTF8String, hidden);
        // Until all is read again there is what was, unless that is of other folders.
        int same = same_roots(&g_rules, &rules);
        g_rules = rules;
        g_roots = r;
        g_ignores = i;
        if (begin()) return;
        if (!same && g_file.at) put((part_t){0}, &(news_t){0});
        build();
    });
}

void mac_index_anew(void) {
    dispatch_async(files_queue(), ^{
        if (!g_out) return;
        stop();
        unlink(g_out.fileSystemRepresentation);
        build();
    });
}

// --- one file -------------------------------------------------------------------------------------------------------------

char *mac_facts(const char *path) {
    @autoreleasepool {
        NSURL *u = [NSURL fileURLWithPath:@(path)];
        NSDictionary *v = [u resourceValuesForKeys:@[ NSURLIsDirectoryKey, NSURLFileSizeKey, NSURLCreationDateKey, NSURLContentModificationDateKey,
            NSURLLocalizedTypeDescriptionKey ] error:nil];
        if (!v) return mac_give(@"-");
        BOOL folder = [v[NSURLIsDirectoryKey] boolValue];
        return mac_give([NSString stringWithFormat:@"%@\t%lld\t%lld\t%lld\t%@\t%d", folder ? @"d" : @"f", [v[NSURLFileSizeKey] longLongValue],
            (long long)[v[NSURLCreationDateKey] timeIntervalSince1970], (long long)[v[NSURLContentModificationDateKey] timeIntervalSince1970],
            v[NSURLLocalizedTypeDescriptionKey] ?: @"", index_flags(u.lastPathComponent.UTF8String, folder)]);
    }
}

char *mac_real(const char *path) {
    @autoreleasepool {
        NSURL *u = [NSURL fileURLWithPath:@(path) isDirectory:NO];
        NSDictionary *v = [u resourceValuesForKeys:@[ NSURLCanonicalPathKey, NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey ] error:nil];
        BOOL file = ![v[NSURLIsDirectoryKey] boolValue];
        // A link may lead nowhere, and a file is not in a folder of its name.
        if (file && ([v[NSURLIsSymbolicLinkKey] boolValue] || path[strlen(path) - 1] == '/') && access(path, F_OK)) return mac_give(nil);
        return mac_give(v[NSURLCanonicalPathKey]);
    }
}

static NSMutableDictionary<NSString *, id> *g_thumbs;

// Each is taken when the program hears of it, so there are never more than it asked for.
static void thumb(NSString *p, id i) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!g_thumbs) g_thumbs = [NSMutableDictionary dictionary];
        if (i) g_thumbs[p] = i;
        mac_post(MAC_READY, i != nil, p);
    });
}

void mac_thumb(const char *path, float w, float h, int32_t own) {
    @autoreleasepool {
        NSString *p = @(path);
        if (own) {
            // Of the picture of a screen a small one takes 5 MB to make and a large one 18: three small ones at a time, or one large.
            enum { SMALL = 3 };
            static NSOperationQueue *queue;
            static int larges; // asked for and not there yet
            if (!queue) {
                queue = [NSOperationQueue new];
                queue.maxConcurrentOperationCount = SMALL;
                queue.qualityOfService = NSQualityOfServiceUserInitiated;
            }
            NSOperation *o = [NSBlockOperation blockOperationWithBlock:^{ thumb(p, CFBridgingRelease(mac_decoded(p.UTF8String, w, h))); }];
            if (w > 100) {
                // What is looked at first; the one before is looked at no more.
                static __weak NSOperation *before;
                before.queuePriority = NSOperationQueuePriorityLow;
                o.queuePriority = NSOperationQueuePriorityHigh;
                before = o;
                larges++;
                queue.maxConcurrentOperationCount = 1;
                o.completionBlock = ^{ dispatch_async(dispatch_get_main_queue(), ^{ if (!--larges) queue.maxConcurrentOperationCount = SMALL; }); };
            }
            [queue addOperation:o];
            return;
        }
        QLThumbnailGenerationRequest *r = [[QLThumbnailGenerationRequest alloc] initWithFileAtURL:[NSURL fileURLWithPath:p] size:CGSizeMake(w, h) scale:2
                                                                            representationTypes:QLThumbnailGenerationRequestRepresentationTypeThumbnail];
        [QLThumbnailGenerator.sharedGenerator generateBestRepresentationForRequest:r completionHandler:^(QLThumbnailRepresentation *t, NSError *e) {
            thumb(p, t ? (__bridge id)t.CGImage : nil);
        }];
    }
}

int32_t mac_thumb_take(const char *path, mac_img *out) {
    memset(out, 0, sizeof *out);
    NSString *p = @(path);
    id i = g_thumbs[p];
    if (!i) return 0;
    mac_pixels((__bridge CGImageRef)i, out);
    [g_thumbs removeObjectForKey:p];
    return 1;
}

@interface NacooLook : NSObject <QLPreviewPanelDataSource, QLPreviewPanelDelegate, NSDraggingSource, NSSharingServicePickerDelegate>
@property(strong) NSURL *file;
@end
@implementation NacooLook
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)p { return self.file ? 1 : 0; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)p previewItemAtIndex:(NSInteger)i { return self.file; }
- (BOOL)previewPanel:(QLPreviewPanel *)p handleEvent:(NSEvent *)e {
    if (e.type != NSEventTypeKeyDown || !(e.modifierFlags & NSEventModifierFlagCommand) || ![e.charactersIgnoringModifiers.lowercaseString isEqualToString:@"y"]) return NO;
    if (!e.isARepeat) [p close];
    return YES;
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)s sourceOperationMaskForDraggingContext:(NSDraggingContext)c { return NSDragOperationCopy | NSDragOperationGeneric; }
@end

static NacooLook *look(void) {
    static NacooLook *l;
    return l ?: (l = [NacooLook new]);
}

// The panel's class. Its framework brings 250 libraries with it, so it is loaded when it is first asked for.
static Class g_preview;

void mac_quick_look(const char *path) {
    @autoreleasepool {
        if (!path) {
            if (mac_quick_looking()) [[g_preview sharedPreviewPanel] close];
            return;
        }
        look().file = [NSURL fileURLWithPath:@(path)];
        if (!g_preview) {
            dlopen("/System/Library/Frameworks/Quartz.framework/Quartz", RTLD_LAZY);
            g_preview = NSClassFromString(@"QLPreviewPanel");
        }
        QLPreviewPanel *p = [g_preview sharedPreviewPanel];
        p.dataSource = look();
        p.delegate = look();
        p.level = NSModalPanelWindowLevel + 2;
        [p reloadData];
        [p makeKeyAndOrderFront:nil];
    }
}

int32_t mac_quick_looking(void) { return g_preview && [g_preview sharedPreviewPanelExists] && [g_preview sharedPreviewPanel].visible; }

void mac_share(const char *path, float x, float y, float w, float h) {
    @autoreleasepool {
        NSView *v = NSApp.keyWindow.contentView;
        if (!v) return;
        NSRect r = NSMakeRect(x, v.flipped ? y : v.bounds.size.height - y - h, w, h);
        static NSSharingServicePicker *p;
        p = [[NSSharingServicePicker alloc] initWithItems:@[ [NSURL fileURLWithPath:@(path)] ]];
        [p showRelativeToRect:r ofView:v preferredEdge:NSMaxXEdge];
    }
}

void mac_drag_out(const char *paths) {
    @autoreleasepool {
        NSEvent *e = NSApp.currentEvent;
        NSView *v = e.window.contentView;
        if (!v) return;
        NSPoint at = [v convertPoint:e.locationInWindow fromView:nil];
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *p in [@(paths) componentsSeparatedByString:@"\n"]) {
            if (!p.length) continue;
            NSDraggingItem *i = [[NSDraggingItem alloc] initWithPasteboardWriter:[NSURL fileURLWithPath:p]];
            NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:p];
            [i setDraggingFrame:NSMakeRect(at.x - 16, at.y - 16, 32, 32) contents:icon];
            [items addObject:i];
        }
        if (items.count) [v beginDraggingSessionWithItems:items event:e source:look()];
    }
}
