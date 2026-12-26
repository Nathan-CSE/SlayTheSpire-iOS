#import "sts1_l10n.h"

static NSString *g_setting;                              // "system" | "en" | "zh-Hans" | ...
static NSString *g_language;                             // resolved code
static NSDictionary<NSString *, NSString *> *g_table;    // nil for English
static NSMutableDictionary<NSString *, NSData *> *g_cstrings; // keeps sts1_l10n() results alive
static NSString *g_available;

static NSArray<NSString *> *sts1_l10n_codes(void) {
    NSMutableArray<NSString *> *codes = [NSMutableArray arrayWithObject:@"en"];
    NSString *bundle = NSBundle.mainBundle.bundlePath;
    for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:bundle error:nil]
                            sortedArrayUsingSelector:@selector(compare:)]) {
        if (![name hasSuffix:@".lproj"]) continue;
        NSString *code = [name stringByDeletingPathExtension];
        NSString *file = [[bundle stringByAppendingPathComponent:name] stringByAppendingPathComponent:@"Localizable.strings"];
        if (![code isEqualToString:@"en"] && [NSFileManager.defaultManager fileExistsAtPath:file]) {
            [codes addObject:code];
        }
    }
    return codes;
}

static NSString *sts1_l10n_read_setting(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSData *data = [NSData dataWithContentsOfFile:[docs stringByAppendingPathComponent:@"sts1_touch_config.json"]];
    if (!data) return @"system";
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    id value = [obj isKindOfClass:NSDictionary.class] ? obj[@"uiLanguage"] : nil;
    return [value isKindOfClass:NSString.class] && [value length] > 0 ? value : @"system";
}

// Call with @synchronized held.
static void sts1_l10n_apply(NSString *setting) {
    NSArray<NSString *> *codes = sts1_l10n_codes();
    g_available = [codes componentsJoinedByString:@","];
    NSString *lang = nil;
    if ([codes containsObject:setting]) {
        lang = setting;
    } else {
        // "system" (or a language no longer bundled): let iOS pick, honouring the per-app
        // language from iOS Settings and falling back to English.
        lang = [NSBundle preferredLocalizationsFromArray:codes forPreferences:NSLocale.preferredLanguages].firstObject ?: @"en";
    }
    g_setting = setting;
    g_language = lang;
    g_table = nil;
    if (![lang isEqualToString:@"en"]) {
        NSString *path = [[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:[lang stringByAppendingString:@".lproj"]]
                          stringByAppendingPathComponent:@"Localizable.strings"];
        NSDictionary *table = [NSDictionary dictionaryWithContentsOfFile:path];
        if (!table) NSLog(@"[l10n] could not read %@", path);
        g_table = table;
    }
    g_cstrings = [NSMutableDictionary dictionary];
}

static void sts1_l10n_ensure(void) {
    if (!g_language) sts1_l10n_apply(sts1_l10n_read_setting());
}

NSString *StS1L(NSString *english) {
    if (english.length == 0) return english ?: @"";
    @synchronized ([NSBundle class]) {
        sts1_l10n_ensure();
        NSString *t = g_table[english];
        return t.length > 0 ? t : english;
    }
}

const char *sts1_l10n(const char *english) {
    if (!english || !*english) return english;
    NSString *key = [NSString stringWithUTF8String:english];
    if (!key) return english;
    NSString *t = StS1L(key);
    if (t == key || [t isEqualToString:key]) return english;
    @synchronized ([NSBundle class]) {
        NSData *d = g_cstrings[key];
        if (!d) {
            d = [t dataUsingEncoding:NSUTF8StringEncoding];
            NSMutableData *z = [d mutableCopy];
            [z appendBytes:"\0" length:1];
            d = z;
            g_cstrings[key] = d;
        }
        return d.bytes;
    }
}

const char *sts1_l10n_language(void) {
    @synchronized ([NSBundle class]) {
        sts1_l10n_ensure();
        return g_language.UTF8String;
    }
}

void sts1_l10n_set_setting(const char *setting) {
    NSString *s = setting && *setting ? [NSString stringWithUTF8String:setting] : @"system";
    @synchronized ([NSBundle class]) {
        sts1_l10n_apply(s ?: @"system");
    }
}

const char *sts1_l10n_available(void) {
    @synchronized ([NSBundle class]) {
        sts1_l10n_ensure();
        return g_available.UTF8String;
    }
}
