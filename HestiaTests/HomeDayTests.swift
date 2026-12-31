import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

private func gregorian(_ zone: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private let utc = gregorian()

private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

/// The one heading Home has for its day (#107). The relative word is looked up
/// in the app's language, so only the date's own language is checked here; the
/// Russian page is in the snapshots.
@MainActor
struct HomeDayTextTests {
    private func heading(_ day: Date, now: Date, _ locale: String = "en_US") -> String {
        HomeDayText.heading(day, now: now, calendar: utc, locale: Locale(identifier: locale))
    }

    @Test func namesTheDaysBesideToday() {
        let now = at(2026, 12, 22)
        #expect(heading(at(2026, 12, 21), now: now) == "Yesterday, Monday, December 21")
        #expect(heading(at(2026, 12, 22), now: now) == "Today, Tuesday, December 22")
        #expect(heading(at(2026, 12, 23), now: now) == "Tomorrow, Wednesday, December 23")
        #expect(heading(at(2026, 12, 24), now: now) == "Thursday, December 24")
        #expect(heading(at(2026, 12, 20), now: now) == "Sunday, December 20")
    }

    @Test func anotherYearSaysSo() {
        let now = at(2026, 12, 31, 23, 59)
        #expect(heading(at(2027, 1, 1), now: now) == "Tomorrow, Friday, January 1, 2027")
        #expect(heading(at(2026, 12, 31), now: at(2027, 1, 1, 0, 1)) == "Yesterday, Thursday, December 31, 2026")
    }

    @Test func aRussianDateStartsWithACapital() {
        #expect(heading(at(2026, 12, 24), now: at(2026, 12, 22), "ru_RU") == "Четверг, 24 декабря")
    }

    @Test(arguments: ["Yesterday, %@", "Today, %@", "Tomorrow, %@"])
    func theWordsAreTranslated(key: String) throws {
        let path = try #require(Bundle.main.path(forResource: "ru", ofType: "lproj"))
        let russian = try #require(Bundle(path: path)).localizedString(forKey: key, value: nil, table: nil)
        #expect(russian != key)
        #expect(russian.hasSuffix("%@"))
    }
}

/// Whose plans and which day, as the display runs (#107).
@MainActor
struct ReadingSessionTests {
    private final class Clock { var now = at(2026, 12, 22) }

    private let member = UUID()

    private func model(_ clock: Clock) -> DisplayModel {
        DisplayModel(calendar: utc, now: { clock.now }, onChange: { _ in })
    }

    private func browse(_ model: DisplayModel, _ clock: Clock) {
        model.send(.touch)
        model.reading.tap(member, in: Family())
        model.reading.step(2, now: clock.now, calendar: utc)
    }

    @Test(.tags(.good)) func nobodyTouchingReturnsToEveryoneAndToday() {
        let clock = Clock(), model = model(clock)
        browse(model, clock)

        clock.now += 899
        model.send(.tick)
        #expect(model.reading.filter.member == member)
        #expect(!model.reading.isToday(now: clock.now, calendar: utc))

        clock.now += 1
        model.send(.tick)
        #expect(model.state != .active)
        #expect(model.reading == ReadingContext())
    }

    @Test func theyLastAcrossScreensAndTouches() {
        let clock = Clock(), model = model(clock)
        browse(model, clock)
        let reading = model.reading

        model.show(.calendar)
        model.show(.weather)
        clock.now += 100
        model.show(.today)
        #expect(model.reading == reading)
    }

    /// The app was away while Active ran out, so no tick saw it end.
    @Test func aTouchLongAfterActiveRanOutStartsAfresh() {
        let clock = Clock(), model = model(clock)
        browse(model, clock)
        model.show(.calendar)

        clock.now += 3600
        model.send(.touch)

        #expect(model.state == .active)
        #expect(model.reading == ReadingContext())
        #expect(model.screen == .today)
    }

    /// The school week is Home's: the weather screen over it keeps it, the
    /// Calendar and the house don't.
    @Test func anotherScreenClosesTheSchoolWeek() {
        let clock = Clock(), model = model(clock)
        for screen in [PanelScreen.calendar, .dashboard] {
            model.show(.today)
            model.reading.openSchoolWeek(in: FamilySample.school())
            model.show(.weather)
            model.show(.today)
            #expect(model.reading.showsSchoolWeek)

            model.show(screen)
            #expect(!model.reading.showsSchoolWeek)
        }
    }

    /// The rail's school week: Home's week from any screen, then the day again.
    @Test func theRailOpensTheSchoolWeekFromAnywhereAndClosesIt() {
        let family = FamilySample.school()
        for from in PanelScreen.allCases {
            let clock = Clock(), model = model(clock)
            model.show(from)
            model.reading.step(2, now: clock.now, calendar: utc)
            let day = model.reading.day(now: clock.now, calendar: utc)

            model.toggleSchoolWeek(in: family)
            #expect(model.screen == .today && model.schoolWeekOnScreen, "\(from.rawValue)")
            #expect(model.reading.day(now: clock.now, calendar: utc) == day)

            model.toggleSchoolWeek(in: family)
            #expect(!model.reading.showsSchoolWeek)
            #expect(model.reading.day(now: clock.now, calendar: utc) == day)
        }
    }

    /// Under a member's page or the weather screen the week isn't on screen:
    /// the action brings it back instead of closing it.
    @Test func theRailUncoversTheSchoolWeek() {
        let family = FamilySample.school()
        for cover in [{ (model: DisplayModel) in model.openMember(FamilySample.mila.id) }, { $0.show(.weather) }] {
            let model = model(Clock())
            model.toggleSchoolWeek(in: family)
            cover(model)
            #expect(!model.schoolWeekOnScreen)

            model.toggleSchoolWeek(in: family)
            #expect(model.schoolWeekOnScreen)
        }
    }

    @Test func homeOnTheRailIsTheDayAgain() {
        let clock = Clock(), model = model(clock)
        model.toggleSchoolWeek(in: FamilySample.school())
        model.showPlace(.today)
        #expect(!model.reading.showsSchoolWeek && model.screen == .today)
    }

    /// The app was away while Active ran out: the old week isn't toggled shut.
    @Test func theSchoolWeekLongAfterActiveRanOutOpensAfresh() {
        let clock = Clock(), model = model(clock)
        model.toggleSchoolWeek(in: FamilySample.school())
        model.reading.stepHome(1, now: clock.now, calendar: utc)
        clock.now += 3600
        model.toggleSchoolWeek(in: FamilySample.school())
        #expect(model.schoolWeekOnScreen)
        #expect(model.reading.isToday(now: clock.now, calendar: utc))
    }

    @Test func aPersonPageClosesOnTheSameReading() {
        let clock = Clock(), model = model(clock)
        browse(model, clock)
        let reading = model.reading

        model.openMember(member)
        model.closeMember()
        #expect(model.reading == reading)
    }
}

/// One touch on Glance wakes the panel and does one thing.
struct GlanceTargetTests {
    private let message = UUID(), member = UUID()

    private func target(_ x: CGFloat) -> GlanceTarget? {
        GlanceTarget.at(
            CGPoint(x: x, y: 10),
            messages: [message: CGRect(x: 0, y: 0, width: 50, height: 50)],
            members: [member: CGRect(x: 100, y: 0, width: 50, height: 50)],
            days: [-1: CGRect(x: 200, y: 0, width: 44, height: 44), 1: CGRect(x: 300, y: 0, width: 44, height: 44)]
        )
    }

    @Test func findsTheOneThingUnderTheFinger() {
        #expect(target(10) == .message(message))
        #expect(target(110) == .member(member))
        #expect(target(210) == .day(-1))
        #expect(target(310) == .day(1))
        #expect(target(400) == nil)
    }

    /// The menu button floats over the last card.
    @Test func aSchoolCardOpensItsDayExceptUnderTheMenuButton() {
        let day = CountdownDay(year: 2026, month: 9, day: 14)
        func target(_ x: CGFloat) -> GlanceTarget? {
            GlanceTarget.at(
                CGPoint(x: x, y: 700), messages: [:], members: [:], days: [:],
                school: [member: SchoolDayFrame(day: day, frame: CGRect(x: 600, y: 650, width: 400, height: 100))],
                menu: CGRect(x: 940, y: 690, width: 48, height: 48)
            )
        }
        #expect(target(700) == .schoolDay(day))
        #expect(target(950) == .menu)
        #expect(target(500) == nil)
    }
}

/// Holds every read until the test lets it go.
private final class SlowSource: CalendarSource, @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = true
    private var ranges: [DateInterval] = []
    let events: [CalendarEvent]

    init(_ events: [CalendarEvent]) { self.events = events }

    var asked: [DateInterval] { lock.withLock { ranges } }
    func hold() { lock.withLock { isOpen = false } }
    func release() { lock.withLock { isOpen = true } }

    func read(_ interval: DateInterval) async throws -> CalendarRead {
        lock.withLock { ranges.append(interval) }
        while !lock.withLock({ isOpen }) { try await Task.sleep(nanoseconds: 5_000_000) }
        return CalendarRead(
            events: events.filter { $0.falls(in: interval) }, calendars: [.init(id: "home", name: "Home")]
        )
    }
}

