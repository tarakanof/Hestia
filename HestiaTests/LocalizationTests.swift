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
        let text = String.localizedStringWithFormat(format, minutes)
        #expect(text.hasSuffix("\(minutes) \(ending)"))
    }

    @MainActor @Test func englishSaysOneMinute() {
        #expect(SettingsLock.lockedOutMessage(until: Date(timeIntervalSince1970: 60), now: Date(timeIntervalSince1970: 0))
            == "Too many wrong PINs. Try again in 1 minute.")
    }

    @Test func permissionPromptsHaveRussian() throws {
        let ru = try bundle("ru")
        let camera = ru.localizedString(forKey: "NSCameraUsageDescription", value: nil, table: "InfoPlist")
        #expect(camera.hasPrefix("Hestia использует"))
    }
}
