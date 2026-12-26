import Foundation

/// UI text in the selected language. Write the English text; translations live in
/// <code>.lproj/Localizable.strings (see native/sts1_l10n.m).
/// With arguments, the text is a format string: each %@ (or %1$@, %2$@ to reorder) takes the
/// next argument as "\(arg)". A literal percent sign is then written %%.
func L(_ english: String, _ args: Any...) -> String {
    let text = StS1L(english)
    if args.isEmpty { return text }
    return String(format: text, arguments: args.map { "\($0)" as NSString })
}

enum StS1UILanguage {
    static let system = "system"

    /// The language in use, e.g. "en" or "zh-Hans".
    static var current: String { String(cString: sts1_l10n_language()) }
    static var isChinese: Bool { current.hasPrefix("zh") }

    /// Codes with a translation in the bundle, English first.
    static var available: [String] {
        String(cString: sts1_l10n_available()).split(separator: ",").map(String.init)
    }

    /// A language's name written in that language ("English", "简体中文").
    static func displayName(_ code: String) -> String {
        if code == system { return L("System") }
        let locale = Locale(identifier: code)
        let name = locale.localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    static func apply(_ setting: String) {
        setting.withCString { sts1_l10n_set_setting($0) }
    }
}
