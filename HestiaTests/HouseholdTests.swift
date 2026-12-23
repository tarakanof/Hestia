import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Frame's Home and rail as `RootView` lays them out, over the real models,
/// for `FakeHousehold` (#118). Runs in English and, with `-testLanguage ru`,
/// in Russian.
@MainActor
@Suite(.serialized)
struct HouseholdTests {
    private typealias House = FakeHousehold

    nonisolated private static let wall = CGSize(width: 1024, height: 768)
    nonisolated private static let wide = CGSize(width: 1194, height: 834)

    // MARK: The panel

    @MainActor
    private final class Panel: ObservableObject {
        @Published var now = House.friday
        let calendar: CalendarModel
        let weather: WeatherModel
        let toDo: ToDoModel
        let people = PeopleModel(link: SamplePeopleLink())
        let display: DisplayModel
        let calendars: House.Calendars
        let chores = House.Chores()
        var rows: [String: CGRect] = [:]

        init(calendars: House.Calendars = .init(), keep: FakeKeep = FakeKeep()) {
            let clock = Clock()
            self.calendars = calendars
            calendar = CalendarModel(
                source: calendars, requestAccess: { true }, calendar: House.calendar, now: { clock.now }
            )
            calendar.use(
                source: calendars, requestAccess: { true }, refreshEvery: 600, keep: (keep, "home")
            )
            weather = WeatherModel(
                makeSource: { _, _ in House.Weather() }, isSignedIn: { false },
                settingsStore: MemorySettings(), cache: MemoryCache(), now: { clock.now }
            )
            toDo = ToDoModel(link: chores)
            display = DisplayModel(calendar: House.calendar, now: { clock.now }, onChange: { _ in })
            self.clock = clock
        }

        private let clock: Clock

        /// Time goes by, for the models and the page.
        func advance(minutes: Double) async {
            now.addTimeInterval(minutes * 60)
            clock.now = now
            await calendar.tick()
            display.send(.tick)
        }
    }

    private struct Screen: View {
        @ObservedObject var panel: Panel
        @ObservedObject var display: DisplayModel

        var body: some View {
            let family = House.family
            RailLayout(
                rail: PanelRail(
                    selected: display.screen, show: display.showPlace, openSettings: {}, fixedNow: panel.now,
                    theme: .frame, actions: actions, close: display.closeMenu
                ),
                menuOpen: display.menuOpen, openMenu: display.openMenu
            ) {
                ZStack {
                    ThemedGlance(
                        theme: .frame, calendar: panel.calendar, weather: panel.weather, family: family,
                        people: panel.people, toDo: panel.toDo, reading: $display.reading,
                        showsScale: display.showsScale,
                        openWeather: { display.show(.weather) }, openMoon: { display.show(.moon) },
                        fixedNow: panel.now
                    )
                    if display.screen == .weather { WeatherWindow(weather: panel.weather, fixedNow: panel.now) { display.show(.today) } }
                    if display.screen == .moon { MoonWindow(fixedNow: panel.now) { display.show(.today) } }
                }
            }
            .onPreferenceChange(HomeRowFrames.self) { panel.rows = $0 }
        }

        private var actions: [RailAction] {
            [
                .timeScale(isOpen: display.scaleOnScreen) { display.toggleScale() },
                .schoolWeek(isOpen: display.schoolWeekOnScreen) { display.toggleSchoolWeek(in: House.family) },
            ]
        }
    }

    /// Loads the household, puts it on screen as Active and follows its
    /// chores until `body` is done.
    private static func show(
        _ panel: Panel? = nil, size: CGSize = wall, _ body: (Panel, Seen) async throws -> Void
    ) async throws {
        let panel = panel ?? Panel()
        let tree = try AccessibilityTree()
        defer { tree.close() }
        panel.display.send(.touch)
        await panel.calendar.start()
        await panel.weather.refresh()
        let following = Task { await panel.toDo.follow(lists: House.family.toDoLists) }
        defer { following.cancel() }

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(
            rootView: Screen(panel: panel, display: panel.display)
                .frame(width: size.width, height: size.height).ignoresSafeArea()
        )
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        let seen = Seen(view: host.view)
        try await settle { seen.says(House.mila.name) }
        try await body(panel, seen)
    }

