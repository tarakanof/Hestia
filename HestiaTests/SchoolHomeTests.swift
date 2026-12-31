import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// School on Frame's Home (#109). The subjects and times are made up.
@MainActor
@Suite(.serialized)
struct SchoolHomeTests {
    private static let mila = FamilySample.mila.id
    private static let friday = CountdownDay(year: 2026, month: 9, day: 11)

    private static func school(week: Bool = false) -> HomeSchool {
        HomeSchool(family: FamilySample.school(), member: mila, day: friday, showsWeek: week)
    }

    /// Hosts `view` at `size` and waits for it to settle.
    private static func hosted(
        _ view: some View, _ size: CGSize, _ body: (UIView) async throws -> Void
    ) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 300_000_000)
        try await body(host.view)
    }

    @Test func theNextSchoolDayIsReadWholeAndOpens() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let next = try #require(Self.school().next.first)
        var opened: [CountdownDay] = []

        try await Self.hosted(
            NextSchoolDays(students: [next], named: true) { opened.append($0) }, CGSize(width: 380, height: 300)
        ) { view in
            let card = try #require(AccessibilityTree.elements(in: view).first {
                $0.accessibilityLabel?.contains(SchoolText.heading(next.day.day)) == true
            })
            let label = try #require(card.accessibilityLabel)
            #expect(label.hasPrefix("Mila, "))
            #expect(label.contains(next.day.summary))
            #expect(label.hasSuffix("Music, Botany, Drama, Pottery"))
            #expect(card.accessibilityTraits.contains(.button))
            #expect(card.accessibilityActivate())
        }
        #expect(opened == [CountdownDay(year: 2026, month: 9, day: 14)])
    }

    /// Whatever a theme's inset, no subject goes under the menu button, however
    /// the lines break (#106).
    @Test(.tags(.good), arguments: Theme.allCases)
    func theNextSchoolDayStopsShortOfTheMenuButton(theme: Theme) throws {
        let next = try #require(Self.school().next.first)
        let look = PageLook(theme)
        // The button from the card's own corner; Home's margins are 18 and 14.
        let reach = FrameMenuButton.trailing + FrameMenuButton.size - GlanceContent.margin
        let (low, high) = (FrameMenuButton.bottom - 14, FrameMenuButton.bottom + FrameMenuButton.size - 14)
        for width in stride(from: CGFloat(200), through: 270, by: 5) {
            let card = NextSchoolDayCard(student: next, named: true, open: {})
                .frame(width: width).background(look.page)
                .environment(\.pageLook, look).environment(\.menuButtonShown, true)
            let picture = try #require(ImageRenderer(content: card).cgImage)
            let area = CGRect(x: width - reach, y: CGFloat(picture.height) - high, width: 20, height: high - low)
            let shades = try HeaderSceneryTests.luminances(picture, in: area)
            #expect(shades.max()! - shades.min()! < 0.02, "\(width)")
        }
    }

    /// A name the system lacks would draw nothing.
    @Test(arguments: SchoolSubject.allCases)
    func everySubjectHasAnIcon(subject: SchoolSubject) {
        #expect(UIImage(systemName: subject.symbol) != nil)
    }

    /// Glance finds the card by its place, one a student.
    @Test func aCardTellsGlanceWhereItIsAndItsDay() async throws {
        let next = try #require(Self.school().next.first)
        let found = Rows()
        let cards = NextSchoolDays(students: [next], named: true) { _ in }
            .onPreferenceChange(SchoolDayFrames.self) { found.cards = $0 }
        try await Self.hosted(cards, CGSize(width: 380, height: 300)) { _ in }
        #expect(found.cards.keys.elementsEqual([Self.mila]))
        #expect(found.cards[Self.mila]?.day == next.day.day)
        #expect(found.cards[Self.mila]?.frame.isEmpty == false)
    }

    /// The rail's school week is there only when it is passed, and marked in
    /// place of HOME while the week is on screen.
    @Test(arguments: [nil, false, true])
    func theRailMarksTheSchoolWeek(isOpen: Bool?) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        var taps = 0
        let rail = PanelRail(
            selected: .today, show: { _ in }, openSettings: {},
            actions: isOpen.map { [.schoolWeek(isOpen: $0) { taps += 1 }] } ?? []
        )
        try await Self.hosted(rail, CGSize(width: 64, height: 768)) { view in
            let elements = AccessibilityTree.elements(in: view)
            func item(_ key: String.LocalizationValue) -> NSObject? {
                let label = String(localized: key, bundle: .app, locale: .app)
                return elements.first { $0.accessibilityLabel == label }
            }
            #expect(try #require(item("HOME")).accessibilityTraits.contains(.selected) == (isOpen != true))
            guard let isOpen else {
                #expect(item("School week") == nil)
                return
            }
            let week = try #require(item("School week"))
            #expect(week.accessibilityTraits.contains(.selected) == isOpen)
            #expect(week.accessibilityActivate())
            #expect(taps == 1)
        }
    }

    @Test func everyWeekdayReadsItsLessonsAndOpens() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let weeks = Self.school(week: true).weeks
        var opened: [CountdownDay] = []

        try await Self.hosted(
            SchoolWeekView(weeks: weeks, named: false, day: Self.friday) { opened.append($0) },
            CGSize(width: 920, height: 500)
        ) { view in
            let elements = AccessibilityTree.elements(in: view)
            for day in try #require(weeks.first).week.days {
                let column = try #require(elements.first { $0.accessibilityLabel == SchoolText.heading(day.day) })
                let value = try #require(column.accessibilityValue)
                if day.lessons.isEmpty {
                    #expect(value == day.summary)
                } else {
                    #expect(value.components(separatedBy: ", ").count == day.lessons.count)
                }
                #expect(column.accessibilityTraits.contains(.selected) == (day.day == Self.friday))
                #expect(column.accessibilityActivate())
            }
        }
        #expect(opened == (7...11).map { CountdownDay(year: 2026, month: 9, day: $0) })
    }

    /// The calendars are off: a student's lessons are there all the same, and
    /// the calendar model never has them.
    @Test func lessonsShowWithoutCalendarsAndStayOutOfThem() async throws {
        let calendar = Calendar.autoupdatingCurrent
        let model = CalendarModel(source: SampleCalendar(), requestAccess: { false })
        await model.start()
        #expect(model.access == .denied)

        let family = FamilySample.school()
        let timetable = try #require(family.activeTimetable(of: Self.mila))
        let next = try #require(timetable.nextSchoolDay(after: CountdownDay(.now, calendar: calendar)))
        var reading = ReadingContext()
        reading.open(next.day, now: .now, calendar: calendar)
        let found = Rows()
        let home = GlanceScreen(
            calendar: model, weather: WeatherModel.live(session: SampleHomeAssistant.session()), family: family,
            people: PeopleModel(link: SamplePeopleLink()), toDo: ToDoModel(link: NoToDoLists(), onSignedOut: {}),
            reading: .constant(reading)
        )
        .onPreferenceChange(HomeRowFrames.self) { found.ids = Set($0.keys) }

        try await Self.hosted(home, CGSize(width: 1024, height: 768)) { _ in }
        #expect(found.ids.count == next.lessons.count)
        #expect(found.ids.allSatisfy { $0.hasPrefix("school|") })
        #expect(model.events.isEmpty)
    }

    @Test func aWeekIsNamedByItsMondayAndFriday() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func week(_ year: Int, _ month: Int, _ day: Int, _ locale: String = "en_US") -> String {
            let date = utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
            let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
            return HomeDayText.week(of: date, now: now, calendar: utc, locale: Locale(identifier: locale))
                // The formatter puts thin spaces around its dash.
                .replacingOccurrences(of: "\u{2009}", with: " ")
        }
        #expect(week(2026, 9, 9) == "September 7 – 11")
        // A weekend's is the week before it.
        #expect(week(2026, 9, 13) == "September 7 – 11")
        #expect(week(2026, 12, 31) == "December 28, 2026 – January 1, 2027")
        #expect(week(2026, 9, 9, "ru_RU").contains("сентября"))
    }
}

