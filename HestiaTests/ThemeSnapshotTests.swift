import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Draws Ambient, Glance, Night and the Calendar pages in every theme at the
/// wall iPad's size (1024 × 768 points) with the sample calendar at 14:35; the
/// `rail-` pictures are Active's screens beside the navigation rail (#49),
/// where Frame's Calendar views are also drawn (#53). Frame's Home (#50) is
/// drawn with an event on, the next one later today or tomorrow, no events,
/// calendars not read yet, calendars off and no weather. That every
/// one draws without a crash is all these check. With
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` set for `xcodebuild test`, the
/// pictures are written there for review; run with `-testLanguage ru` for the
/// Russian ones.
@MainActor
struct ThemeSnapshotTests {
    private static let size = CGSize(width: 1024, height: 768)
    /// A newer iPad's landscape, for the `-wide` pictures (#105).
    private static let wide = CGSize(width: 1194, height: 834)

    private static var now: Date {
        Calendar.current.date(bySettingHour: 14, minute: 35, second: 0, of: .now)!
    }

    /// A week whose title names two months, the longest the header has (#44).
    private static var acrossMonths: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 14, minute: 35))!
    }

    private static func days(_ count: Int) -> [AgendaDay] {
        Agenda.days(GlanceSample.events, now: now, count: count, calendar: .current)
    }

    nonisolated static let names = [
        "frame-glance", "frame-glance-now", "frame-glance-tomorrow", "frame-glance-tomorrow-afternoon", "frame-glance-no-events",
        "frame-glance-not-read-yet", "frame-glance-calendars-off", "frame-glance-no-weather",
        "frame-glance-note-windy-rain", "frame-glance-note-rain-to-snow", "frame-glance-note-out-of-date",
        "frame-glance-note-no-hours", "frame-note-ambient-size", "rail-frame-note-rain-to-snow",
        "frame-glance-countdown", "frame-glance-countdown-today", "frame-glance-countdown-no-weather",
        "frame-glance-busy", "rail-frame-today-busy", "rail-frame-today-over", "frame-night", "paper-glance", "paper-night",
        "dial-glance", "dial-night", "paper-glance-calendars-off", "dial-glance-calendars-off",
        "frame-day", "frame-three-days", "frame-week", "frame-week-across-months", "frame-month",
        "frame-event-card", "frame-event-card-all-day", "paper-day", "paper-week", "paper-month",
        "dial-three-days", "dial-week", "dial-month", "frame-calendar-off", "paper-calendar-off", "dial-calendar-off",
        "frame-week-family", "frame-three-days-filtered", "paper-week-filtered", "dial-three-days-filtered",
        "frame-month-filtered", "frame-person", "frame-person-big", "paper-person", "paper-person-big",
        "dial-person", "dial-person-big", "paper-person-big-all-done", "dial-person-big-chores",
        "frame-person-big-long-list",
        "frame-week-overlaps", "frame-three-days-overlaps", "paper-week-overlaps", "dial-week-overlaps",
        "rail-frame-week-overlaps", "rail-frame-three-days-overlaps", "rail-paper-week-overlaps",
        "rail-dial-week-overlaps", "frame-week-stack-card", "paper-week-stack-card", "dial-week-stack-card",
        "frame-week-all-day", "frame-week-all-day-card", "paper-week-all-day-card", "dial-week-all-day-card",
        "frame-house", "frame-house-long-names", "frame-house-no-areas", "frame-house-empty",
        "rail-frame-today", "rail-frame-today-now", "rail-frame-today-no-events",
        "rail-frame-open-today", "rail-frame-open-page-long", "rail-frame-open-week", "rail-frame-open-house",
        "rail-frame-day", "rail-frame-three-days", "rail-frame-week",
        "rail-frame-event-card",
        "rail-frame-week-across-months", "rail-frame-month", "rail-frame-house", "rail-frame-house-signed-out",
        "rail-frame-person-big-long-list", "rail-paper-today", "rail-paper-week", "rail-paper-month",
        "rail-dial-today", "rail-dial-week", "rail-dial-month",
        "rail-paper-week-across-months", "rail-dial-week-across-months",
        "paper-glance-no-weather", "dial-glance-no-weather", "paper-glance-stale", "dial-glance-stale",
        "frame-glance-members-0", "frame-glance-members-1", "frame-glance-members-4", "frame-glance-members-8",
        "frame-glance-members-chores-done", "rail-frame-today-members-4", "rail-frame-today-members-8",
        "rail-frame-today-members-long", "frame-glance-messages", "rail-frame-today-messages", "frame-person-big-now", "rail-frame-person-big",
        "frame-person-big-stars", "frame-person-big-goal-reached", "rail-frame-today-picked-stars",
        "frame-page-bare", "frame-page-bare-wide", "frame-page-long", "rail-frame-page-long", "frame-page-long-wide",
        "frame-glance-members-4-wide", "rail-frame-today-members-8-wide",
        "frame-glance-empty-missing", "frame-glance-empty-offline", "rail-frame-today-old", "rail-frame-week-missing",
        "rail-frame-month-checking", "frame-calendar-offline", "paper-day-missing", "dial-week-old",
        "frame-person-no-calendars", "frame-glance-no-calendars",
        "frame-person-missing", "frame-person-big-missing", "paper-glance-missing", "dial-glance-old",
        "frame-day-tomorrow", "rail-frame-day-yesterday", "rail-frame-day-new-year", "frame-day-empty", "frame-day-checking",
        "rail-frame-day-picked", "frame-day-picked-wide", "rail-frame-today-picked-none",
    ] + ["paper", "dial"].flatMap { theme in
        ["house", "house-long-names", "house-empty"].map { "\(theme)-\($0)" }
            + ["rail-\(theme)-house", "rail-\(theme)-house-signed-out"]
    } + themedNames + homeStates.flatMap { state in ["paper", "dial"].flatMap { ["\($0)-home-\(state)", "rail-\($0)-home-\(state)"] } }

    /// Paper's and Dial's Home (#80): the family with chores left or all done,
    /// none, eight, a countdown, one on its day, no Home Assistant, no cards,
    /// and busy days that run out of room.
    nonisolated static let homeStates = [
        "full", "chores-done", "members-0", "members-8", "no-home-assistant", "countdown-today", "no-cards", "busy",
    ]

    /// More of what the page can hold, in Paper and Dial.
    nonisolated static let themedStates = [
        "lessons", "lessons-chores", "lessons-evening", "lessons-two", "lessons-week", "lanes-eight", "scale-moved", "scale-off", "page-long",
        "open", "event-card", "day", "three-days", "week-now", "month-filtered",
    ]
    nonisolated static let themedNames = ["paper", "dial"].flatMap { theme in themedStates.map { "rail-\(theme)-\($0)" } }

    private static var themed: [(String, AnyView)] {
        let mila = FamilySample.mila
        let holiday = [("Summer holiday", 17)]
        return [Theme.paper, .dial].flatMap { theme in
            let today: [(String, AnyView)] = [
                ("lessons", school(nil, 10, 10, countdowns: holiday, theme: theme)),
                ("lessons-chores", school(
                    mila, messages: messages, chores: true, stars: ChoreStars(banked: 11, today: 1, goal: 20, reward: "Cinema"), theme: theme
                )),
                ("lessons-evening", school(nil, 20, countdowns: holiday, messages: messages, theme: theme)),
                ("lessons-two", school(family: FamilySample.school([FamilySample.dad]), countdowns: holiday, theme: theme)),
                ("lessons-week", school(mila, week: true, theme: theme)),
                ("lanes-eight", school(family: eight, at: (10, 40), theme: theme)),
                ("scale-moved", school(at: (10, 40), selected: "Work", theme: theme)),
                ("scale-off", school(mila, at: (12, 30), scale: false, theme: theme)),
                ("page-long", longPage(theme)),
            ]
            let days: [(String, AnyView)] = [
                ("event-card", card(.week, "Swimming", theme: theme)), ("day", family(theme, .day)), ("three-days", family(theme, .threeDays)),
                ("week-now", family(theme, .week)), ("month-filtered", family(theme, .month, filter: mila)),
            ]
            let open = rail(.today, home(at: now, members: MemberSample.tiles(4), theme: theme), theme: theme, actions: [
                .timeScale(isOpen: true) {}, .schoolWeek(isOpen: false) {},
            ])
            return today.map { ("rail-\(theme.rawValue)-\($0.0)", rail(.today, $0.1, theme: theme)) }
                + days.map { ("rail-\(theme.rawValue)-\($0.0)", rail(.calendar, $0.1, theme: theme)) }
                + [("rail-\(theme.rawValue)-open", open)]
        }
    }

    /// Belgrade in Frame's header (#115), in every light and weather.
    nonisolated static let headerStates = [
        "dawn", "day", "dusk", "night", "overcast", "rain", "snow", "wind", "west", "crescent", "fog", "partial", "stale", "night-rain", "night-snow", "night-many",
        // The seasons in the wind (#151).
        "petals", "leaves", "leaves-dusk", "lying-snow", "night-lying-snow",
    ]
    nonisolated static let headerNames = headerStates.flatMap { ["frame-header-\($0)", "frame-header-\($0)-wide", "paper-header-\($0)", "dial-header-\($0)"] }
        + ["rail-frame-header-night"]

    /// Home with the header's state: the sample sunrise is 7:21, the sunset 16:02.
    private static func header(_ state: String, theme: Theme = .frame) -> AnyView {
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
        }
        let time = switch state {
        case "dawn": at(7, 35)
        case "dusk": at(15, 50)
        case "petals": Calendar.current.date(from: DateComponents(year: 2027, month: 6, day: 15, hour: 11, minute: 20))!
        case "leaves": Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 11, minute: 20))!
        case "leaves-dusk": Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 15, minute: 50))!
        case _ where state.hasPrefix("night"): at(21, 40)
        // Going down in the west an evening after the new moon (#149).
        case "crescent": Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 19, minute: 30))!
        default: at(11, 20)
        }
        var report = SampleWeather.report(now: time)
        report.now.isDaylight = !state.hasPrefix("night") && state != "crescent"
        var age: WeatherRefresh.Age?
        func turn(_ condition: WeatherCondition, _ cover: Double, _ temperature: Double = 6) {
            report.now.condition = condition
            report.now.cloudCover = cover
            report.now.temperature = temperature
        }
        switch state {
        case "dawn", "dusk": turn(.partlyCloudy, 0.35)
        case "day": turn(.clear, 0.1, 21)
        case "night", "night-many": turn(.partlyCloudy, 0.25, 17)
        case "overcast": turn(.cloudy, 1)
        case "rain", "night-rain": turn(.rain, 0.95)
        case "snow", "night-snow": turn(.snow, 0.95, -3)
        case "wind":
            turn(.windy, 0.5)
            report.now.wind = WeatherWind(speed: 14, gust: 21)
        case "west":
            turn(.rain, 0.9)
            report.now.wind = WeatherWind(speed: 12, gust: 19, direction: 280)
        case "petals":
            turn(.partlyCloudy, 0.4, 24)
            report.now.wind = WeatherWind(speed: 9, gust: 14, direction: 100)
        case "leaves", "leaves-dusk":
            turn(.partlyCloudy, 0.4, 6)
            report.now.wind = WeatherWind(speed: 10, gust: 16, direction: 280)
        case "lying-snow", "night-lying-snow":
            turn(.partlyCloudy, 0.4, -4)
            report.now.wind = WeatherWind(speed: 8, gust: 13, direction: 100)
            report.hours = (2...5).reversed().map {
                HourForecast(date: time.addingTimeInterval(Double($0) * -3600), temperature: -4, condition: .snow, precipitationAmount: 1)
            } + report.hours
        case "crescent": turn(.clear, 0.1, 2)
        case "fog": turn(.fog, 0.8)
        // No sun, wind or clouds from the source, and a sky Hestia doesn't know.
        case "partial":
            report.now = WeatherNow(temperature: 6, condition: .unknown)
            report.hours = []
            report.days = []
        case "stale":
            report = SampleWeather.report(now: at(8))
            report.now.condition = .rain
            report.hours = []
            age = .hours(3)
        default: break
        }
        return home(at: time, members: MemberSample.tiles(state == "night-many" ? 8 : 4), report: report, weatherAge: age, theme: theme)
    }

    /// An Active screen as `RootView` lays it out.
    private static func rail(
        _ selected: PanelScreen, _ screen: AnyView, theme: Theme = .frame, open: Bool = false,
        actions: [RailAction] = []
    ) -> AnyView {
        AnyView(RailLayout(
            rail: PanelRail(selected: selected, show: { _ in }, openSettings: {}, theme: theme, actions: actions),
            menuOpen: open || !actions.isEmpty
        ) { screen })
    }

    private static var today: AnyView { home(at: now) }

    /// Frame's Home at `time`, with the sample family; `events: false` for
    /// calendars with nothing in them.
    private static func home(
        at time: Date, events: Bool = true, access: CalendarAccess = .granted, weather: Bool = true,
        coverage: ScheduleCoverage = .confirmed, countdowns: [Countdown] = [], members: [MemberTile] = [],
        sample: [CalendarEvent]? = nil, messages: [PanelMessage] = [], filter: UUID? = nil, chores: PersonToDo? = nil,
        report: WeatherReport? = nil, weatherAge: WeatherRefresh.Age? = nil, day offset: Int = 0, scale: Bool = true,
        theme: Theme = .frame
    ) -> AnyView {
        let shown = FamilySample.family.events(events ? sample ?? GlanceSample.events : [], for: filter)
        let day = Calendar.current.date(byAdding: .day, value: offset, to: time)!
        return AnyView(GlanceContent(
            now: time, access: access, coverage: coverage,
            days: Agenda.days(shown, from: day, count: 1, now: time, calendar: .current),
            calendar: .current,
            weather: weather ? report ?? SampleWeather.report(now: time) : nil, weatherAge: weatherAge,
            family: FamilySample.family, members: members, countdowns: countdowns, filter: filter, chores: chores,
            openWeather: {}, timeline: scale ? HomeTimeline(
                events ? sample ?? GlanceSample.events : [], family: FamilySample.family, member: filter,
                around: day, calendar: .current
            ) { _, _ in access == .granted ? coverage : .off } : nil,
            messages: messages
        ).environment(\.pageLook, PageLook(theme)).environment(\.calendarScrolls, false))
    }

    /// Frame's Home for a student (#109) on Friday 11 September 2026, before
    /// the shift changes: the lessons start at 9 and the dentist overlaps the
    /// second one.
    private static func school(
        _ filter: FamilyMember? = nil, _ hour: Int = 8, _ minute: Int = 20, day offset: Int = 0, week: Bool = false,
        family: Family = FamilySample.school(), access: CalendarAccess = .granted, coverage: ScheduleCoverage = .confirmed,
        countdowns: [(String, Int)] = [], messages: [PanelMessage] = [], chores: Bool = false,
        at cursor: (hour: Int, minute: Int)? = nil, selected: String? = nil, missing: Int? = nil, scale: Bool = true,
        items: [HAToDoItem] = Array(FamilySample.items.prefix(3)), stars: ChoreStars? = nil,
        // A member whose calendar couldn't be read (#113).
        unread: FamilyMember? = nil, theme: Theme = .frame,
        forecast: ((inout WeatherReport, _ lastBell: Date) -> Void)? = nil
    ) -> AnyView {
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
        }
        func event(_ title: String, _ start: Date, _ who: SampleEvents.Person, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(
                id: title, title: title, start: start, end: start.addingTimeInterval(allDay ? 86_400 : 3000), isAllDay: allDay,
                calendarID: who.entityID, calendarTitle: who.name, color: who.color, location: allDay ? nil : "Town hall"
            )
        }
        let events = access == .denied ? [] : [
            event("Bake sale", at(11, 0), SampleEvents.mila, allDay: true),
            event("Dentist", at(11, 10), SampleEvents.mila), event("Yoga", at(11, 18), SampleEvents.mum),
            event("Swimming", at(12, 11), SampleEvents.mila), event("Football", at(14, 17), SampleEvents.mila),
            event("Team call", at(14, 10), SampleEvents.dad),
        ] + (selected == nil ? [] : [event("Work", at(11, 10, 30), SampleEvents.dad)])
        let now = at(11, hour, minute)
        let day = calendar.date(byAdding: .day, value: offset, to: now)!
        let member = family.member(filter?.id)?.id
        let moment = cursor.map { at(11 + offset, $0.hour, $0.minute) }
        var report = SampleWeather.report(now: now)
        let lessons = family.lessons(on: at(11, 0), for: FamilySample.mila.id, calendar: calendar)
        forecast?(&report, lessons.map(\.end).max() ?? now)
        return AnyView(GlanceContent(
            now: now, access: access,
            coverage: coverage.joined(with: family.schoolCoverage(for: member)),
            days: HomeLayout.days(
                events, family: family, member: member, browsed: offset == 0 && moment == nil ? nil : day, now: now, calendar: calendar
            ),
            calendar: calendar, weather: report, family: family,
            members: family.members.map { MemberTile(member: $0) },
            countdowns: countdowns.map { title, days in
                Countdown(title: title, day: CountdownDay(year: 2026, month: 9, day: 11 + days), emoji: "🏖")
            },
            filter: member,
            chores: chores ? PersonToDo(items: items, status: nil, pending: [], canTick: true, stars: stars) : nil,
            openWeather: {}, showsSchoolWeek: week,
            // `missing`: a day whose plans aren't all known.
            timeline: !scale || week ? nil : HomeTimeline(
                events, family: family, member: member, around: day, calendar: calendar
            ) { owner, range in
                if access == .denied { return .off }
                if missing.map({ at($0, 0) }) == range.start { return .checking }
                if let unread, owner == .member(unread.id) {
                    return ScheduleCoverage(parts: [.init(name: unread.name, standing: .missing)])
                }
                return .confirmed
            },
            moment: moment, selected: selected, messages: messages
        ).environment(\.pageLook, PageLook(theme)).environment(\.calendarScrolls, false))
    }

    /// Mila's page on the same Friday.
    private static func schoolPage(
        _ member: FamilyMember, family: Family = FamilySample.school([FamilySample.dad])
    ) -> AnyView {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 11, hour: 8, minute: 20))!
        return AnyView(
            PersonPage(
                shown: FamilySample.person(member, now: now, calendar: .current, family: family),
                look: .of(.frame)
            ).environment(\.calendarScrolls, false)
        )
    }

    /// Long subjects, twelve lessons, and a student without a calendar.
    private static var longSchool: Family {
        var family = Family(members: [FamilySample.mum, FamilyMember(
            id: FamilySample.mila.id, name: "Александра-Константина", color: 2, picture: .default
        )])
        let periods = (0..<12).map { index in
            SchoolPeriod(
                start: TimeOfDay(hour: 8 + index, minute: 0), end: TimeOfDay(hour: 8 + index, minute: 45),
                subjects: Array(repeating: index.isMultiple(of: 3) ? "Introduction to astronomy and navigation" : "Pottery", count: 5)
            )
        }
        family.setTimetable(
            SchoolTimetable(first: periods, second: periods.map {
                SchoolPeriod(start: $0.start, end: $0.end, subjects: $0.subjects)
            }, referenceWeek: CountdownDay(year: 2026, month: 9, day: 7)),
            for: FamilySample.mila.id
        )
        return family
    }

    /// Every icon a subject can have, five a day.
    private static let subjects: Family = {
        let names = [
            "Математика", "Русский язык", "Литература", "Английский язык", "Физкультура", "Окружающий мир", "Музыка",
            "ИЗО", "Технология", "Информатика", "История", "География", "Физика", "Химия", "Геометрия",
            "Обществознание", "Астрономия", "Шахматы", "Танцы", "Плавание", "Театр", "Черчение", "Science",
            "Классный час", "Обед",
        ]
        let periods = (0..<5).map { row in
            SchoolPeriod(
                start: TimeOfDay(hour: 8 + row, minute: 0), end: TimeOfDay(hour: 8 + row, minute: 45),
                subjects: Array(names[(row * 5)..<(row * 5 + 5)])
            )
        }
        var family = FamilySample.school()
        family.setTimetable(
            SchoolTimetable(first: periods, referenceWeek: CountdownDay(year: 2026, month: 9, day: 7)),
            for: FamilySample.mila.id
        )
        return family
    }()

    /// Mila is off from that Friday, dad's own timetable goes on.
    private static func holidays(from first: Int) -> Family {
        var family = FamilySample.school([FamilySample.dad])
        var timetable = family.timetables[FamilySample.mila.id]!
        timetable.holidays = [SchoolHoliday(
            name: "Autumn holidays", first: CountdownDay(year: 2026, month: 9, day: first),
            last: CountdownDay(year: 2026, month: 9, day: 20)
        )]
        family.setTimetable(timetable, for: FamilySample.mila.id)
        return family
    }

    /// As many lanes as there can be: the sample family and five more.
    private static var eight: Family {
        var family = FamilySample.school()
        family.members += (4...8).map {
            FamilyMember(name: "Person \($0)", color: $0 - 1, picture: .default, calendars: ["calendar.person\($0)"])
        }
        return family
    }

    nonisolated static let schoolNames = [
        "rail-frame-school-everyone", "frame-school-everyone-now", "rail-frame-school-student",
        "rail-frame-school-student-chores", "rail-frame-school-monday", "frame-school-monday-wide",
        "rail-frame-school-yesterday", "rail-frame-school-saturday", "rail-frame-school-evening",
        "rail-frame-school-calendars-off", "rail-frame-school-offline", "rail-frame-school-full-side",
        "rail-frame-school-two-students", "rail-frame-school-long", "rail-frame-school-week", "frame-school-week-wide",
        "rail-frame-school-subjects", "rail-frame-school-week-subjects", "rail-frame-school-person-subjects", "rail-frame-school-holiday", "rail-frame-school-week-holiday", "rail-frame-school-week-holiday-whole",
        "rail-frame-school-week-next", "rail-frame-school-week-everyone", "rail-frame-school-week-long",
        "rail-frame-school-person-big", "rail-frame-school-person", "rail-frame-open-school-day",
        "rail-frame-open-school-week", "rail-frame-chores-next-week", "rail-frame-chores-messages",
        "rail-frame-chores-long", "rail-frame-open-school-chores",
        "frame-lanes-unread", "rail-frame-lanes-eight", "frame-scale-live", "frame-scale-gap-wide", "frame-scale-concurrent", "frame-scale-midnight",
        "rail-frame-scale-after-last", "frame-scale-empty", "frame-scale-missing", "frame-scale-off", "rail-frame-open-scale",
        "rail-frame-forecast-school-rain", "frame-forecast-past", "frame-forecast-sparse", "frame-forecast-short",
        "frame-forecast-off-tomorrow", "frame-forecast-off-past", "frame-forecast-off-short",
    ]

    /// Rain from the last bell of the sample Friday, for two hours.
    private static func rainAtTheBell(_ report: inout WeatherReport, _ bell: Date) {
        report.hours = report.hours.map { hour in
            var hour = hour
            let rains = hour.date >= bell && hour.date < bell.addingTimeInterval(7200)
            hour.condition = rains ? .rain : .partlyCloudy
            hour.precipitationChance = rains ? 0.8 : 0.1
            hour.precipitationAmount = rains ? 1 : 0
            return hour
        }
    }

    /// Only the next few hours, as a short forecast gives.
    private static func short(_ report: inout WeatherReport, _: Date) {
        report.hours = Array(report.hours.prefix(7))
    }

    private static var schoolScreens: [(String, AnyView)] {
        let two = FamilySample.school([FamilySample.dad])
        let holiday = [("Summer holiday", 17)]
        let mila = FamilySample.mila
        return [
            ("rail-frame-school-everyone", rail(.today, school(countdowns: holiday))),
            // The time scale (#112): at now, in a gap, on two at once, over
            // midnight from Sunday, after the last, on a free day, by a day
            // not known whole, put away, and beside the open rail.
            ("frame-scale-live", school(nil, 10, 10)),
            ("frame-scale-gap-wide", school(mila, at: (9, 45))),
            ("frame-scale-concurrent", school(at: (10, 40), selected: "Work")),
            ("frame-scale-midnight", school(mila, day: 2, at: (23, 10))),
            ("rail-frame-scale-after-last", rail(.today, school(mila, at: (21, 0)))),
            // The forecast on the scale (#116): rain from the last bell, a
            // past day, every third hour, a forecast that ends early, and the
            // compact strip with the scale put away.
            ("rail-frame-forecast-school-rain", rail(.today, school(mila, at: (12, 30), forecast: rainAtTheBell))),
            ("frame-forecast-past", school(mila, day: -1, at: (12, 0))),
            ("frame-forecast-sparse", school(mila, forecast: { report, _ in
                report.hours = report.hours.enumerated().filter { $0.offset.isMultiple(of: 3) }.map(\.element)
            })),
            ("frame-forecast-short", school(mila, forecast: short)),
            ("frame-forecast-off-tomorrow", school(mila, day: 1, scale: false)),
            ("frame-forecast-off-past", school(mila, day: -1, scale: false)),
            ("frame-forecast-off-short", school(mila, scale: false, forecast: short)),
            ("frame-scale-empty", school(FamilySample.dad, day: 2)),
            // Household lanes (#113): a calendar unread, and eight members.
            ("frame-lanes-unread", school(at: (10, 40), unread: FamilySample.dad)),
            ("rail-frame-lanes-eight", rail(.today, school(family: eight, at: (10, 40)))),
            ("frame-scale-missing", school(mila, day: 1, missing: 13)),
            ("frame-scale-off", school(mila, at: (12, 30), scale: false)),
            ("rail-frame-open-scale", rail(.today, school(mila, at: (9, 20)), actions: [
                .timeScale(isOpen: true) {}, .schoolWeek(isOpen: false) {},
            ])),
            ("frame-school-everyone-now", school(nil, 10, 10)),
            ("rail-frame-school-student", rail(.today, school(mila))),
            ("rail-frame-school-student-chores", rail(.today, school(mila, chores: true))),
            ("rail-frame-school-monday", rail(.today, school(mila, day: 3))),
            ("frame-school-monday-wide", school(mila, day: 3)),
            // Friday's lessons and the day before's, seen when they are over.
            ("rail-frame-school-yesterday", rail(.today, school(mila, 20, day: -2))),
            ("rail-frame-school-saturday", rail(.today, school(mila, day: 1))),
            ("rail-frame-school-evening", rail(.today, school(nil, 20, countdowns: holiday))),
            ("rail-frame-school-calendars-off", rail(.today, school(mila, access: .denied, coverage: .off))),
            ("rail-frame-school-offline", rail(.today, school(
                nil, coverage: ScheduleCoverage(parts: [.init(name: "Family", standing: .missing)]), countdowns: holiday
            ))),
            ("rail-frame-school-full-side", rail(.today, school(countdowns: holiday, messages: messages))),
            ("rail-frame-school-two-students", rail(.today, school(family: two, countdowns: holiday, messages: messages))),
            ("rail-frame-school-long", rail(.today, school(family: longSchool, countdowns: holiday, messages: messages))),
            ("rail-frame-school-week", rail(.today, school(mila, week: true))),
            ("frame-school-week-wide", school(mila, week: true)),
            ("rail-frame-school-subjects", rail(.today, school(mila, family: subjects))),
            ("rail-frame-school-week-subjects", rail(.today, school(mila, week: true, family: subjects))),
            ("rail-frame-school-person-subjects", rail(.today, schoolPage(mila, family: subjects))),
            ("rail-frame-school-holiday", rail(.today, school(family: holidays(from: 11)))),
            ("rail-frame-school-week-holiday", rail(.today, school(mila, week: true, family: holidays(from: 10)))),
            ("rail-frame-school-week-holiday-whole", rail(.today, school(week: true, family: holidays(from: 7)))),
            ("rail-frame-school-week-next", rail(.today, school(mila, day: 7, week: true))),
            ("rail-frame-school-week-everyone", rail(.today, school(week: true, family: two))),
            ("rail-frame-school-week-long", rail(.today, school(week: true, family: longSchool))),
            ("rail-frame-school-person-big", rail(.today, schoolPage(mila))),
            ("rail-frame-school-person", rail(.today, schoolPage(FamilySample.dad))),
            ("rail-frame-open-school-day", rail(
                .today, school(countdowns: holiday), actions: [.schoolWeek(isOpen: false) {}]
            )),
            ("rail-frame-chores-next-week", rail(.today, school(mila, day: 3, chores: true))),
            ("rail-frame-chores-messages", rail(.today, school(
                mila, messages: messages, chores: true,
                stars: ChoreStars(banked: 11, today: 1, goal: 20, reward: "Cinema")
            ))),
            ("rail-frame-chores-long", rail(.today, school(mila, chores: true, items: FamilySample.longList))),
            ("rail-frame-open-school-chores", rail(
                .today, school(mila, chores: true), actions: [.schoolWeek(isOpen: false) {}]
            )),
            ("rail-frame-open-school-week", rail(
                .today, school(mila, week: true), actions: [.schoolWeek(isOpen: true) {}]
            )),
        ]
    }

    /// Frame's Home with `count` members along the foot (#78).
    private static func members(_ count: Int, chores: ChoreProgress? = ChoreProgress(done: 1, total: 3)) -> AnyView {
        home(at: now, members: MemberSample.tiles(count, chores: chores))
    }

    /// Home Assistant's messages on the right (#90): four, so three cards
    /// and a count; the newest from a minute ago, the oldest from yesterday.
    private static var messages: [PanelMessage] {
        var messages = PanelMessages()
        let sent: [(String?, String, TimeInterval)] = [
            (nil, "Bins out tonight: recycling and garden waste", -26 * 3600),
            ("Front door", "Parcel delivered", -3 * 3600),
            ("Washing machine", "Washing done. Hang it up before dinner, please!", -20 * 60),
            ("Kitchen", "Dinner is ready", -60),
        ]
        for (title, message, ago) in sent {
            messages.receive(title: title, message: message, tag: nil, at: now.addingTimeInterval(ago))
        }
        return messages.all
    }

    /// Names and zones too long for their buttons.
    private static var longMembers: AnyView {
        let tiles = MemberSample.tiles(4).enumerated().map { index, tile in
            var member = tile.member
            if index == 0 { member.name = "Alexandra-Konstantina" }
            let place: PersonPlace? = index == 1 ? .zone("Grandma and Grandpa's summer house") : tile.place
            return MemberTile(member: member, place: place, chores: tile.chores)
        }
        return home(at: now, members: tiles)
    }

    /// Eight people with a long name, long titles and places, a countdown and
    /// messages: the most the page holds.
    private static func longPage(_ theme: Theme = .frame) -> AnyView {
        var tiles = MemberSample.tiles(8)
        var member = tiles[0].member
        member.name = "Александра-Константина"
        tiles[0] = MemberTile(member: member, place: tiles[0].place, chores: tiles[0].chores)
        return home(
            at: now, countdowns: [countdown("A very long summer holiday at the sea with the grandparents", in: 170, emoji: "🏖")],
            members: tiles, sample: busy, messages: messages, theme: theme
        )
    }

    /// A countdown `days` after today, as Settings would keep it.
    private static func countdown(_ title: String, in days: Int, emoji: String? = nil) -> Countdown {
        let date = Calendar.current.date(byAdding: .day, value: days, to: now)!
        return Countdown(title: title, day: CountdownDay(date, calendar: .current), emoji: emoji)
    }

    /// Swimming is on (16:30–17:30).
    private static var duringSwimming: Date {
        Calendar.current.date(bySettingHour: 16, minute: 50, second: 0, of: .now)!
    }

    /// This morning's event is over and the next is tomorrow at 19:00 (#79).
    private static var nextIsTomorrow: [CalendarEvent] {
        func event(_ title: String, day: Int, hour: Int) -> CalendarEvent {
            let midnight = Calendar.current.startOfDay(for: now)
            let date = Calendar.current.date(byAdding: .day, value: day, to: midnight)!
            let start = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: date)!
            return CalendarEvent(
                id: title, title: title, start: start, end: start.addingTimeInterval(3600), isAllDay: false,
                calendarID: "home", color: EventColor(red: 0.9, green: 0.2, blue: 0.5)
            )
        }
        return [event("Dentist", day: 0, hour: 9), event("Capoeira", day: 1, hour: 19)]
    }

    /// A morning of finished events, more to come today and a full tomorrow.
    private static var busy: [CalendarEvent] {
        GlanceSample.events + [0, 1].flatMap { day in
            [8, 9, 10, 11, 12, 15, 17, 18, 20].map { hour in
                let midnight = Calendar.current.date(byAdding: .day, value: day, to: Calendar.current.startOfDay(for: now))!
                let start = Calendar.current.date(bySettingHour: hour, minute: 15, second: 0, of: midnight)!
                return CalendarEvent(
                    id: "busy-\(day)-\(hour)", title: "Parent and teacher meeting at the school", start: start,
                    end: start.addingTimeInterval(1800), isAllDay: false,
                    calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8), location: "School hall"
                )
            }
        }
    }

    /// A day gone by, every event of it over.
    private static var yesterday: [CalendarEvent] {
        busy.map { event in
            var event = event
            event.start = Calendar.current.date(byAdding: .day, value: -1, to: event.start)!
            event.end = Calendar.current.date(byAdding: .day, value: -1, to: event.end)!
            return event
        }
    }

    /// The next day is another year's.
    private static var newYearsEve: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 14, minute: 35))!
    }

    /// Today is over; the next event is tomorrow.
    private static var lateEvening: Date {
        Calendar.current.date(bySettingHour: 21, minute: 40, second: 0, of: .now)!
    }

    /// The sample weather, changed hour by hour and day by day.
    private static func weather(
        noHours: Bool = false,
        hours: (inout HourForecast) -> Void = { _ in },
        days: (inout DayForecast) -> Void = { _ in }
    ) -> WeatherReport {
        var report = SampleWeather.report(now: now)
        report.hours = noHours ? [] : report.hours.map { var hour = $0; hours(&hour); return hour }
        report.days = report.days.map { var day = $0; days(&day); return day }
        return report
    }

    /// The longest advice: a hood and boots, a change of kind and strong wind.
    private static func stormy(_ kind: WeatherCondition, then: WeatherCondition) -> WeatherReport {
        var report = weather { hour in
            let wet = hour.date > now.addingTimeInterval(2 * 3600)
            hour.condition = hour.date > now.addingTimeInterval(5 * 3600) ? then : wet ? kind : .cloudy
            hour.temperature = -1
            hour.wind = WeatherWind(speed: 9, gust: wet ? 18 : 10)
        }
        report.now.wind = WeatherWind(speed: 8, gust: 10)
        return report
    }

    /// The sample weather as kept since `hours` ago, without rain in it.
    private static func old(hours: Double) -> WeatherReport {
        var report = weather { $0.condition = .cloudy; $0.precipitationChance = 0; $0.precipitationAmount = 0 }
        report.fetchedAt = now.addingTimeInterval(-hours * 3600)
        return report
    }

    /// Day line (#146, #147) in each theme, as it opens and where a finger took it.
    nonisolated static let dayLineStates = [
        "now", "evening", "night", "crescent", "tomorrow", "summary", "snow", "wind", "dry", "no-hours", "ends", "old", "off", "loading", "rail",
    ]
    nonisolated static let dayLineNames = Theme.allCases.flatMap { theme in
        dayLineStates.map { "\(theme.rawValue)-dayline-\($0)" } + ["now", "snow"].map { "\(theme.rawValue)-dayline-\($0)-wide" }
    }

    private static let dayLines = Dictionary(uniqueKeysWithValues:
        Theme.allCases.flatMap { theme in
            dayLineStates.flatMap { state in
                let name = "\(theme.rawValue)-dayline-\(state)"
                return [(name, dayLine(state, theme: theme)), ("\(name)-wide", dayLine(state, theme: theme))]
            }
        }
    )

    /// Columns (#148) in each theme.
    nonisolated static let columnsStates = [
        "now", "part", "tomorrow", "tomorrow-part", "summary", "ends", "snow", "snow-part", "storm", "small-hours", "no-hours", "old", "rail",
    ]
    nonisolated static let columnsNames = Theme.allCases.flatMap { theme in
        columnsStates.map { "\(theme.rawValue)-columns-\($0)" }
            + ["now", "tomorrow-part"].map { "\(theme.rawValue)-columns-\($0)-wide" }
    }

    private static let columns = Dictionary(uniqueKeysWithValues:
        Theme.allCases.flatMap { theme in
            columnsStates.flatMap { state in
                let name = "\(theme.rawValue)-columns-\(state)"
                return [(name, columns(state, theme: theme)), ("\(name)-wide", columns(state, theme: theme))]
            }
        }
    )

    /// Living sky (#154) in each theme: its skies, and what a day can lack.
    nonisolated static let livingSkyStates = [
        "now", "clear", "dusk", "night", "rain", "rain-night", "storm", "hail", "fog", "snow", "leaves", "summary", "no-hours", "old", "warnings", "rail",
        "amounts", "winter-night", "rain-end", "rain-middle",
    ]
    nonisolated static let livingSkyNames = Theme.allCases.flatMap { theme in
        livingSkyStates.map { "\(theme.rawValue)-sky-\($0)" } + ["now", "rain-night"].map { "\(theme.rawValue)-sky-\($0)-wide" }
    }

    private static func livingSky(_ state: String, theme: Theme) -> AnyView {
        let night = ["night", "rain-night", "winter-night"].contains(state)
        // A full Moon high at night; leaves fall in October.
        let now = switch state {
        case "night", "rain-night", "winter-night": Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 21, minute: 40))!
        case "leaves": Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 13, minute: 10))!
        default: now
        }
        var report = SampleWeather.report(now: now, hours: ["summary", "amounts", "winter-night"].contains(state) ? 48 : 150)
        var opening = DayLine.Opening()
        func all(_ condition: WeatherCondition, degrees: Double = 0, wind: WeatherWind? = WeatherWind(speed: 6, gust: 12, direction: 280)) {
            report.now.condition = condition
            report.now.temperature += degrees
            report.now.feelsLike = report.now.temperature - 4
            report.now.wind = wind
            report.now.isDaylight = !night
            report.now.cloudCover = condition == .clear ? 0.05 : 0.8
            report.hours = report.hours.map { hour in
                var hour = hour
                (hour.condition, hour.wind) = (condition, wind)
                hour.temperature += degrees
                hour.feelsLike = hour.temperature - 4
                let isWet = ![.clear, .fog, .cloudy].contains(condition)
                (hour.precipitationAmount, hour.precipitationChance) = isWet ? (2.4, 0.9) : (0, 0)
                return hour
            }
        }
        switch state {
        case "clear", "night", "leaves": all(.clear)
        case "dusk": opening.hours = 2.4
        case "rain", "rain-night": all(.rain)
        // The pointer at the last hour, and over the bars' figures (#174).
        case "rain-end":
            all(.rain)
            opening.hours = 23.8
        case "rain-middle":
            all(.rain)
            opening.hours = 19.5
        case "storm": all(.thunderstorm, wind: WeatherWind(speed: 14, gust: 24, direction: 90))
        case "hail": all(.hail)
        case "fog": all(.fog)
        case "snow": all(.snow, degrees: -16)
        // Home Assistant's: an amount and no chance.
        case "amounts":
            all(.cloudy)
            report.hours = report.hours.enumerated().map { index, hour in
                var hour = hour
                let falls = [0, 0, 0.3, 0.8, 1.4, 0.6, 0, 0, 0, 2.2, 0.2, 0, 0][index % 13]
                (hour.condition, hour.precipitationAmount, hour.precipitationChance) = (falls > 0 ? .rain : .cloudy, falls, nil)
                return hour
            }
        case "winter-night": all(.cloudy, degrees: -9, wind: WeatherWind(speed: 2, gust: 4, direction: 90))
        case "summary": opening.day = 4
        case "no-hours": report.hours = []
        case "old": report.fetchedAt = now.addingTimeInterval(-5 * 3600)
        default: break
        }
        let screen = AnyView(WeatherScreenContent(
            now: now, report: report, age: state == "old" ? .hours(5) : .fresh, isLoading: false, problems: [],
            calendar: .current, style: .livingSky, opensAt: opening,
            warnings: state == "warnings" ? SampleWarnings.warnings(now: now).upcoming(at: now) : [], close: {}
        )
        .environment(\.weatherLook, WeatherLook(theme))
        .environment(\.colorScheme, theme == .dial ? .dark : .light))
        return state == "rail" ? rail(.weather, screen, theme: theme, open: true) : screen
    }

    private static func columns(_ state: String, theme: Theme) -> AnyView {
        let time = state == "small-hours" ? Calendar.current.date(bySettingHour: 2, minute: 20, second: 0, of: now)! : now
        var report = SampleWeather.report(now: time, hours: state == "summary" ? 48 : 150)
        var opening = WeatherColumns.Opening()
        switch state {
        case "part": opening.part = 1
        case "tomorrow": opening.day = 1
        case "tomorrow-part": opening = .init(day: 1, part: 0)
        case "summary": opening.day = 4
        case "ends": report.hours = Array(report.hours.prefix(6))
        // The longest words and figures: rain turning to snow in a strong wind.
        case "snow", "snow-part", "storm":
            report.hours = report.hours.enumerated().map { index, hour in
                var hour = hour
                hour.temperature -= state != "storm" ? 16 : 0
                hour.feelsLike = hour.temperature - 6
                hour.wind = WeatherWind(speed: 12, gust: 21)
                hour.condition = state == "storm" ? .thunderstorm : (index % 12 < 5 ? .rain : .snow)
                hour.precipitationAmount = 2.4
                return hour
            }
            report.days = report.days.map { day in
                var day = day
                day.high -= state != "storm" ? 16 : 0
                day.low = day.low.map { $0 - (state != "storm" ? 16 : 0) }
                day.precipitationAmount = 57.6
                return day
            }
            opening = .init(day: 1, part: state == "snow-part" ? 1 : nil)
        // The windsock at its fullest, and the Moon.
        case "small-hours":
            report.now.wind = WeatherWind(speed: 6, gust: 12, direction: 280)
            report.now.condition = .clear
            report.now.isDaylight = false
            report.now.cloudCover = 0.1
        case "no-hours": report.hours = []
        case "old": report.fetchedAt = now.addingTimeInterval(-5 * 3600)
        default: break
        }
        let screen = AnyView(WeatherScreenContent(
            now: time, report: report, age: state == "old" ? .hours(5) : .fresh, isLoading: false, problems: [],
            calendar: .current, style: .columns, columnsOpenAt: opening, close: {}
        )
        .environment(\.weatherLook, WeatherLook(theme))
        .environment(\.colorScheme, theme == .dial ? .dark : .light))
        return state == "rail" ? rail(.weather, screen, theme: theme, open: true) : screen
    }

    private static func dayLine(_ state: String, theme: Theme) -> AnyView {
        // A young Moon going down, over a westerly (#149).
        let now = state == "crescent"
            ? Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 19, minute: 10))! : now
        var report = SampleWeather.report(now: now, hours: state == "summary" ? 48 : 150)
        var opening = DayLine.Opening()
        switch state {
        case "evening": opening.hours = 4.5
        case "night": opening.hours = 9.5
        case "tomorrow": opening = .init(day: 1, hours: 9)
        case "summary": opening.day = 4
        case "snow":
            report.hours = report.hours.map { hour in
                var hour = hour
                hour.temperature -= 14
                hour.feelsLike = hour.temperature - 6
                if hour.expected != nil { hour.condition = .snow }
                return hour
            }
            report.days = report.days.map { day in
                var day = day
                day.high -= 14
                day.low = day.low.map { $0 - 14 }
                if day.condition == .rain { day.condition = .snow }
                return day
            }
            opening = .init(day: 1, hours: 10)
        case "wind":
            for index in report.hours.indices {
                report.hours[index].wind = WeatherWind(speed: 12, gust: 18)
            }
            opening = .init(day: 2, hours: 15)
        case "dry", "crescent":
            report.now.wind = WeatherWind(speed: 6, gust: 12, direction: 280)
            report.now.condition = .clear
            report.now.isDaylight = state != "crescent"
            report.now.cloudCover = 0.1
            report.hours = report.hours.map { hour in
                var hour = hour
                (hour.condition, hour.precipitationAmount, hour.precipitationChance) = (.clear, 0, 0)
                return hour
            }
        case "no-hours": report.hours = []
        case "ends": report.hours = Array(report.hours.prefix(7))
        case "old": report.fetchedAt = now.addingTimeInterval(-5 * 3600)
        default: break
        }
        let isEmpty = state == "off" || state == "loading"
        let screen = AnyView(WeatherScreenContent(
            now: now, report: isEmpty ? nil : report, age: state == "old" ? .hours(5) : isEmpty ? nil : .fresh, isLoading: state == "loading",
            problems: state == "off" ? ["Home Assistant: Couldn't reach the weather service."] : [],
            calendar: .current, opensAt: opening, close: {}
        )
        .environment(\.weatherLook, WeatherLook(theme))
        .environment(\.colorScheme, theme == .dial ? .dark : .light))
        return state == "rail" ? rail(.weather, screen, theme: theme, open: true) : screen
    }

    private static func signedOutHouse(_ theme: Theme = .frame) -> AnyView {
        AnyView(HomeAssistantScreen(
            homeAssistant: HomeAssistantModel(session: SampleHomeAssistant.session(), web: SystemWebSignIn()),
            buttons: HAButtonsModel(link: NoLink(), store: DefaultsButtonStore()),
            dashboard: HADashboardModel(grant: { _, _ in throw CancellationError() }),
            openSettings: {},
            theme: theme
        ))
    }

    private static func homeScreen(_ theme: Theme, _ state: String) -> AnyView {
        var tiles = MemberSample.tiles(4)
        var countdowns = [countdown("Summer holiday", in: 17, emoji: "🏖")]
        var report: WeatherReport? = SampleWeather.report(now: now)
        var events = GlanceSample.events
        switch state {
        case "chores-done": tiles = MemberSample.tiles(4, chores: ChoreProgress(done: 3, total: 3))
        case "members-0": tiles = []
        case "members-8": tiles = MemberSample.tiles(8)
        // Without HA nobody has a place or chores.
        case "no-home-assistant": tiles = tiles.map { MemberTile(member: $0.member) }
        case "countdown-today": countdowns = [countdown("Mila's birthday", in: 0, emoji: "🎂")]
        case "no-cards": countdowns = []; report = nil
        case "busy":
            events += (8...19).map { hour in
                let start = Calendar.current.date(bySettingHour: hour, minute: 15, second: 0, of: now)!
                return CalendarEvent(
                    id: "busy-\(hour)", title: "Parent and teacher meeting at the school", start: start,
                    end: start.addingTimeInterval(1800), isAllDay: false,
                    calendarID: "home", color: EventColor(red: 0.2, green: 0.5, blue: 0.8)
                )
            }
        default: break
        }
        return home(
            at: now, weather: report != nil, countdowns: countdowns, members: tiles, sample: events, report: report, theme: theme
        )
    }

    /// The Calendar with the sample family's chips, filtered to `member`.
    private static func family(_ theme: Theme, _ mode: CalendarMode, filter member: FamilyMember? = nil) -> AnyView {
        let sample = CalendarSample.shown(mode, now: now, calendar: .current)
        let shown = CalendarShown(
            page: sample.page, now: now,
            events: FamilySample.family.events(sample.events, for: member?.id),
            access: .granted, calendar: .current,
            family: FamilySample.family, filter: member?.id
        )
        return AnyView(ThemedCalendar(theme: theme, shown: shown).environment(\.calendarScrolls, false))
    }

    private static func person(
        _ theme: Theme, _ member: FamilyMember, items: [HAToDoItem] = FamilySample.items, at time: Date? = nil,
        stars: ChoreStars? = nil
    ) -> AnyView {
        AnyView(
            PersonPage(shown: FamilySample.person(member, now: time ?? now, calendar: .current, items: items, stars: stars), look: .of(theme))
                .environment(\.calendarScrolls, false)
        )
    }

    /// Frame's Calendar with the card of the sample event called `title` open.
    private static func card(_ mode: CalendarMode, _ title: String, theme: Theme = .frame) -> AnyView {
        var shown = CalendarSample.shown(mode, now: now, calendar: .current)
        shown.family = FamilySample.family
        shown.opened = shown.events.first { $0.title == title }.map { .event($0) }
        return AnyView(ThemedCalendar(theme: theme, shown: shown))
    }

    /// The page's first days with 2, 3 and 5 overlapping events (#86), the
    /// first also with a half-hour pair; `card` opens the five's stack.
    private static func overlaps(_ theme: Theme, _ mode: CalendarMode, card: Bool = false) -> AnyView {
        let calendar = Calendar.current
        let page = CalendarPage.current(mode, now: now, calendar: calendar)
        let colors = SampleEvents.people.map(\.color)
        func event(_ title: String, day: Int, _ from: (Int, Int), _ to: (Int, Int)) -> CalendarEvent {
            let base = calendar.date(byAdding: .day, value: day, to: page.anchor)!
            func at(_ time: (Int, Int)) -> Date {
                calendar.date(bySettingHour: time.0, minute: time.1, second: 0, of: base)!
            }
            let person = title.count % colors.count
            return CalendarEvent(
                id: "\(day) \(title)", title: title, start: at(from), end: at(to), isAllDay: false,
                calendarID: "calendar \(person)", color: colors[person]
            )
        }
        let five = [
            event("Piano lesson", day: 2, (17, 0), (18, 0)),
            event("Football", day: 2, (17, 0), (18, 30)),
            event("Parent meeting", day: 2, (17, 30), (19, 0)),
            event("Choir", day: 2, (17, 45), (19, 15)),
            event("Dinner with Oleg", day: 2, (18, 0), (19, 30)),
        ]
        let events = [
            event("Football", day: 0, (18, 0), (19, 0)),
            event("Parent meeting", day: 0, (18, 30), (19, 30)),
            event("Coffee", day: 0, (10, 0), (10, 30)),
            event("Call mum", day: 0, (10, 0), (10, 30)),
            event("Football", day: 1, (18, 0), (19, 0)),
            event("Parent meeting", day: 1, (18, 30), (19, 30)),
            event("Choir", day: 1, (18, 45), (20, 15)),
        ] + five
        var shown = CalendarShown(page: page, now: now, events: events, access: .granted, calendar: calendar)
        if card {
            let day = calendar.date(byAdding: .day, value: 2, to: page.anchor)!
            shown.opened = .group(day: day, events: five)
        }
        return AnyView(ThemedCalendar(theme: theme, shown: shown).environment(\.calendarScrolls, false))
    }

    /// A week whose third day has more all-day events than fit; `card` opens
    /// their list.
    private static func allDays(_ theme: Theme, card: Bool = false) -> AnyView {
        let calendar = Calendar.current
        let page = CalendarPage.current(.week, now: now, calendar: calendar)
        let day = calendar.date(byAdding: .day, value: 2, to: page.anchor)!
        let colors = SampleEvents.people.map(\.color)
        let events = ["Autumn fair", "Book week", "Class trip", "Day off", "Grandma visits"].enumerated().map { index, title in
            CalendarEvent(
                id: title, title: title, start: day, end: calendar.date(byAdding: .day, value: 1, to: day)!, isAllDay: true,
                calendarID: "calendar \(index % colors.count)", color: colors[index % colors.count]
            )
        }
        var shown = CalendarShown(page: page, now: now, events: events, access: .granted, calendar: calendar)
        if card { shown.opened = .group(day: day, events: events) }
        return AnyView(ThemedCalendar(theme: theme, shown: shown).environment(\.calendarScrolls, false))
    }

    /// Mila's calendar can't be read, and Dad's is from this morning (#111).
    private static var missing: ScheduleCoverage {
        ScheduleCoverage(parts: [
            .init(name: "Family", standing: .confirmed), .init(name: "Mila", standing: .missing),
            .init(name: "Dad", standing: .old(asOf: now.addingTimeInterval(-6 * 3600))),
        ])
    }

    /// Home Assistant can't be reached since yesterday.
    private static var offline: ScheduleCoverage {
        ScheduleCoverage(parts: [.init(name: "Family", standing: .old(asOf: now.addingTimeInterval(-20 * 3600)))])
    }

    private static func calendar(_ theme: Theme, _ mode: CalendarMode, coverage: ScheduleCoverage, events: Bool = true) -> AnyView {
        let sample = CalendarSample.shown(mode, now: now, calendar: .current)
        let shown = CalendarShown(
            page: sample.page, now: now, events: events ? sample.events : [], access: .granted, calendar: .current,
            family: FamilySample.family, coverage: coverage
        )
        return AnyView(ThemedCalendar(theme: theme, shown: shown).environment(\.calendarScrolls, false))
    }

    private static func person(_ member: FamilyMember, coverage: ScheduleCoverage) -> AnyView {
        var shown = FamilySample.person(member, now: lateEvening, calendar: .current)
        shown.coverage = coverage
        return AnyView(PersonPage(shown: shown, look: .of(.frame)).environment(\.calendarScrolls, false))
    }

    private static func calendar(_ theme: Theme, _ mode: CalendarMode, access: CalendarAccess = .granted) -> AnyView {
        AnyView(
            ThemedCalendar(theme: theme, shown: CalendarSample.shown(mode, now: now, access: access, calendar: .current))
                .environment(\.calendarScrolls, false)
        )
    }

    private static func entity(_ id: String, _ name: String, _ state: String, _ extra: [String: JSONValue] = [:]) -> HAEntityState {
        HAEntityState(entityID: id, state: state, attributes: extra.merging(["friendly_name": .string(name)]) { $1 })
    }

    private static let houseEntities = [
        entity("light.ceiling", "Ceiling light", "on"),
        entity("light.counter", "Counter", "off"),
        entity("climate.living", "Living room", "heat", ["current_temperature": 21, "temperature": 21.5]),
        entity("sensor.outside", "Outside", "-4.5", ["unit_of_measurement": "°C", "device_class": "temperature"]),
        entity("sensor.co2", "CO₂", "640", ["unit_of_measurement": "ppm"]),
        entity("cover.bedroom", "Bedroom blinds", "open"),
        entity("switch.lamp", "Night lamp", "off"),
        entity("scene.evening", "Good evening", "2026-12-01T18:00:00+00:00"),
    ]

    private static let longNames = [
        entity("light.a", "Kids' room reading lamp next to the big bookshelf", "on"),
        entity("sensor.a", "Temperature on the glazed balcony behind the kitchen", "12.4", ["unit_of_measurement": "°C"]),
        entity("climate.a", "Underfloor heating in the upstairs bathroom", "heat", ["current_temperature": 23.5, "temperature": 24]),
    ]

    private static func house(_ entities: [HAEntityState], _ areas: [(String, [String])]?, theme: Theme = .frame) -> AnyView {
        let buttons = entities.map { HAButtonsModel.Button(entityID: $0.entityID, state: $0) }
        let grouped = areas.map { areas in
            HAAreas(
                all: areas.map { HAArea(id: $0.0, name: $0.0) },
                byEntity: Dictionary(uniqueKeysWithValues: areas.flatMap { area in area.1.map { ($0, area.0) } })
            )
        }
        return housePage(HouseSections(
            sections: HouseLayout.sections(entities.map(\.entityID), areas: grouped),
            buttons: Dictionary(uniqueKeysWithValues: buttons.map { ($0.id, $0) }),
            live: true, pending: [], look: .of(theme)
        ), theme: theme)
    }

    /// Frame's page as #55 drew it; Paper's and Dial's also show the
    /// Buttons / Dashboard switch in their look (#68).
    private static func housePage(_ content: some View, theme: Theme = .frame) -> AnyView {
        let look = HouseLook.of(theme)
        return AnyView(
            VStack(alignment: .leading, spacing: 16) {
                HouseHeader(look: look) {
                    if theme != .frame {
                        HouseModeSwitch(mode: .constant(.buttons), look: look)
                    }
                }
                content
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(look.background)
            .foregroundColor(look.ink)
        )
    }

    private static let houseAreas = [
        ("Kitchen", ["light.ceiling", "light.counter", "sensor.co2"]),
        ("Living room", ["climate.living"]),
        ("Bedroom", ["cover.bedroom", "switch.lamp"]),
    ]

    /// Paper's and Dial's House (#68): areas plus OTHER, on and off, a climate
    /// card; long names; nothing chosen; signed out beside the rail.
    private static var themedHouses: [(String, AnyView)] {
        [Theme.paper, .dial].flatMap { theme in
            [
                ("\(theme.rawValue)-house", house(houseEntities, houseAreas, theme: theme)),
                ("\(theme.rawValue)-house-long-names", house(
                    longNames, [("Kids' room and the upstairs play corner by the stairs", ["light.a"])], theme: theme
                )),
                ("\(theme.rawValue)-house-empty", housePage(HouseMessage(
                    title: "No buttons yet", detail: "Choose them in Settings › Home Assistant › Buttons.",
                    look: .of(theme)
                ), theme: theme)),
                ("rail-\(theme.rawValue)-house", rail(.dashboard, house(houseEntities, houseAreas, theme: theme), theme: theme)),
                ("rail-\(theme.rawValue)-house-signed-out", rail(.dashboard, signedOutHouse(theme), theme: theme)),
            ]
        }
    }

    private static var headers: [(String, AnyView)] {
        headerStates.flatMap { state in
            [("frame-header-\(state)", header(state)), ("frame-header-\(state)-wide", header(state))]
                + [Theme.paper, .dial].map { ("\($0.rawValue)-header-\(state)", header(state, theme: $0)) }
        }
            + [("rail-frame-header-night", rail(.today, header("night")))]
    }

    /// Made once: built again for each picture, they cost more than drawing it.
    private static let screens = Dictionary(uniqueKeysWithValues: allScreens)

    private static var allScreens: [(String, AnyView)] { homeStates.flatMap { state in
        [Theme.paper, .dial].flatMap { theme in
            [
                ("\(theme.rawValue)-home-\(state)", homeScreen(theme, state)),
                ("rail-\(theme.rawValue)-home-\(state)", rail(.today, homeScreen(theme, state), theme: theme)),
            ]
        }
    } + themed + themedHouses + headers + schoolScreens + [
        ("frame-glance", home(at: now)),
        ("frame-glance-now", home(at: duringSwimming)),
        ("frame-glance-tomorrow", home(at: lateEvening)),
        ("frame-glance-tomorrow-afternoon", home(at: now, sample: nextIsTomorrow)),
        ("frame-glance-no-events", home(at: now, events: false)),
        ("frame-glance-not-read-yet", home(at: now, events: false, coverage: .checking)),
        ("frame-glance-calendars-off", home(at: now, events: false, access: .denied)),
        ("frame-glance-no-weather", home(at: now, weather: false)),
        ("frame-glance-note-windy-rain", home(at: now, members: MemberSample.tiles(4), report: stormy(.rain, then: .rain))),
        ("frame-glance-note-rain-to-snow", home(at: now, members: MemberSample.tiles(4), report: stormy(.rain, then: .snow))),
        ("frame-glance-note-out-of-date", home(at: now, report: old(hours: 5), weatherAge: .hours(5))),
        ("frame-glance-note-no-hours", home(at: now, report: weather(noHours: true))),
        ("rail-frame-note-rain-to-snow", rail(
            .today, home(at: now, members: MemberSample.tiles(4), report: stormy(.rain, then: .snow))
        )),
        ("frame-note-ambient-size", AnyView(
            WeatherNoteView(note: WeatherNote(stormy(.rain, then: .snow), now: now), size: 46)
                .padding(60).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .foregroundColor(Frame.ink).background(Frame.paper)
        )),
        ("frame-glance-countdown", home(at: now, countdowns: [
            countdown("Summer holiday", in: 17, emoji: "🏖"), countdown("Past", in: -3),
            countdown("Birthday", in: 40, emoji: "🎂"),
        ])),
        ("frame-glance-countdown-today", home(at: now, countdowns: [
            countdown("Mila's birthday", in: 0, emoji: "🎂"),
        ])),
        ("frame-glance-countdown-no-weather", home(at: now, weather: false, countdowns: [
            countdown("Summer holiday", in: 1, emoji: "🏖"),
        ])),
        ("frame-glance-busy", home(
            at: now, countdowns: [countdown("Summer holiday", in: 17, emoji: "🏖")],
            members: MemberSample.tiles(4), sample: busy
        )),
        ("rail-frame-today-busy", rail(.today, home(
            at: now, countdowns: [countdown("Summer holiday", in: 17, emoji: "🏖")],
            members: MemberSample.tiles(8), sample: busy
        ))),
        ("rail-frame-today-over", rail(.today, home(at: lateEvening))),
        ("frame-night", AnyView(NightScreen())),
        ("paper-glance", home(at: now, theme: .paper)),
        ("paper-glance-stale", home(at: now, weatherAge: .hours(5), theme: .paper)),
        ("dial-glance-stale", home(at: now, weatherAge: .hours(5), theme: .dial)),
        ("paper-glance-no-weather", home(at: now, weather: false, theme: .paper)),
        ("paper-night", AnyView(PaperNight(now: now))),
        ("dial-glance", home(at: now, theme: .dial)),
        ("dial-glance-no-weather", home(at: now, weather: false, theme: .dial)),
        ("dial-night", AnyView(DialNight(now: now))),
        ("paper-glance-calendars-off", home(at: now, events: false, access: .denied, theme: .paper)),
        ("dial-glance-calendars-off", home(at: now, events: false, access: .denied, theme: .dial)),
        ("frame-day", calendar(.frame, .day)),
        ("frame-three-days", calendar(.frame, .threeDays)),
        ("frame-week", calendar(.frame, .week)),
        ("frame-week-overlaps", overlaps(.frame, .week)),
        ("frame-three-days-overlaps", overlaps(.frame, .threeDays)),
        ("paper-week-overlaps", overlaps(.paper, .week)),
        ("dial-week-overlaps", overlaps(.dial, .week)),
        ("rail-frame-week-overlaps", rail(.calendar, overlaps(.frame, .week))),
        ("rail-frame-three-days-overlaps", rail(.calendar, overlaps(.frame, .threeDays))),
        ("rail-paper-week-overlaps", rail(.calendar, overlaps(.paper, .week), theme: .paper)),
        ("rail-dial-week-overlaps", rail(.calendar, overlaps(.dial, .week), theme: .dial)),
        ("frame-week-stack-card", overlaps(.frame, .week, card: true)),
        ("paper-week-stack-card", overlaps(.paper, .week, card: true)),
        ("dial-week-stack-card", overlaps(.dial, .week, card: true)),
        ("frame-week-all-day", allDays(.frame)),
        ("frame-week-all-day-card", allDays(.frame, card: true)),
        ("paper-week-all-day-card", allDays(.paper, card: true)),
        ("dial-week-all-day-card", allDays(.dial, card: true)),
        ("frame-week-across-months", AnyView(
            ThemedCalendar(theme: .frame, shown: CalendarSample.shown(.week, now: acrossMonths, calendar: .current))
        )),
        ("frame-month", calendar(.frame, .month)),
        ("frame-event-card", card(.week, "Swimming")),
        ("frame-event-card-all-day", card(.month, "Dad in Berlin")),
        ("paper-day", calendar(.paper, .day)),
        ("paper-week", calendar(.paper, .week)),
        ("paper-month", calendar(.paper, .month)),
        ("dial-three-days", calendar(.dial, .threeDays)),
        ("dial-week", calendar(.dial, .week)),
        ("dial-month", calendar(.dial, .month)),
        ("frame-calendar-off", calendar(.frame, .week, access: .denied)),
        ("paper-calendar-off", calendar(.paper, .week, access: .denied)),
        ("dial-calendar-off", calendar(.dial, .week, access: .denied)),
        ("frame-week-family", family(.frame, .week)),
        ("frame-three-days-filtered", family(.frame, .threeDays, filter: FamilySample.mila)),
        ("paper-week-filtered", family(.paper, .week, filter: FamilySample.mum)),
        ("dial-three-days-filtered", family(.dial, .threeDays, filter: FamilySample.dad)),
        ("frame-month-filtered", family(.frame, .month, filter: FamilySample.mila)),
        ("frame-person", person(.frame, FamilySample.dad)),
        ("frame-person-big", person(.frame, FamilySample.mila)),
        ("paper-person", person(.paper, FamilySample.dad)),
        ("paper-person-big", person(.paper, FamilySample.mila)),
        ("dial-person", person(.dial, FamilySample.dad)),
        ("dial-person-big", person(.dial, FamilySample.mila)),
        ("paper-person-big-all-done", person(.paper, FamilySample.mila, items: FamilySample.items.map {
            HAToDoItem(uid: $0.uid, summary: $0.summary, status: .completed)
        })),
        ("dial-person-big-chores", person(.dial, FamilySample.mila)),
        ("frame-person-big-long-list", person(.frame, FamilySample.mila, items: FamilySample.longList)),
        ("frame-glance-members-0", members(0)),
        ("frame-glance-members-1", members(1)),
        ("frame-glance-members-4", members(4)),
        ("frame-glance-members-8", members(8)),
        ("frame-glance-members-chores-done", members(4, chores: ChoreProgress(done: 3, total: 3))),
        ("rail-frame-today-members-4", rail(.today, members(4))),
        ("rail-frame-today-members-8", rail(.today, members(8))),
        ("rail-frame-today-members-long", rail(.today, longMembers)),
        ("frame-glance-messages", home(at: now, members: MemberSample.tiles(3), messages: messages)),
        ("rail-frame-today-messages", rail(.today, home(at: now, members: MemberSample.tiles(3), messages: Array(messages.prefix(1))))),
        ("frame-person-big-now", person(.frame, FamilySample.mila, at: duringSwimming)),
        ("rail-frame-person-big", rail(.today, person(.frame, FamilySample.mila))),
        ("frame-person-big-stars", person(.frame, FamilySample.mila, stars: ChoreStars(banked: 12, today: 1, goal: 20, reward: "Cinema"))),
        ("frame-person-big-goal-reached", person(.frame, FamilySample.mila, stars: ChoreStars(banked: 19, today: 2, goal: 20, reward: "Cinema"))),
        ("rail-frame-today-picked-stars", rail(.today, home(
            at: now, members: MemberSample.tiles(3), filter: FamilySample.mila.id,
            chores: PersonToDo(items: FamilySample.items, status: nil, pending: [], canTick: true,
                               stars: ChoreStars(banked: 6, today: 1, goal: 20, reward: "Cinema"))
        ))),
        ("frame-page-bare", home(at: now, events: false, weather: false)),
        ("frame-page-bare-wide", home(at: now, events: false, weather: false)),
        ("frame-page-long", longPage()),
        ("rail-frame-page-long", rail(.today, longPage())),
        ("frame-page-long-wide", longPage()),
        ("frame-glance-members-4-wide", members(4)),
        ("rail-frame-today-members-8-wide", rail(.today, members(8))),
        ("frame-glance-empty-missing", home(at: now, events: false, coverage: missing)),
        ("frame-glance-empty-offline", home(at: now, events: false, coverage: offline)),
        ("rail-frame-today-old", rail(.today, home(at: now, coverage: offline, members: MemberSample.tiles(4)))),
        ("rail-frame-week-missing", rail(.calendar, calendar(.frame, .week, coverage: missing))),
        ("rail-frame-month-checking", rail(.calendar, calendar(.frame, .month, coverage: .checking, events: false))),
        ("frame-calendar-offline", calendar(.frame, .day, coverage: offline)),
        ("paper-day-missing", calendar(.paper, .day, coverage: missing, events: false)),
        ("dial-week-old", calendar(.dial, .week, coverage: offline)),
        ("frame-person-no-calendars", person(FamilySample.mila, coverage: ScheduleCoverage(parts: []))),
        ("frame-glance-no-calendars", home(at: now, events: false, coverage: ScheduleCoverage(parts: []))),
        ("frame-person-missing", person(FamilySample.dad, coverage: offline)),
        ("frame-person-big-missing", person(FamilySample.mila, coverage: missing)),
        ("paper-glance-missing", home(at: now, events: false, coverage: missing, theme: .paper)),
        ("dial-glance-old", home(at: now, coverage: offline, theme: .dial)),
        ("frame-day-tomorrow", home(at: now, countdowns: [countdown("Summer holiday", in: 17, emoji: "🏖")], members: MemberSample.tiles(4), day: 1)),
        ("rail-frame-day-yesterday", rail(.today, home(at: now, members: MemberSample.tiles(3), sample: yesterday, day: -1))),
        ("rail-frame-day-new-year", rail(.today, home(at: newYearsEve, events: false, members: MemberSample.tiles(8), day: 1))),
        ("frame-day-empty", home(at: now, events: false, members: MemberSample.tiles(5), day: 3)),
        ("frame-day-checking", home(at: now, events: false, coverage: .checking, members: MemberSample.tiles(6), day: 40)),
        ("rail-frame-day-picked", rail(.today, home(at: now, members: MemberSample.tiles(8), filter: FamilySample.mila.id, day: 1))),
        ("frame-day-picked-wide", home(at: now, members: MemberSample.tiles(8), filter: FamilySample.mila.id, day: 1)),
        ("rail-frame-today-picked-none", rail(.today, home(
            at: now, events: false, coverage: ScheduleCoverage(parts: []), members: MemberSample.tiles(3), filter: FamilySample.mila.id
        ))),
        ("frame-house", house(houseEntities, [
            ("Kitchen", ["light.ceiling", "light.counter", "sensor.co2"]),
            ("Living room", ["climate.living"]),
            ("Bedroom", ["cover.bedroom", "switch.lamp"]),
        ])),
        ("frame-house-long-names", house(longNames, [("Kids' room and the upstairs play corner by the stairs", ["light.a"])])),
        ("frame-house-no-areas", house(houseEntities, [])),
        ("frame-house-empty", housePage(HouseMessage(
            title: "No buttons yet", detail: "Choose them in Settings › Home Assistant › Buttons."
        ))),
        ("rail-frame-today", rail(.today, today)),
        ("rail-frame-open-today", rail(.today, today, open: true)),
        ("rail-frame-open-page-long", rail(.today, longPage(), open: true)),
        ("rail-frame-open-week", rail(.calendar, family(.frame, .week), open: true)),
        ("rail-frame-open-house", rail(.dashboard, house(houseEntities, houseAreas, theme: .frame), open: true)),
        ("rail-frame-today-now", rail(.today, home(at: duringSwimming))),
        ("rail-frame-today-no-events", rail(.today, home(at: now, events: false))),
        ("rail-frame-day", rail(.calendar, calendar(.frame, .day))),
        ("rail-frame-three-days", rail(.calendar, calendar(.frame, .threeDays))),
        ("rail-frame-event-card", rail(.calendar, card(.week, "Swimming"))),
        ("rail-frame-week", rail(.calendar, family(.frame, .week))),
        ("rail-frame-week-across-months", rail(.calendar, AnyView(
            ThemedCalendar(theme: .frame, shown: CalendarSample.shown(.week, now: acrossMonths, calendar: .current))
        ))),
        ("rail-frame-month", rail(.calendar, calendar(.frame, .month))),
        ("rail-frame-house", rail(.dashboard, house(houseEntities, [
            ("Kitchen", ["light.ceiling", "light.counter", "sensor.co2"]),
            ("Living room", ["climate.living"]),
            ("Bedroom", ["cover.bedroom", "switch.lamp"]),
        ]))),
        ("rail-frame-house-signed-out", rail(.dashboard, signedOutHouse())),
        ("rail-frame-person-big-long-list", rail(.calendar, person(.frame, FamilySample.mila, items: FamilySample.longList))),
        ("rail-paper-today", rail(.today, home(at: now, theme: .paper), theme: .paper)),
        ("rail-paper-week", rail(.calendar, family(.paper, .week), theme: .paper)),
        ("rail-paper-month", rail(.calendar, calendar(.paper, .month), theme: .paper)),
        ("rail-dial-today", rail(.today, home(at: now, theme: .dial), theme: .dial)),
        ("rail-dial-week", rail(.calendar, family(.dial, .week), theme: .dial)),
        ("rail-dial-month", rail(.calendar, calendar(.dial, .month), theme: .dial)),
        ("rail-paper-week-across-months", rail(.calendar, AnyView(
            ThemedCalendar(theme: .paper, shown: CalendarSample.shown(.week, now: acrossMonths, calendar: .current))
        ), theme: .paper)),
        ("rail-dial-week-across-months", rail(.calendar, AnyView(
            ThemedCalendar(theme: .dial, shown: CalendarSample.shown(.week, now: acrossMonths, calendar: .current))
        ), theme: .dial)),
    ] }

    @Test(arguments: Theme.allCases, ["", "-bare", "-stale-wide", "-rain-evening", "-clear", "-moon"])
    func drawsScreensaver(theme: Theme, variant: String) throws {
        let name = "\(theme.rawValue)-ambient\(variant)"
        let bare = variant == "-bare"
        let evening = variant == "-rain-evening"
        let moon = variant == "-moon"
        // The sample location is Greenwich. Keep the full Moon above its
        // horizon even when the simulator runs in another time zone.
        var calendar = Calendar.current
        if moon { calendar.timeZone = TimeZone(secondsFromGMT: 0)! }
        let now = switch variant {
        case "-moon": Date(timeIntervalSince1970: 1_798_153_200) // 24 Dec 2026, 23:00 UTC
        case "-rain-evening": Self.now.addingTimeInterval(8 * 3600)
        default: Self.now
        }
        var report = SampleWeather.report(now: now, calendar: calendar)
        if moon || variant == "-clear" {
            report.now.condition = .clear
            report.now.cloudCover = 0
            report.now.isDaylight = !moon
            let scene = HeaderScene(report, now: now)
            #expect(moon ? scene.moon != nil : scene.sun != nil)
        }
        if evening {
            report.now.isDaylight = false
            report.now.condition = .rain
        }
        let screen = AmbientScreen(
            theme: theme, now: now, events: bare ? [] : GlanceSample.events, calendar: .current,
            report: bare ? nil : report,
            age: variant == "-stale-wide" ? .hours(2) : nil
        )
        try Self.draw(name, AnyView(screen))
    }

    @Test(arguments: names + schoolNames)
    func drawsAtTheWallIPadsSize(name: String) throws { try Self.draw(name, Self.screens[name]) }

    /// On its own, to draw only these while working on them.
    @Test(arguments: headerNames)
    func drawsTheHeader(name: String) throws { try Self.draw(name, Self.screens[name]) }

    /// On its own, to draw only these while working on them.
    @Test(arguments: dayLineNames)
    func drawsTheDayLine(name: String) throws { try Self.draw(name, Self.dayLines[name]) }

    @Test(arguments: columnsNames)
    func drawsTheColumns(name: String) throws { try Self.draw(name, Self.columns[name]) }

    @Test(arguments: livingSkyNames)
    func drawsTheLivingSky(name: String) throws {
        let parts = name.components(separatedBy: "-sky-")
        let theme = try #require(Theme(rawValue: parts[0]))
        let screen = Self.livingSky(parts[1].replacingOccurrences(of: "-wide", with: ""), theme: theme)
        try Self.draw(name, screen)
    }

    /// `screen` is made only after the language is chosen: its text is too.
    private static func draw(_ name: String, _ screen: @autoclosure () -> AnyView?) throws {
        // `TEST_RUNNER_HESTIA_APP_LANGUAGE=ru` draws them with the language
        // chosen in Settings (#85), the process staying as it was.
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        // Kept: every snapshot of such a run has the same language, and
        // resetting would change it under one that is still waiting.
        if chosen != .system { AppText.use(chosen) }
        let content = try #require(screen())
        let size = name.hasSuffix("-wide") ? Self.wide : Self.size
        let renderer = ImageRenderer(content: content.environment(\.headerMotion, .snapshot).appLanguage(chosen).frame(width: size.width, height: size.height))
        renderer.scale = Pictures.scale
        let image = try #require(renderer.uiImage)
        if let folder = Pictures.folder {
            let language = chosen == .system ? Locale.current.language.languageCode?.identifier ?? "en" : "app-\(chosen.rawValue)"
            try #require(image.pngData()).write(to: folder.appendingPathComponent("\(name)-\(language).png"))
        }
    }
}

/// A link that is never used: the signed-out House screen doesn't follow.
private struct NoLink: HAEntityLink {
    func states() async throws -> [HAEntityState] { [] }
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> { AsyncStream { $0.finish() } }
    func callService(_ call: HAServiceCall) async throws {}
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
}
