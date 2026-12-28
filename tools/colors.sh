#!/bin/sh
# colors.sh: the system's own colors as Tinycast's source names them, on this Mac: name, dark, light, 0xAARRGGBB
d=$(mktemp -d); cat > "$d/c.m" <<'M'
#import <AppKit/AppKit.h>
static unsigned of(NSColor *c, NSString *look) {
    __block unsigned v = 0;
    [[NSAppearance appearanceNamed:look] performAsCurrentDrawingAppearance:^{
        NSColor *s = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        unsigned (^b)(double) = ^(double x) { return (unsigned)(MIN(MAX(x, 0), 1) * 255 + 0.5); };
        v = b(s.alphaComponent) << 24 | b(s.redComponent) << 16 | b(s.greenComponent) << 8 | b(s.blueComponent);
    }];
    return v;
}
int main(void) { @autoreleasepool {
    for (NSString *n in [@"labelColor secondaryLabelColor tertiaryLabelColor quaternaryLabelColor quinaryLabelColor separatorColor controlAccentColor selectedContentBackgroundColor unemphasizedSelectedContentBackgroundColor selectedTextBackgroundColor keyboardFocusIndicatorColor windowBackgroundColor textBackgroundColor controlBackgroundColor controlColor placeholderTextColor gridColor linkColor systemFillColor secondarySystemFillColor tertiarySystemFillColor quaternarySystemFillColor quinarySystemFillColor systemRedColor systemOrangeColor systemYellowColor systemGreenColor systemMintColor systemTealColor systemCyanColor systemBlueColor systemIndigoColor systemPurpleColor systemPinkColor systemBrownColor systemGrayColor whiteColor blackColor clearColor" componentsSeparatedByString:@" "]) {
        SEL s = NSSelectorFromString(n);
        if (![NSColor respondsToSelector:s]) continue;
        NSColor *c = ((NSColor *(*)(id, SEL))[NSColor methodForSelector:s])(NSColor.class, s);
        printf("%s\t%08x\t%08x\n", n.UTF8String, of(c, NSAppearanceNameDarkAqua), of(c, NSAppearanceNameAqua));
    }
} }
M
clang -fobjc-arc -w -framework AppKit -o "$d/c" "$d/c.m" && "$d/c"; rm -rf "$d"
