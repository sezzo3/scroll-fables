import Foundation

/// Localisation: language override ("auto" follows the device) + bundled
/// ui-strings.<lang>.json. Views observe this object so a switch on the
/// landing page re-renders everything instantly.
@MainActor
final class L10n: ObservableObject {
    static let shared = L10n()
    static let supported = ["en", "de", "fr", "it", "es", "zh-Hans", "ar"]

    /// "auto" or one of `supported`. Persisted across launches.
    @Published var override: String {
        didSet {
            UserDefaults.standard.set(override, forKey: "appLanguage")
            resolve()
        }
    }
    @Published private(set) var language: String = "en"
    @Published private(set) var strings: [String: String] = [:]
    private lazy var englishStrings = loadStrings("en")

    private init() {
        let saved = UserDefaults.standard.string(forKey: "appLanguage") ?? "auto"
        override = (saved == "auto" || Self.supported.contains(saved)) ? saved : "auto"
        resolve()
    }

    /// Device language matched against our translations, English fallback.
    private func deviceLanguage() -> String {
        for pref in Locale.preferredLanguages {
            let lower = pref.lowercased()
            if lower.hasPrefix("zh") { return "zh-Hans" }
            for s in Self.supported where lower.hasPrefix(s) { return s }
        }
        return "en"
    }

    func resolve() {
        language = override == "auto" ? deviceLanguage() : override
        strings = language == "en" ? englishStrings : loadStrings(language)
    }

    private func loadStrings(_ lang: String) -> [String: String] {
        let candidates = [
            Bundle.main.url(forResource: "ui-strings.\(lang)", withExtension: "json", subdirectory: "Resources"),
            Bundle.main.url(forResource: "ui-strings.\(lang)", withExtension: "json")
        ]
        for url in candidates.compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url),
               let map = try? JSONDecoder().decode([String: String].self, from: data) {
                return map
            }
        }
        return [:]
    }

    /// Use the English label if the selected translation is incomplete.
    /// "%@" placeholders are replaced with the given arguments in order.
    static func t(_ key: String, _ args: String...) -> String {
        var s = shared.strings[key] ?? shared.englishStrings[key] ?? key
        for a in args {
            guard let r = s.range(of: "%@") else { break }
            s.replaceSubrange(r, with: a)
        }
        return s
    }
}
