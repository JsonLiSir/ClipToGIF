import Foundation

struct AppLanguage {
    #if SWIFT_PACKAGE
    private static let resources = Bundle.module
    #else
    private static let resources = Bundle.main
    #endif

    let identifier: String
    private let strings: Bundle

    static var current: AppLanguage {
        let preferences = UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
        return AppLanguage(preferences: preferences)
    }

    init(preferences: [String]) {
        // Put English first so Foundation also uses it when no preference matches.
        let options = ["en"] + Self.resources.localizations.filter { $0 != "Base" && $0 != "en" }.sorted()
        identifier = Bundle.preferredLocalizations(from: options, forPreferences: preferences).first ?? "en"
        strings = Self.resources.url(forResource: identifier, withExtension: "lproj").flatMap(Bundle.init(url:)) ?? Self.resources
    }

    var isRightToLeft: Bool {
        Locale.Language(identifier: identifier).characterDirection == .rightToLeft
    }

    func text(_ key: String) -> String {
        strings.localizedString(forKey: key, value: key, table: nil)
    }

    func format(_ key: String, _ value: String) -> String {
        String(format: text(key), value)
    }
}