/// Frame's Home and Calendar on a live calendar, as a person steps through the
/// days (#107).
@MainActor
@Suite(.serialized)
struct HomeBrowsingTests {
    private final class Panel: ObservableObject {
        @Published var reading = ReadingContext()
        @Published var showsCalendar = false
        @Published var theme = Theme.frame
        let found = Found()
        var rows: [String: CGRect] { found.rows }
    }

    private struct Screen: View {
        @ObservedObject var panel: Panel
        let calendar: CalendarModel
        let family: Family

        var body: some View {
            Group {
                if panel.showsCalendar {
                    CalendarScreen(
                        calendar: calendar, toDo: ToDoModel(link: NoLists(), onSignedOut: {}), theme: panel.theme,
                        family: family, reading: $panel.reading
                    )
                } else {
                    GlanceScreen(
                        calendar: calendar, weather: WeatherModel.live(session: SampleHomeAssistant.session()),
                        family: family, people: PeopleModel(link: SamplePeopleLink()),
                        toDo: ToDoModel(link: NoLists(), onSignedOut: {}), reading: $panel.reading
                    )
                }
            }
            .frame(width: 1024, height: 768)
            .onPreferenceChange(HomeRowFrames.self) { [found = panel.found] in found.rows = $0 }
        }
    }

