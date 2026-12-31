// calc.m: what the calculator asks of the system: how the user's region writes, and the clocks of the world
#import "mac_in.h"

// The one of that name, which only the tests give, or the user's.
static NSLocale *of(const char *name) { return name && *name ? [NSLocale localeWithLocaleIdentifier:@(name)] : mac_locale(); }

char *mac_region(void) {
    @autoreleasepool {
        // Numbers go by the region alone, whatever the language.
        NSLocale *l = NSLocale.currentLocale;
        NSNumberFormatter *f = [NSNumberFormatter new];
        f.locale = l;
        f.numberStyle = NSNumberFormatterDecimalStyle;
        NSCalendar *c = NSCalendar.currentCalendar;
        BOOL grouped = f.usesGroupingSeparator && f.groupingSize;
        return mac_give([@[ l.decimalSeparator ?: @".", grouped ? l.groupingSeparator ?: @"" : @"", grouped ? @(f.groupingSize) : @3, @(grouped ? f.secondaryGroupingSize : 0),
            NSTimeZone.localTimeZone.name, @(c.firstWeekday), @(c.minimumDaysInFirstWeek) ] componentsJoinedByString:@"\t"]);
    }
}

int32_t mac_ahead(const char *zone, double when) {
    @autoreleasepool {
        NSTimeZone *z = [NSTimeZone timeZoneWithName:@(zone)];
        return z ? (int32_t)[z secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:when]] : INT32_MIN;
    }
}

char *mac_moment(double when, const char *zone, const char *letters, int32_t fit, const char *locale) {
    @autoreleasepool {
        // To make one takes 300 times as long as to use it. Only an x tells the zone. Without one a single formatter does for all: its clock is
        // that of Greenwich, and it is given the time that this has when it shows what the zone's does.
        static struct { NSString *letters, *zone, *locale; int32_t fit; NSDateFormatter *it; } made[16];
        static int next;
        BOOL apart = strchr(letters, 'x') != 0;
        NSString *look = @(letters), *clock = apart ? @(zone) : @"GMT";
        NSLocale *l = of(locale);
        NSString *name = l.localeIdentifier;
        NSDateFormatter *f = nil;
        for (int i = 0; i < 16 && !f; i++)
            if (made[i].fit == fit && [made[i].letters isEqual:look] && [made[i].zone isEqual:clock] && [made[i].locale isEqual:name]) f = made[i].it;
        if (!f) {
            f = [NSDateFormatter new];
            f.calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
            f.locale = l;
            f.timeZone = [NSTimeZone timeZoneWithName:clock];
            // The narrow blank before AM is a plain one, for what is copied.
            if (fit) f.dateFormat = [[NSDateFormatter dateFormatFromTemplate:look options:0 locale:l] stringByReplacingOccurrencesOfString:@"\u202f" withString:@" "];
            else f.dateFormat = look;
            made[next].letters = look;
            made[next].zone = clock;
            made[next].locale = name;
            made[next].fit = fit;
            made[next].it = f;
            next = (next + 1) % 16;
        }
        return mac_give([f stringFromDate:[NSDate dateWithTimeIntervalSince1970:when + (apart ? 0 : mac_ahead(zone, when))]]);
    }
}

char *mac_days_away(int32_t days, const char *locale) {
    @autoreleasepool {
        NSRelativeDateTimeFormatter *f = [NSRelativeDateTimeFormatter new];
        f.locale = of(locale);
        f.dateTimeStyle = NSRelativeDateTimeFormatterStyleNamed;
        NSDateComponents *c = [NSDateComponents new];
        c.day = days;
        return mac_give([f localizedStringFromDateComponents:c]);
    }
}