    private static func settle(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if done() { return }
        }
    }

    /// What VoiceOver can find on the page.
    @MainActor
    private struct Seen {
        let view: UIView

        var elements: [NSObject] { AccessibilityTree.elements(in: view) }
        /// Labels and values.
        var said: [String] { elements.flatMap { [$0.accessibilityLabel, $0.accessibilityValue].compactMap { $0 } } }

        func says(_ text: String) -> Bool { said.contains { $0.contains(text) } }

        func element(_ label: String) throws -> NSObject {
            try #require(elements.first { $0.accessibilityLabel == label }, "no \(label) in \(said)")
        }

        /// The buttons that would be announced only as "button".
        var unnamedButtons: [NSObject] {
            elements.filter {
                $0.accessibilityTraits.contains(.button)
                    && ($0.accessibilityLabel ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            }
        }
    }

    /// As the page writes it, in the simulator's 12- or 24-hour time.
    private static var secondShiftStarts: String { SchoolText.time(TimeOfDay(hour: 13, minute: 30)) }

    private static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .app, locale: .app)
    }

    // MARK: Cold launch

    @Test func aLaunchShowsTheKeptPlansAndCallsNoDayFree() async throws {
        let keep = FakeKeep()
        try await Self.show(Panel(keep: keep)) { _, _ in }
        #expect(keep.kept != nil)

        let offline = Panel(calendars: .init(reachable: false), keep: keep)
        try await Self.show(offline) { _, page in
            try await Self.settle { page.says("Dentist") }
            #expect(page.says("Dentist"))
            #expect(!offline.calendar.coverage(of: House.calendar.dateInterval(of: .day, for: House.friday)!, family: House.family, now: House.friday).isConfirmed)
        }
    }

    @Test func aLaunchWithNothingKeptSaysPlansAreMissing() async throws {
        let panel = Panel(calendars: .init(reachable: false))
        try await Self.show(panel) { _, page in
            let day = House.calendar.dateInterval(of: .day, for: House.friday)!
            let coverage = panel.calendar.coverage(of: day, family: House.family, now: House.friday)
            #expect(!coverage.isConfirmed)
            #expect(!page.says("Dentist"))
            #expect(!page.says(Self.text("Nothing planned today")))
            #expect(!page.says(Self.text("Nothing later this day")))
            // School doesn't need a calendar.
            #expect(page.says("Pottery"))
        }
    }

    @Test func aMissedRefreshKeepsThePlansAndStopsVouchingForThem() async throws {
        try await Self.show { panel, page in
            let day = House.calendar.dateInterval(of: .day, for: House.friday)!
            @MainActor func confirmed() -> Bool {
                panel.calendar.coverage(of: day, family: House.family, now: panel.now).isConfirmed
            }
            #expect(confirmed())
            panel.calendars.set(reachable: false)
            await panel.advance(minutes: 11)
            #expect(!confirmed())
            try await Self.settle { page.says("Dentist") }
            #expect(page.says("Dentist"))
        }
    }

    // MARK: The family's morning

    @Test func aPickANextWeekAndBackAndTheNextPersonGetsEveryone() async throws {
        try await Self.show { panel, page in
            // Everyone: a lane for each and the household's (#113).
            let lanes = try page.element(Self.text("Time scale"))
            for name in ["Mum", "Dad", "Mila"] {
                #expect(lanes.accessibilityValue?.contains(name) == true, "\(lanes.accessibilityValue ?? "")")
            }
            // Friday's card holds Monday, the other shift.
            #expect(page.says("Astronomy") == false)
            #expect(page.says(Self.secondShiftStarts), "\(page.said)")

            // One tap: her day. The shared calendar is Everyone's only.
            panel.display.reading.tap(House.mila.id, in: House.family)
            try await Self.settle { !page.says("Yoga") }
            #expect(!page.says("Yoga") && !page.says("Dinner"))
            #expect(page.says("Dentist"))
            #expect(page.says(Self.text("Chores this week")))

            // The rail opens and shuts over the same reading.
            let reading = panel.display.reading
            panel.display.openMenu()
            #expect(panel.display.menuOpen)
            panel.display.closeMenu()
            #expect(!panel.display.menuOpen && panel.display.reading == reading)

            // Friday to Monday: the second shift.
            panel.display.reading.step(3, now: panel.now, calendar: House.calendar)
            try await Self.settle { page.says("Football") }
            #expect(page.says("Football"))
            #expect(page.says(Self.secondShiftStarts))
            #expect(!page.says("Dentist"))

            panel.display.reading.returnToToday()
            try await Self.settle { page.says("Dentist") }
            #expect(page.says("Dentist"))

            panel.display.openMenu()
            panel.display.reading.step(1, now: panel.now, calendar: House.calendar)
            await panel.advance(minutes: 60)
            #expect(panel.display.state != .active)
            #expect(!panel.display.menuOpen)
            #expect(panel.display.reading == ReadingContext())
        }
    }

    @Test func choresTickRollBackAndComeAroundAgain() async throws {
        try await Self.show { panel, page in
            let list = try #require(House.mila.toDoList)
            panel.display.reading.tap(House.mila.id, in: House.family)
            try await Self.settle { page.says(Self.text("\(1) of \(3)")) }
            #expect(page.says(Self.text("\(1) of \(3)")), "\(page.said)")

            await panel.toDo.toggle("2", in: list)
            try await Self.settle { page.says(Self.text("\(2) of \(3)")) }
            #expect(page.says(Self.text("\(2) of \(3)")))

            await panel.chores.failTicks()
            await panel.toDo.toggle("3", in: list)
            try await Self.settle { page.says(Self.text("The tick didn't reach Home Assistant.")) }
            #expect(page.says(Self.text("The tick didn't reach Home Assistant.")))
            #expect(page.says(Self.text("\(2) of \(3)")))

            // Home Assistant opens them again for the new week.
            await panel.chores.recur()
            try await Self.settle { page.says(Self.text("\(0) of \(3)")) }
            #expect(page.says(Self.text("\(0) of \(3)")))
        }
    }

    @Test func theWeatherAndTheMoonOpenOverHomeAndShutWithActive() async throws {
        try await Self.show { panel, page in
            for screen in [PanelScreen.weather, .moon] {
                panel.display.show(screen)
                try await Self.settle { page.says(Self.text("Close")) }
                #expect(page.says(Self.text("Close")), "\(screen)")
                #expect(page.unnamedButtons.isEmpty, "\(screen)")
                if screen == .weather {
                    // The household's forecast, not the window with none.
                    #expect(page.said.contains { $0.localizedCaseInsensitiveContains(Self.text("Next days")) }, "\(page.said)")
                    #expect(!page.says(Self.text("No weather yet.")))
                }
                panel.display.show(.today)
                try await Self.settle { !page.says(Self.text("Close")) }
                #expect(!page.says(Self.text("Close")), "\(screen)")
            }
            panel.display.show(.moon)
            await panel.advance(minutes: 60)
            #expect(panel.display.screen == .today)
        }
    }

    /// The forecast ends after seven hours: today's later columns say there is
    /// none, and Monday's all do.
    @Test func hoursPastTheForecastSayThereIsNone() async throws {
        try await Self.show { panel, page in
            /// The compact forecast, read as one line.
            @MainActor func strip() -> String { page.said.first { $0.contains(ForecastText.unavailable) } ?? "" }
            panel.display.toggleScale()
            try await Self.settle { !strip().isEmpty }
            #expect(strip().contains("°"), "\(page.said)")
            panel.display.reading.step(3, now: panel.now, calendar: House.calendar)
            try await Self.settle { !strip().isEmpty && !strip().contains("°") }
            #expect(!strip().isEmpty && !strip().contains("°"), "\(page.said)")
        }
    }

    // MARK: The page at both sizes

    @Test(arguments: [wall, wide], [false, true])
    func sevenRowsShowAndEveryButtonHasAName(size: CGSize, railOpen: Bool) async throws {
        try await Self.show(size: size) { panel, page in
            if railOpen { panel.display.openMenu() }
            try await Task.sleep(nanoseconds: 500_000_000)
            #expect(panel.display.menuOpen == railOpen)
            let whole = panel.rows.values.filter { $0.minY > 0 && $0.maxY <= size.height - 14 }
            #expect(whole.count >= 7, "\(whole.count) of \(panel.rows.count): \(panel.rows.sorted { $0.value.minY < $1.value.minY }.map { "\($0.key.prefix(30)) \(Int($0.value.minY))-\(Int($0.value.maxY))" })")
            if let dir = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"] {
                let picture = UIGraphicsImageRenderer(bounds: page.view.bounds).image { _ in
                    page.view.drawHierarchy(in: page.view.bounds, afterScreenUpdates: true)
                }
                let name = "household-\(Int(size.width))-\(railOpen ? "rail" : "bare")-\(Locale.app.identifier).png"
                try picture.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
            #expect(page.unnamedButtons.isEmpty, "\(page.unnamedButtons)")
            #expect(page.says(Self.text("Everyone")))
            // Only the rail has Hide menu, only the shut page the button.
            #expect(page.said.contains(Self.text("Hide menu")) == railOpen, "\(page.said)")
            #expect(page.said.contains(Self.text("Menu")) == !railOpen)
        }
    }
}

private final class Clock: @unchecked Sendable {
    var now = FakeHousehold.friday
}

private final class MemoryCache: WeatherCache {
    private var kept: WeatherReport?
    func load() -> WeatherReport? { kept }
    func save(_ report: WeatherReport) { kept = report }
    func clear() { kept = nil }
}

private final class MemorySettings: WeatherSettingsStore {
    private var kept = WeatherSettings()
    func load() -> WeatherSettings { kept }
    func save(_ settings: WeatherSettings) { kept = settings }
}
