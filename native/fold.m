// fold.m: names as they are compared: without case and accents
#import "mac_in.h"

char *mac_give(NSString *s) { return strdup(s.UTF8String ?: ""); }

NSString *mac_folded(NSString *s) {
    BOOL plain = YES;
    for (NSUInteger i = 0; i < s.length && plain; i++) {
        unichar c = [s characterAtIndex:i];
        plain = c < 0xAD || (c >= 0x4E00 && c <= 0x9FFF); // Chinese has nothing to fold
    }
    if (plain) return s.lowercaseString;
    NSMutableString *t = [NSMutableString string];
    NSString *c = s.precomposedStringWithCanonicalMapping;
    static NSCharacterSet *format;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        format = [NSCharacterSet characterSetWithCharactersInString:@"\u00ad\u200b\u200c\u200d\u200e\u200f\u202a\u202b\u202c\u202d\u202e\u2060\u2066\u2067\u2068\u2069\ufeff"];
    });
    for (NSUInteger i = 0; i < c.length; i++) {
        unichar u = [c characterAtIndex:i];
        if (![format characterIsMember:u]) [t appendString:[NSString stringWithCharacters:&u length:1]];
    }
    return [t stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
}

static NSString *string_of(const char *s, int32_t n) { return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @""; }

char *mac_fold(const char *s, int32_t n) {
    @autoreleasepool { return mac_give(mac_folded(string_of(s, n))); }
}

char *mac_fold_name(const char *s, int32_t n) {
    @autoreleasepool {
        return mac_give([string_of(s, n) stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil]);
    }
}
