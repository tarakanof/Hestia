import Foundation
import HestiaKit
import os
import SwiftUI

/// The language Hestia's text and formats come in (#85). Views get it from the
/// environment; strings built in code and `formatted` calls read `Bundle.app`
/// and `Locale.app`, because both default to the process's language, which a
/// running app can't change. `scripts/l10n-app-language.sh` keeps them so.
enum AppText {
    static let key = "app.language"
    private static let current = OSAllocatedUnfairLock(
        initialState: AppLanguage(code: UserDefaults.standard.string(forKey: key))
    )

    static var language: AppLanguage { current.withLock { $0 } }

    static func use(_ language: AppLanguage) {
        current.withLock { $0 = language }
    }
}

extension Locale {
    static var app: Locale { AppText.language.locale(over: .autoupdatingCurrent) }
}

extension Bundle {
    /// Where Hestia's strings are looked up: the chosen language's, or the
    /// main bundle, which follows the iPad.
    static var app: Bundle {
        let language = AppText.language
        guard language != .system,
              let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path)
        else { return .main }
        return bundle
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// `.dateTime` in the app's language.
    static var appDateTime: Date.FormatStyle { Date.FormatStyle(locale: .app) }
}

/// The choice in Settings, kept in `UserDefaults`.
@MainActor
final class LanguageModel: ObservableObject {
    @Published private(set) var language: AppLanguage
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = AppLanguage(code: defaults.string(forKey: AppText.key))
        AppText.use(language)
    }

    func choose(_ new: AppLanguage) {
        guard new != language else { return }
        defaults.set(new.rawValue, forKey: AppText.key)
        AppText.use(new)
        language = new
        Log.app.notice("language \(new.rawValue, privacy: .public)")
    }
}

extension View {
    /// `Text` follows the environment's locale. Text built in code doesn't, so
    /// a new language also rebuilds the views under this.
    func appLanguage(_ language: AppLanguage) -> some View {
        environment(\.locale, language.locale(over: .autoupdatingCurrent))
            .id(language)
    }
}
