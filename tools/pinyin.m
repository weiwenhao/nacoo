// pinyin.m: data/pinyin, how the system reads the Chinese characters from 4E00 to 9FFF, without tones.
//   clang -fobjc-arc -framework Foundation tools/pinyin.m -o /tmp/pinyin && /tmp/pinyin > data/pinyin
// First the number of readings, two bytes, and the readings, six bytes each; then for each character two bytes: which of them, from 1, or 0.
#import <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        NSMutableArray<NSString *> *read = [NSMutableArray new];
        NSMutableOrderedSet<NSString *> *all = [NSMutableOrderedSet new];
        for (int c = 0x4E00; c <= 0x9FFF; c++) {
            unichar u = (unichar)c;
            NSString *s = [NSString stringWithCharacters:&u length:1], *l = [s stringByApplyingTransform:NSStringTransformMandarinToLatin reverse:NO];
            l = [l isEqualToString:s] ? @"" : [l stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
            if (l.length > 6 || ![l canBeConvertedToEncoding:NSASCIIStringEncoding]) return fprintf(stderr, "%04x is read %s\n", c, l.UTF8String), 1;
            [read addObject:l];
            if (l.length) [all addObject:l];
        }
        uint16_t n = (uint16_t)all.count;
        fwrite(&n, 2, 1, stdout);
        for (NSString *l in all) {
            char six[6] = {0};
            memcpy(six, l.UTF8String, l.length);
            fwrite(six, 6, 1, stdout);
        }
        for (NSString *l in read) {
            uint16_t at = l.length ? (uint16_t)([all indexOfObject:l] + 1) : 0;
            fwrite(&at, 2, 1, stdout);
        }
        fprintf(stderr, "%d readings\n", n);
    }
}
