import Foundation
import Testing
@testable import Hestia

/// Hestia's own text comes in English and Russian (docs/localization.md).
struct LocalizationTests {
    private func bundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    @Test func russianTranslatesHestiasText() throws {
        let ru = try bundle("ru")
        #expect(ru.localizedString(forKey: "Wrong PIN.", value: nil, table: nil) == "Неверный PIN-код.")
        #expect(ru.localizedString(forKey: "Night hours", value: nil, table: nil) == "Ночные часы")
    }

    @Test(arguments: [(1, "минуту."), (3, "минуты."), (5, "минут."), (21, "минуту.")])
    func russianCountsMinutesWithItsPluralForms(minutes: Int, ending: String) throws {
        let format = try bundle("ru").localizedString(
            forKey: "Too many wrong PINs. Try again in %lld minutes.", value: nil, table: nil
        )
        // Plural rules come from the locale the text is formatted in.
        let text = String(format: format, locale: Locale(identifier: "ru_RU"), minutes)
        #expect(text.hasSuffix("\(minutes) \(ending)"))
    }

    @Test(arguments: [(1, "1 minute."), (5, "5 minutes.")])
    func englishCountsMinutes(minutes: Int, ending: String) throws {
        // From the English bundle, whatever language the tests run in.
        let format = try bundle("en").localizedString(
            forKey: "Too many wrong PINs. Try again in %lld minutes.", value: nil, table: nil
        )
        #expect(String(format: format, locale: Locale(identifier: "en_GB"), minutes) == "Too many wrong PINs. Try again in \(ending)")
    }

    /// Text built outside views: the extractor only sees it through
    /// `String(localized:)`, so `l10n-missing.sh` can't catch a lost one.
    @Test(arguments: [
        "Partly cloudy", "Thunderstorm", "warm coat", "Rain from %@.", "No rain ahead.",
        "Windy from %@.", "Forecast out of date.", "Rain forecast unavailable.", "High %@",
        "Updated %lld min ago", "up to date", "Home Assistant's home", "Couldn't reach the weather service.",
        "Not registered", "This iPad's front camera isn't available to Hestia.", "Not in Home Assistant",
        "This afternoon", "Tomorrow morning", "Overnight", "weather.dry", "Blue",
        "Now, %@ left", "In %@", "Tomorrow, %@", "%lld h %lld min", "%lld min", "%lld h", "since %@, until %@",
        "Everyone",
    ])
    func russianTranslatesTextBuiltOutsideViews(key: String) throws {
        #expect(try bundle("ru").localizedString(forKey: key, value: nil, table: nil) != key)
    }

    @Test func permissionPromptsHaveRussian() throws {
        let ru = try bundle("ru")
        let camera = ru.localizedString(forKey: "NSCameraUsageDescription", value: nil, table: "InfoPlist")
        #expect(camera.hasPrefix("Hestia использует"))
    }
}
