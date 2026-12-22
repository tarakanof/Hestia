import HestiaKit
import SwiftUI

/// Home (Glance, and Active's Today) with its live data, in the chosen theme.
/// Frame filters it by the people on its top right (#91); Paper and Dial show the family's
/// buttons, the countdown and the next days.
struct GlanceScreen: View {
    var theme: Theme = .frame
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var weather: WeatherModel
    var family = Family()
    /// Who's home, on the members' buttons (`RootView` keeps it following).
    @ObservedObject var people: PeopleModel
    /// The members' lists, for a child's chores (`RootView` follows them).
    @ObservedObject var toDo: ToDoModel
    var countdowns: [Countdown] = []
    /// The member whose chip is on, shared with the Calendar screen.
    var filter: Binding<FamilyFilter> = .constant(FamilyFilter())
    var openWeather: (() -> Void)?
    /// One tap on a member's button (Paper, Dial), a long press on a chip (Frame).
    var openMember: (UUID) -> Void = { _ in }
    /// Home Assistant's messages, newest first: cards on Frame's Home (#90).
    var messages: [PanelMessage] = []
    var dismissMessage: (UUID) -> Void = { _ in }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let picked = theme == .frame ? filter.wrappedValue.member : nil
            let events = family.events(calendar.events, for: picked)
            let days = Agenda.days(
                events, now: context.date,
                count: CalendarModel.dayCount, calendar: calendar.calendar
            )
            let shownDays = theme == .frame ? CalendarModel.dayCount : 2
            let coverage = calendar.coverage(
                of: Agenda.range(now: context.date, count: shownDays, calendar: calendar.calendar),
                only: family.calendars(for: picked), family: family, now: context.date
            )
            let report = weather.shown(at: context.date)
            let age = weather.age(at: context.date)
            let members = family.tiles(
                people: people.rows(for: family, at: context.date),
                chores: toDo.liveItems(in:)
            )
            switch theme {
            case .frame:
                GlanceContent(
                    now: context.date, access: calendar.access, coverage: coverage, days: days,
                    next: Agenda.next(events, now: context.date), calendar: calendar.calendar,
                    weather: report, weatherAge: age, family: family, members: members,
                    countdowns: countdowns, filter: picked, chores: chores(of: picked),
                    openWeather: openWeather,
                    tapMember: { id in
                        filter.wrappedValue.tap(id)
                        Log.display.notice("home filter \(filter.wrappedValue.member == nil ? "off" : "on", privacy: .public)")
                    },
                    openMember: openMember,
                    messages: messages, dismissMessage: dismissMessage
                )
            case .paper:
                PaperGlance(
                    now: context.date, access: calendar.access, coverage: coverage, days: days,
                    calendar: calendar.calendar, weather: report, weatherAge: age, members: members,
                    countdowns: countdowns, openWeather: openWeather, openMember: openMember
                )
            case .dial:
                DialGlance(
                    now: context.date, access: calendar.access, coverage: coverage, days: days,
                    calendar: calendar.calendar, weather: report, weatherAge: age, members: members,
                    countdowns: countdowns, openWeather: openWeather, openMember: openMember
                )
            }
        }
    }

    /// The picked member's chores, when they have a child's list.
    private func chores(of id: UUID?) -> PersonToDo? {
        guard let member = family.member(id), member.hasChores, let list = member.toDoList else { return nil }
        return toDo.personToDo(list)
    }
}