private final class Rows {
    var ids: Set<String> = []
    var cards: [UUID: SchoolDayFrame] = [:]
}

private struct NoToDoLists: HAToDoLink {
    func toDoLists() async throws -> [HAToDoList] { [] }
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> { AsyncStream { $0.finish() } }
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {}
}

extension SchoolHomeTests {
    @Test func everyoneCanCompareTheDayWithoutChangingTheAgenda() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        var picks = 0
        try await Self.hosted(Self.everyone { picks += 1 }, CGSize(width: 1024, height: 768)) { view in
            @MainActor func rows() -> [String] {
                Self.labels(in: view).filter { $0.contains("Dentist") || $0.contains("Lunch with Anna") }
            }
            let before = rows()
            #expect(!before.isEmpty)
            let compare = try #require(Self.element("Time together", in: view))
            #expect(compare.accessibilityActivate())
            #expect(try await comesTrue { Self.cardIsOpen(in: view) })
            #expect(rows() == before)

            let done = try #require(Self.element("Done", in: view))
            #expect(done.accessibilityActivate())
            #expect(try await comesTrue { !Self.cardIsOpen(in: view) })
            #expect(rows() == before)
            #expect(picks == 0)
        }
    }

    /// Home shows no banner over its message cards, so they stay beside the card.
    @Test func messagesStayWhileComparing() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        var messages = PanelMessages()
        for text in ["Dinner is ready", "Water under the sink"] {
            messages.receive(title: nil, message: text, tag: nil, at: Date())
        }
        try await Self.hosted(Self.everyone(messages: messages.all), CGSize(width: 1024, height: 768)) { view in
            let compare = try #require(Self.element("Time together", in: view))
            #expect(compare.accessibilityActivate())
            #expect(try await comesTrue { Self.cardIsOpen(in: view) })
            #expect(try await comesTrue(within: 3) {
                Self.labels(in: view).contains { $0.contains("Water under the sink") }
            })
        }
    }

    private static func everyone(messages: [PanelMessage] = [], picked: @escaping () -> Void = {}) -> GlanceContent {
        let now = Calendar.current.startOfDay(for: Date())
        let events = SampleEvents.events(in: DateInterval(start: now, duration: 86_400), now: now, calendar: .current)
        return GlanceContent(
            now: now, access: .granted, days: Agenda.days(events, now: now, count: 1, calendar: .current),
            calendar: .current, family: FamilySample.family, countdowns: [], tapMember: { _ in picked() },
            messages: messages
        )
    }

    private static func labels(in view: UIView) -> [String] {
        AccessibilityTree.elements(in: view).compactMap(\.accessibilityLabel)
    }

    private static func element(_ key: String.LocalizationValue, in view: UIView) -> NSObject? {
        let name = String(localized: key, bundle: .app, locale: .app)
        return AccessibilityTree.elements(in: view).first { $0.accessibilityLabel == name }
    }

    private static func cardIsOpen(in view: UIView) -> Bool {
        element("Includes shared plans and school", in: view) != nil
    }
}

extension SchoolHomeTests {
    /// Where the line has no room for the bell too, the storm stays.
    @Test(arguments: [540, 300] as [CGFloat])
    func stormAtDismissalKeepsItsName(width: CGFloat) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let next = try #require(Self.school().next.first)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(4 * 3600)
        let report = WeatherReport(now: .init(temperature: 8, condition: .clear), hours: [
            .init(date: end, temperature: 6, condition: .thunderstorm)
        ], days: [], provider: .sample, fetchedAt: start)
        let line = SchoolSummary(students: [next], named: true,
                                 walks: [next.id: DateInterval(start: start, end: end)],
                                 forecast: HomeForecastTrack(report, now: start, calendar: .current),
                                 age: .fresh, now: start)
        try await Self.hosted(line, CGSize(width: width, height: 60)) { view in
            let labels = AccessibilityTree.elements(in: view).compactMap(\.accessibilityLabel)
            #expect(labels.contains { $0.contains(WeatherCondition.thunderstorm.title) })
        }
    }
}
