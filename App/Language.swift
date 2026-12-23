import Combine
import Foundation

/// The app's language. Stored where iOS keeps its own per-app choice, so both settings always agree.
/// Change it from the main thread.
final class Language: ObservableObject {
    static let shared = Language()
    static let system = "system"
    private static let key = "AppleLanguages"

    /// "system" or a language code such as "vi".
    @Published private(set) var choice: String
    private(set) static var bundle = Bundle.main
    private(set) static var locale = Locale.current

    /// Every language that has a translation in the app.
    let codes = Bundle.main.localizations.filter { $0 != "Base" }.sorted()

    private init() {
        let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        let saved = (own?[Language.key] as? [String])?.first
        choice = saved.flatMap { Language.match([$0], in: Bundle.main.localizations) } ?? Language.system
        apply()
    }

    func set(_ code: String) {
        guard code != choice else { return }
        if code == Language.system {
            UserDefaults.standard.removeObject(forKey: Language.key)
        } else {
            UserDefaults.standard.set([code], forKey: Language.key)
        }
        // Update the texts first: publishing makes the views read them again.
        apply(code)
        choice = code
        Engine.shared.refreshDetail()
    }

    func name(_ code: String) -> String {
        let own = Locale(identifier: code)
        let text = own.localizedString(forLanguageCode: code) ?? code
        return text.prefix(1).uppercased(with: own) + text.dropFirst()
    }

    private func apply(_ code: String? = nil) {
        let wanted = code ?? choice
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let preferred = global?[Language.key] as? [String] ?? Locale.preferredLanguages
        let resolved = wanted == Language.system ? Language.match(preferred, in: codes) ?? "en" : wanted
        Language.bundle = Bundle.main.path(forResource: resolved, ofType: "lproj").flatMap { Bundle(path: $0) } ?? .main
        Language.locale = wanted == Language.system ? .current : Locale(identifier: resolved)
    }

    private static func match(_ preferences: [String], in available: [String]) -> String? {
        for item in preferences {
            if available.contains(item) { return item }
            let base = item.split(separator: "-").first.map(String.init) ?? item
            if available.contains(base) { return base }
        }
        return nil
    }
}

/// Localized text. English is the source language; translations live in *.lproj.
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: Language.bundle, locale: Language.locale)
}
