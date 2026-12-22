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
                    calendar: calendar.calendar,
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

/// Frame's Home for given data, so previews and tests can feed it directly: a
/// newspaper page (#105). Across the top the clock, the weather and the people
/// over a soft fade, the date on its lower edge, the forecast, then the agenda
/// and beside it the countdown, Home Assistant's messages (#90) or a picked
/// child's chores, when there are any.
struct GlanceContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let now: Date
    let access: CalendarAccess
    /// Whether every plan for the days is here: only then is an empty agenda
    /// a free one.
    var coverage = ScheduleCoverage.confirmed
    /// Today first, then the coming days, already filtered.
    let days: [AgendaDay]
    let calendar: Calendar
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    /// Whose each event is: the initial in its disc.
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

    private static let margin: CGFloat = 18
    private static let spacing: CGFloat = 14
    /// The date row's height; half of it lies over the header's fade.
    private static let dateRow: CGFloat = 40

    var body: some View {
        GeometryReader { page in
            let headerHeight = HomeLayout.headerHeight(screen: page.size.height)
            let columns = HomeLayout.columnWidths(
                total: page.size.width - 2 * Self.margin, spacing: Self.spacing, hasSide: hasSide
            )
            VStack(alignment: .leading, spacing: 0) {
                header(height: headerHeight)
                date
                    .frame(height: Self.dateRow)
                    .padding(.top, -Self.dateRow / 2)
                    .padding(.horizontal, Self.margin)
                if let weather, !weather.hours(from: now, count: 1).isEmpty {
                    HomeForecast(report: weather, now: now)
                        .opensWeather(openWeather)
                        .padding(.horizontal, Self.margin)
                        .padding(.top, 2)
                }
                HStack(alignment: .top, spacing: Self.spacing) {
                    agenda.frame(width: columns.agenda)
                    if let side = columns.side {
                        sideColumn.frame(width: side)
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.top, 8)
                .padding(.bottom, Self.spacing)
            }
        }
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
        .tint(Frame.teal)
        // The filter swaps the days and the right side: a glide, or a fade
        // under Reduce Motion.
        .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.9), value: filter)
        // A message arrives or goes, the first and the last included: the
        // side column's cards glide (#90 review).
        .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.85), value: messages.map(\.id))
    }

    /// The clock on the left, the weather in the middle and the people on the
    /// right, over Belgrade in the weather and the light of now (#115).
    private func header(height: CGFloat) -> some View {
        let scene = HeaderScene(weather, now: now)
        return HStack(alignment: .top, spacing: Self.spacing) {
            let time = ClockText.time(now, locale: .app, timeZone: calendar.timeZone)
            // A 12-hour time is half as wide again.
            FrameClock(time: time, size: time.count > 5 ? 56 : 74)
                .fixedSize()
            Group {
                if let weather {
                    HomeWeather(report: weather, now: now, age: weatherAge, ink: scene.ink)
                        .opensWeather(openWeather)
                } else {
                    Color.clear
                }
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if !members.isEmpty {
                HomePeople(
                    tiles: members, selected: filter, tap: tapMember, open: openMember,
                    height: height - 24
                )
                .foregroundColor(Frame.ink)
                // Its own ground: the names reach down over the city.
                .background(
                    Frame.card.opacity(0.88), in: RoundedRectangle(cornerRadius: 14)
                        .inset(by: -6)
                )
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 8)
        .frame(height: height, alignment: .top)
        .foregroundColor(scene.ink.text)
        .background(HeaderScenery(scene: scene, height: height).ignoresSafeArea())
    }

    /// The one place Home says which day it is.
    private var date: some View {
        let text = now.formatted(.appDateTime.weekday(.wide).day().month(.wide))
        return Text(verbatim: text.prefix(1).uppercased() + text.dropFirst())
            .font(Frame.heading(25))
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private var agenda: some View {
        HomeDayList(days: days, now: now, calendar: calendar, family: family) {
            agendaLead
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Calendars off; or a today with nothing left or nothing at all (or
    /// whose plans may be missing), over whose they are.
    @ViewBuilder private var agendaLead: some View {
        if access == .denied {
            AccessOffCard(sides: 0)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                // An all-day event of today's has its own row.
                if HomeLayout.today(days) == nil, days.first?.allDay.isEmpty ?? true {
                    Text(CoverageText.empty(coverage, free: HomeLayout.free(days) == .done
                        ? String(localized: "Nothing more today", bundle: .app, locale: .app)
                        : String(localized: "Nothing planned today", bundle: .app, locale: .app)))
                        .font(Frame.heading(25))
                        .padding(.top, 8)
                }
                // Without calendars the headline says so.
                if !coverage.hasNoCalendars {
                    CoverageLine(coverage: coverage, now: now, calendar: calendar, look: .of(.frame))
                }
            }
            .padding(.bottom, 8)
        }
    }

    private var choresShown: Bool { chores != nil && family.member(filter) != nil }

    private var countdownShown: Bool {
        !choresShown && !Countdowns.upcoming(countdowns, now: now, calendar: calendar).isEmpty
    }

    private var hasSide: Bool { choresShown || countdownShown || !messages.isEmpty }

    /// The Countdown first, then Home Assistant's messages, or a picked child's
    /// chores. The last card reaches the agenda's foot. One stack for every
    /// mix, so the Countdown keeps the one picked and the cards glide.
    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            if countdownShown {
                CountdownCard(countdowns: countdowns, now: now, calendar: calendar, fills: messages.isEmpty)
                    .transition(.opacity)
            }
            if !messages.isEmpty {
                // Messages that don't fit are counted. A picked child's chores
                // keep their room: one message above them.
                let most = choresShown ? 1 : 4
                ViewThatFits(in: .vertical) {
                    messageCard(shown: most)
                    messageCard(shown: min(3, most))
                    messageCard(shown: min(2, most))
                    messageCard(shown: 1)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            if choresShown, let chores, let member = family.member(filter) {
                PersonToDoList(toDo: chores, big: true, compact: true, tint: member.swatch, look: .of(.frame), fills: true)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func messageCard(shown: Int) -> some View {
        HomeMessages(
            messages: messages, shown: shown, now: now, calendar: calendar,
            fills: !choresShown, dismiss: dismissMessage
        )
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
    /// The text's side inset: none where it sits inside another card.
    var sides: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Calendars are off").font(Frame.heading(25))
            Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                .font(Frame.text(17, weight: .medium))
                .foregroundColor(Frame.mute)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, sides)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

#Preview("Home") {
    GlanceContent(
        now: .now, access: .granted, days: GlanceSample.days,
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
}