    private static let calendar = Calendar.autoupdatingCurrent
    private static let anna = FamilyMember(name: "Anna", color: 0, picture: .default, calendars: ["home"])
    private static let ben = FamilyMember(name: "Ben", color: 1, picture: .default, calendars: [])
    private static let family = Family(members: [anna, ben], sharedCalendars: ["shared"])

    /// An event "day N" at noon, N days from today.
    private static func event(_ offset: Int) -> CalendarEvent {
        let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: .now))!
        let start = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
        return CalendarEvent(
            id: "day \(offset)", title: "day \(offset)", start: start, end: start.addingTimeInterval(3600),
            isAllDay: false, calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8)
        )
    }

    private static func step(_ panel: Panel, _ count: Int) {
        panel.reading.step(count, now: .now, calendar: calendar)
    }

    private static func show(
        _ source: SlowSource, body: @MainActor (Panel, CalendarModel) async throws -> Void
    ) async throws {
        let model = CalendarModel(source: source, requestAccess: { true })
        await model.start()
        let panel = Panel()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        window.rootViewController = UIHostingController(
            rootView: Screen(panel: panel, calendar: model, family: family)
        )
        window.isHidden = false
        defer { window.isHidden = true }
        try await settle { panel.rows.count > 0 }
        try await body(panel, model)
    }

    /// Waits until the screen has caught up, two seconds at most.
    private static func settle(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if done() { return }
        }
    }

    @Test func anotherDayShowsItsOwnRowsAlone() async throws {
        try await Self.show(SlowSource((-1...3).map(Self.event))) { panel, _ in
            Self.step(panel, 2)
            try await Self.settle { Set(panel.rows.keys) == ["day 2"] }
            #expect(Set(panel.rows.keys) == ["day 2"])

            // What is over still shows on a day gone by.
            Self.step(panel, -3)
            try await Self.settle { Set(panel.rows.keys) == ["day -1"] }
            #expect(Set(panel.rows.keys) == ["day -1"])
        }
    }

    /// Far from today nothing is read yet: the page is empty, not the last
    /// day's, until the day's own events come.
    @Test func aDayStillBeingReadShowsNoRowsOfTheLastOne() async throws {
        // All day, so today has a row at whatever hour this runs.
        let start = Self.calendar.startOfDay(for: .now)
        let today = CalendarEvent(
            id: "today", title: "today", start: start,
            end: Self.calendar.date(byAdding: .day, value: 1, to: start)!,
            isAllDay: true, calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8)
        )
        let source = SlowSource([1, 70].map(Self.event) + [today])
        try await Self.show(source) { panel, model in
            source.hold()
            Self.step(panel, 70)
            try await Self.settle { panel.rows.isEmpty }
            #expect(panel.rows.isEmpty)
            let day = Agenda.range(now: Self.event(70).start, count: 1, calendar: Self.calendar)
            #expect(model.coverage(of: day, family: Family(), now: .now).isChecking)

            source.release()
            try await Self.settle { Set(panel.rows.keys) == ["day 70"] }
            #expect(Set(panel.rows.keys) == ["day 70"])
            // The days beside it came along: the next tap reads nothing more.
            #expect(source.asked.last.map { $0.start <= day.start - 82_800 && $0.end >= day.end + 82_800 } == true)

            // Back on today, the far days are let go.
            panel.reading.returnToToday()
            try await Self.settle { !model.events.contains { $0.id == "day 70" } }
            #expect(!model.events.contains { $0.id == "day 70" })
            // Today's alone: not tomorrow's.
            try await Self.settle { Set(panel.rows.keys) == ["today"] }
            #expect(Set(panel.rows.keys) == ["today"])
        }
    }

    @Test func steppingFastEndsOnTheLastDay() async throws {
        let source = SlowSource((60...75).map(Self.event) + [Self.event(1)])
        try await Self.show(source) { panel, _ in
            source.hold()
            for offset in [60, 3, 3, 3, -2] {
                Self.step(panel, offset)
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            source.release()
            try await Self.settle { Set(panel.rows.keys) == ["day 67"] }
            #expect(Set(panel.rows.keys) == ["day 67"])
        }
    }

    /// Dragged on for three weeks, day by day (#112): a read a week at most,
    /// and the days dragged to are there when it stops.
    @Test func aLongDragAsksOnceAWeek() async throws {
        let source = SlowSource((60...90).map(Self.event))
        try await Self.show(source) { panel, _ in
            Self.step(panel, 60)
            try await Self.settle { panel.rows["day 60"] != nil }
            let reads = source.asked.count
            for offset in 61...81 {
                panel.reading.scrub(to: Self.event(offset).start, calendar: Self.calendar)
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            try await Self.settle { Set(panel.rows.keys) == ["day 81"] }
            #expect(Set(panel.rows.keys) == ["day 81"])
            #expect((2...4).contains(source.asked.count - reads), "\(source.asked.count - reads)")

            // And back on today's hour nothing of it lingers.
            panel.reading.returnToToday()
            try await Self.settle { panel.rows.isEmpty }
            #expect(panel.rows.isEmpty)
        }
    }

    @Test func anotherPersonKeepsTheDayAndSeesOnlyTheirs() async throws {
        try await Self.show(SlowSource((0...3).map(Self.event))) { panel, _ in
            Self.step(panel, 2)
            panel.reading.tap(Self.anna.id, in: Self.family)
            try await Self.settle { Set(panel.rows.keys) == ["day 2"] }
            #expect(Set(panel.rows.keys) == ["day 2"])

            // Ben has no calendar of his own: nothing, not the family's.
            panel.reading.tap(Self.ben.id, in: Self.family)
            try await Self.settle { panel.rows.isEmpty }
            #expect(panel.rows.isEmpty)

            panel.reading.tap(nil, in: Self.family)
            try await Self.settle { Set(panel.rows.keys) == ["day 2"] }
            #expect(Set(panel.rows.keys) == ["day 2"])
        }
    }

    /// Calendar opens on the page with Home's day, and Home keeps it after.
    @Test func calendarOpensOnHomesDay() async throws {
        let source = SlowSource([0, 1, 70].map(Self.event))
        try await Self.show(source) { panel, model in
            Self.step(panel, 70)
            try await Self.settle { panel.rows["day 70"] != nil }

            panel.showsCalendar = true
            // Its page, and the days Home had read around it, are there.
            let later = Agenda.range(now: Self.event(72).start, count: 1, calendar: Self.calendar)
            try await Self.settle { model.coverage(of: later, family: Family(), now: .now).isConfirmed }
            #expect(model.coverage(of: later, family: Family(), now: .now).isConfirmed)
            #expect(model.events.contains { $0.id == "day 70" })

            panel.showsCalendar = false
            try await Self.settle { panel.rows["day 70"] != nil }
            #expect(Set(panel.rows.keys) == ["day 70"])
        }
    }

    /// A theme picked while Calendar is open opens its page on Frame's day,
    /// and Frame finds its day again after.
    @Test func anotherThemeKeepsTheCalendarsDay() async throws {
        let source = SlowSource([0, 1, 70].map(Self.event))
        try await Self.show(source) { panel, model in
            Self.step(panel, 70)
            try await Self.settle { panel.rows["day 70"] != nil }
            let reads = source.asked.count
            panel.showsCalendar = true
            try await Self.settle { source.asked.count > reads && !model.events.isEmpty }

            panel.theme = .paper
            // Jumping to today would let the far days go.
            try await Self.settle { !model.events.contains { $0.id == "day 70" } }
            #expect(model.events.contains { $0.id == "day 70" })

            panel.theme = .frame
            try await Task.sleep(nanoseconds: 100_000_000)
            panel.showsCalendar = false
            try await Self.settle { panel.rows["day 70"] != nil }
            #expect(Set(panel.rows.keys) == ["day 70"])
        }
    }
}

/// What VoiceOver offers on Frame's names: a long press isn't its gesture.
@MainActor
struct HomePeopleAccessibilityTests {
    @Test func aNameOffersItsPageAndEveryoneDoesNot() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }

        let anna = FamilyMember(name: "Anna", color: 0, picture: .default)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 200)
        let host = UIHostingController(rootView: HomePeople(
            tiles: [MemberTile(member: anna)], selected: nil, tap: { _ in }, open: { _ in }, height: 100
        ))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 300_000_000)

        let names = AccessibilityTree.elements(in: host.view).reduce(into: [String: [String]]()) { found, element in
            guard let label = element.accessibilityLabel else { return }
            found[label] = (element.accessibilityCustomActions ?? []).map(\.name)
        }
        #expect(names["Anna"] == ["Open Page"])
        #expect(names["Everyone"] == [])
    }
}

