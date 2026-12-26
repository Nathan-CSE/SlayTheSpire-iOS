#ifndef STS1_L10N_H
#define STS1_L10N_H

// App UI language. Source strings in code are English; each other language is
// <bundle>/<code>.lproj/Localizable.strings mapping the English text to its translation.
// The setting ("system", "en", or a code such as "zh-Hans") is the uiLanguage key of
// Documents/sts1_touch_config.json.

#ifdef __OBJC__
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSString *StS1L(NSString *english);
NS_ASSUME_NONNULL_END
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Translation of a UTF-8 English string. The result stays valid for the life of the process.
const char *_Nonnull sts1_l10n(const char *_Nonnull english);
// The language in use after resolving "system": "en", "zh-Hans", ...
const char *_Nonnull sts1_l10n_language(void);
// Switch language at runtime (the caller saves the config). "system" follows iOS.
void sts1_l10n_set_setting(const char *_Nullable setting);
// Comma-separated codes with a translation in the bundle, English first: "en,zh-Hans".
const char *_Nonnull sts1_l10n_available(void);

#ifdef __cplusplus
}
#endif

#endif // STS1_L10N_H
