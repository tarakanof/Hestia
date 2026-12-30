import Foundation
import HestiaKit
import Testing

struct AppLanguageTests {
    private let british = Locale(identifier: "en_GB")

    @Test func systemKeepsTheIPadsLocale() {
        #expect(AppLanguage.system.locale(over: british) == british)
    }

    @Test(.tags(.good), arguments: [(AppLanguage.english, "en"), (.russian, "ru")])
    func aChosenLanguageKeepsTheIPadsRegion(language: AppLanguage, code: String) {
        let locale = language.locale(over: Locale(identifier: "de_DE"))
        #expect(locale.language.languageCode?.identifier == code)
        #expect(locale.region?.identifier == "DE")
    }

    /// The 12-/24-hour clock and the units are the iPad's, not the language's.
    @Test func aChosenLanguageKeepsTheClockAndUnits() {
        let american = Locale(identifier: "en_US")
        let russian = AppLanguage.russian.locale(over: american)
        #expect(russian.hourCycle == american.hourCycle)
        #expect(russian.measurementSystem == american.measurementSystem)
        #expect(russian.firstDayOfWeek == american.firstDayOfWeek)

        let english = AppLanguage.english.locale(over: Locale(identifier: "ru_RU"))
        #expect(english.hourCycle == .zeroToTwentyThree)
        #expect(english.measurementSystem == .metric)
        #expect(english.firstDayOfWeek == .monday)
    }

    @Test func storesByCodeAndFallsBackToSystem() {
        #expect(AppLanguage(code: "ru") == .russian)
        #expect(AppLanguage(code: nil) == .system)
        #expect(AppLanguage(code: "de") == .system)
        #expect(AppLanguage.allCases.map(\.rawValue) == ["system", "en", "ru"])
    }
}