/// What the page says when today has no row left.
@MainActor
struct HomeNothingLeftTests {
    @Test(arguments: [(true, "Nothing more today"), (false, "Nothing planned today")])
    func aDayThatIsOverAndAnEmptyOneSaySo(hadPlans: Bool, words: String) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let now = at(2026, 12, 22, 21)
        let swim = CalendarEvent(
            id: "swim", title: "swim", start: at(2026, 12, 22, 16), end: at(2026, 12, 22, 17),
            isAllDay: false, calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8)
        )
        let days = Agenda.days(hadPlans ? [swim] : [], now: now, count: 1, calendar: utc)
        try await hosted(GlanceContent(now: now, access: .granted, days: days, calendar: utc)) { view in
            let text = String(localized: String.LocalizationValue(words), bundle: .app, locale: .app)
            let isThere = try await comesTrue {
                AccessibilityTree.elements(in: view).contains { $0.accessibilityLabel == text }
            }
            #expect(isThere)
        }
    }
}

/// The view the Calendar opens with is the one last chosen.
@MainActor
struct SavedCalendarModeTests {
    /// Agenda was a view once; an iPad may still have it saved.
    @Test(arguments: [("agenda", "Week"), ("month", "Month")])
    func aSavedViewOpensAndAgendaAsTheWeek(saved: String, title: String) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let suite = "saved-calendar-mode-\(saved)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(saved, forKey: "calendar.mode")
        let screen = CalendarScreen(
            calendar: CalendarModel(source: SlowSource([]), requestAccess: { true }),
            toDo: ToDoModel(link: NoLists(), onSignedOut: {}), theme: .frame,
            family: Family(), reading: .constant(ReadingContext())
        )
        try await hosted(screen.defaultAppStorage(defaults)) { view in
            let text = String(localized: String.LocalizationValue(title), bundle: .app, locale: .app)
            let isThere = try await comesTrue {
                AccessibilityTree.elements(in: view).contains {
                    $0.accessibilityTraits.contains([.button, .selected])
                        && $0.accessibilityLabel?.caseInsensitiveCompare(text) == .orderedSame
                }
            }
            #expect(isThere)
        }
    }
}

@MainActor
private func hosted(_ content: some View, body: (UIView) async throws -> Void) async throws {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
    let host = UIHostingController(rootView: content.frame(width: 1024, height: 768))
    window.rootViewController = host
    window.isHidden = false
    defer { window.isHidden = true }
    try await body(host.view)
}

private final class Found {
    var rows: [String: CGRect] = [:]
}

private struct NoLists: HAToDoLink {
    func toDoLists() async throws -> [HAToDoList] { [] }
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> { AsyncStream { $0.finish() } }
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {}
}
