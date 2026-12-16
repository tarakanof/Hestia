import HestiaKit
import SwiftUI
import Testing
import UIKit
import Vision
@testable import Hestia

/// The language chosen in Settings (#85).
///
/// The choice is global, so these tests never suspend while it isn't System:
/// nothing else on the main actor runs meanwhile.
@MainActor
@Suite(.serialized)
struct LanguageTests {
    private static func defaults() throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "language-tests"))
        defaults.removePersistentDomain(forName: "language-tests")
        return defaults
    }

    /// The suite rests on this: spinning the run loop to draw lets no other
    /// main-actor test run, since the main queue isn't re-entered.
    @Test func spinningTheRunLoopRunsNothingElseOnTheMainActor() {
        let ran = Ran()
        Task { @MainActor in ran.value = true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        #expect(!ran.value)
    }

    @Test func followsTheSystemUntilChosen() throws {
        defer { AppText.use(.system) }
        #expect(LanguageModel(defaults: try Self.defaults()).language == .system)
    }

    @Test func theChoiceSurvivesARestart() throws {
        defer { AppText.use(.system) }
        let defaults = try Self.defaults()
        LanguageModel(defaults: defaults).choose(.russian)
        AppText.use(.system)

        #expect(LanguageModel(defaults: defaults).language == .russian)
        #expect(AppText.language == .russian)
        #expect(defaults.string(forKey: "app.language") == "ru")
    }

    private static func cyrillic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x400...0x4FF).contains($0.value) }
    }

    /// Text built outside views, and numbers.
    @Test func textBuiltInCodeFollowsTheChoice() throws {
        defer { AppText.use(.system) }
        let model = LanguageModel(defaults: try Self.defaults())
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let until = now.addingTimeInterval(5 * 60)

        model.choose(.russian)
        #expect(SettingsLock.lockedOutMessage(until: until, now: now).hasSuffix("5 минут."))
        #expect(CalendarShown.dayName(now, now: now, calendar: .current) == "Сегодня")
        // The unit and its amount, whatever the simulator's region.
        #expect(Self.cyrillic(WeatherText.rain(2.5, locale: .app)), "\(WeatherText.rain(2.5, locale: .app))")

        model.choose(.english)
        #expect(SettingsLock.lockedOutMessage(until: until, now: now).hasSuffix("5 minutes."))
        #expect(!Self.cyrillic(WeatherText.rain(2.5, locale: .app)))
    }

    /// Each theme's Home, drawn, then switched while it stays on screen.
    /// The date is what Dial abbreviates, the rest spell out. The iPad's region
    /// orders it ("Wed, 16 Dec" or "Wed, Dec 16"), so only its words count.
    @Test(arguments: Theme.allCases)
    func homeChangesLanguageWithoutARestart(theme: Theme) throws {
        defer { AppText.use(.system) }
        let model = LanguageModel(defaults: try Self.defaults())
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 14, minute: 35)))
        let screen = try HostedScreen(model: model) { Self.home(theme, at: now) }
        let english = theme == .dial ? ["WED", "DEC", "TODAY"] : ["WEDNESDAY", "DECEMBER", "TODAY"]
        let russian = theme == .dial ? ["СР, 16 ДЕК", "СЕГОДНЯ"] : ["СРЕДА", "ДЕКАБРЯ", "СЕГОДНЯ"]

        for language in [AppLanguage.english, .russian, .english] {
            model.choose(language)
            let text = try screen.text().uppercased()
            let (shown, gone) = language == .english ? (english, russian) : (russian, english)
            #expect(shown.allSatisfy(text.contains), "\(language.rawValue): \(text)")
            #expect(!gone.contains(where: text.contains), "\(language.rawValue): \(text)")
        }
    }

    /// The page the choice is made on follows it too.
    @Test func settingsChangesLanguageWithoutARestart() throws {
        defer { AppText.use(.system) }
        let model = LanguageModel(defaults: try Self.defaults())
        let panel = PanelSettingsModel(store: PanelSettingsStore(defaults: try Self.defaults()))
        let screen = try HostedScreen(model: model) {
            SettingsPage(title: Text("Settings"), isRoot: true) {
                LanguageSection(language: model)
                PanelDisplaySections(panel: panel)
            }
        }

        model.choose(.russian)
        let russian = try screen.text()
        #expect(russian.contains("НАСТРОЙКИ") || russian.contains("Настройки"), "\(russian)")
        #expect(russian.contains("ЯЗЫК"), "\(russian)")
        #expect(russian.contains("ЯРКОСТЬ"), "\(russian)")
        #expect(!russian.contains("BRIGHTNESS") && !russian.contains("Settings"), "\(russian)")

        model.choose(.english)
        let english = try screen.text()
        #expect(english.contains("BRIGHTNESS"), "\(english)")
        #expect(!english.contains("ЯРКОСТЬ"), "\(english)")
    }

    private static func home(_ theme: Theme, at now: Date) -> AnyView {
        let days = Agenda.days(GlanceSample.events, now: now, count: 2, calendar: .current)
        let weather = SampleWeather.report(now: now)
        switch theme {
        case .frame:
            return AnyView(GlanceContent(
                now: now, access: .granted, isLoaded: true, days: days,
                next: Agenda.next(GlanceSample.events, now: now), calendar: .current, weather: weather,
                openWeather: {}
            ))
        case .paper:
            return AnyView(PaperGlance(now: now, access: .granted, days: days, weather: weather, openWeather: {}))
        case .dial:
            return AnyView(DialGlance(
                now: now, access: .granted, days: days, calendar: .current, weather: weather, openWeather: {}
            ))
        }
    }
}

@MainActor
private final class Ran {
    var value = false
}

/// A view in a real window at the wall iPad's size, under the chosen
/// language as `RootView` puts it, read back with text recognition.
@MainActor
private final class HostedScreen {
    private let window: UIWindow

    private struct Host<Content: View>: View {
        @ObservedObject var model: LanguageModel
        @ViewBuilder var content: () -> Content

        var body: some View {
            content().appLanguage(model.language)
        }
    }

    init(model: LanguageModel, @ViewBuilder content: @escaping () -> some View) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(rootView: Host(model: model, content: content))
        window.isHidden = false
    }

    func text() throws -> String {
        // Let SwiftUI apply the change, without suspending (see the suite).
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        window.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try #require(image.cgImage)).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " | ")
    }
}