/// Frame's Home for given data, so previews and tests can feed it directly:
/// the clock and weather across the top with the people, the name filter, on
/// the right (#91), then one scroll of the days opened by the Today card on the
/// left, and on the right the countdown and Home Assistant's messages (#90), or
/// a picked child's chores. Sized as the source is at 1024 × 768 (#94).
struct GlanceContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let now: Date
    let access: CalendarAccess
    /// Whether every plan for the days is here: only then is an empty agenda
    /// a free one.
    var coverage = ScheduleCoverage.confirmed
    /// Today first, then the coming days, already filtered.
    let days: [AgendaDay]
    /// The next event, whenever it is: the free card names it.
    let next: CalendarEvent?
    let calendar: Calendar
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    /// Whose each event is: the initial in its disc, the names on the card.
    var family = Family()
    /// A chip per member on the top right. None without members.
    var members: [MemberTile] = []
    /// Settings › Countdowns: the Countdown card shows the nearest to come.
    var countdowns: [Countdown] = []
    /// The member whose chip is on.
    var filter: UUID?
    /// Their chores, when they have a child's list: shown on the right.
    var chores: PersonToDo?
    var openWeather: (() -> Void)?
    var tapMember: (UUID) -> Void = { _ in }
    var openMember: (UUID) -> Void = { _ in }
    /// Home Assistant's messages, newest first, until Done.
    var messages: [PanelMessage] = []
    var dismissMessage: (UUID) -> Void = { _ in }

    /// The source's right column at 1024 × 768 (#94).
    static let sideWidth: CGFloat = 377
    /// The clock, the weather and the people above the rules.
    static let headerHeight: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 14) {
                HomeDayList(
                    days: days, now: now, calendar: calendar, family: family
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        todayCard
                        // Without calendars the card itself says so.
                        if access != .denied, !coverage.hasNoCalendars {
                            CoverageLine(coverage: coverage, now: now, calendar: calendar, look: .of(.frame))
                                .padding(.horizontal, 6)
                        }
                    }
                    .padding(.bottom, 18)
                }
                .frame(maxWidth: .infinity)
                // Always there, so the days keep the source's width with
                // nothing on the right (#94).
                sideColumn
            }
            .padding(.top, 14)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
        // The filter swaps the days and the right side: a glide, or a fade
        // under Reduce Motion.
        .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.9), value: filter)
        // A message arrives or goes, the first and the last included: the
        // side column's cards glide (#90 review).
        .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.85), value: messages.map(\.id))
    }

    /// The clock and the weather over one rule, and the people over their
    /// own on the right, as the source has them.
    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                topRow
                if !members.isEmpty {
                    HomePeople(
                        tiles: members, selected: filter, tap: tapMember, open: openMember,
                        height: Self.headerHeight
                    )
                }
            }
            .frame(height: Self.headerHeight, alignment: .top)
            HStack(spacing: 14) {
                FrameRule(height: 2.5)
                if !members.isEmpty { FrameRule(height: 2.5).frame(width: HomePeople.width(members.count)) }
            }
            .padding(.top, 8)
        }
    }

    /// The source's right column: the Countdown first, then Home Assistant's
    /// messages in one navy card, or a picked child's chores.
    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            let choresShown = chores != nil && family.member(filter) != nil
            if !choresShown {
                CountdownCard(countdowns: countdowns, now: now, calendar: calendar)
                    .transition(.opacity)
            }
            if !messages.isEmpty {
                // A picked child's chores keep their room: one message above them.
                HomeMessages(
                    messages: messages, shown: choresShown ? 1 : 4, now: now, calendar: calendar,
                    dismiss: dismissMessage
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            if let chores, let member = family.member(filter) {
                PersonToDoList(toDo: chores, big: true, compact: true, tint: member.swatch, look: .of(.frame))
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .frame(width: Self.sideWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var topRow: some View {
        HStack(alignment: .top, spacing: 18) {
            // The digits' line is taller than they are: the date tucks under them.
            VStack(alignment: .leading, spacing: -12) {
                let time = ClockText.time(now, locale: .app, timeZone: calendar.timeZone)
                Text(time)
                    .rollingDigits(time)
                    // A 12-hour time is half as wide again.
                    .font(Frame.number(time.count > 5 ? 92 : 120))
                    .lineLimit(1)
                FrameDateLine(date: now, size: 14)
            }
            .fixedSize()
            if let weather {
                HomeWeather(report: weather, now: now, age: weatherAge)
                    .opensWeather(openWeather)
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    /// Today, always: the event on now or next today with today's hours, or
    /// a free card naming what comes next (or saying that plans may be missing).
    @ViewBuilder private var todayCard: some View {
        if access == .denied {
            AccessOffCard()
        } else if let today = days.first, let event = HomeLayout.today(days) {
            HomeEventCard(event: event, now: now, calendar: calendar, family: family, day: today, days: days)
        } else if let today = days.first {
            HomeFreeCard(today: today, days: days, next: next, now: now, calendar: calendar, coverage: coverage)
        }
    }
}

/// Paper's and Dial's right column, top to bottom: Countdown (#52), then the
/// next days' weather. Each theme draws its own.
struct HomeCardColumn: View {
    let theme: Theme
    let countdowns: [Countdown]
    let weather: WeatherReport?
    let now: Date
    let calendar: Calendar
    var openWeather: (() -> Void)?

    /// Whether there is anything to draw: Paper and Dial give the whole width
    /// to the days when there isn't.
    static func hasCards(countdowns: [Countdown], weather: WeatherReport?, now: Date, calendar: Calendar) -> Bool {
        !Countdowns.upcoming(countdowns, now: now, calendar: calendar).isEmpty
            || (weather.map { $0.days(from: now, calendar: .autoupdatingCurrent).count > 1 } ?? false)
    }

    var body: some View {
        VStack(spacing: 14) {
            CountdownCard(theme: theme, countdowns: countdowns, now: now, calendar: calendar)
            if let weather {
                NextDaysCard(theme: theme, report: weather, now: now)
                    .opensWeather(openWeather)
            }
        }
    }
}

/// Shown instead of the next event when calendar access is off.
struct AccessOffCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Calendars are off").font(Frame.serif(34).italic())
            Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                .font(Frame.text(17, weight: .medium))
                .foregroundColor(Frame.mute)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

#Preview("Home") {
    GlanceContent(
        now: .now, access: .granted, days: GlanceSample.days, next: GlanceSample.next,
        calendar: .autoupdatingCurrent, weather: SampleWeather.report(now: .now),
        family: FamilySample.family
    )
}

/// Fictional events for previews and screenshots.
@MainActor
enum GlanceSample {
    static let calendar = Calendar.autoupdatingCurrent
    static var events: [CalendarEvent] {
        SampleEvents.events(in: Agenda.range(now: .now, count: CalendarModel.dayCount, calendar: calendar))
    }
    static var days: [AgendaDay] {
        Agenda.days(events, now: .now, count: CalendarModel.dayCount, calendar: calendar)
    }
    static var next: CalendarEvent? { Agenda.next(events, now: .now) }
}
