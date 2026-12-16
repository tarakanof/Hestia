import Foundation

/// The language chosen in Settings (#85). The raw value is what is stored and
/// logged; `system` follows the iPad.
public enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case english = "en"
    case russian = "ru"

    public init(code: String?) {
        self = code.flatMap(Self.init(rawValue:)) ?? .system
    }

    /// The locale to format with: the chosen language, with the iPad's region,
    /// clock and units.
    public func locale(over base: Locale) -> Locale {
        guard self != .system else { return base }
        var components = Locale.Components(locale: base)
        components.languageComponents = Locale.Language.Components(
            languageCode: Locale.LanguageCode(rawValue)
        )
        components.region = base.region
        components.hourCycle = base.hourCycle
        components.measurementSystem = base.measurementSystem
        components.firstDayOfWeek = base.firstDayOfWeek
        return Locale(components: components)
    }
}
