import HestiaKit
import SwiftUI

/// Home (Glance, and Active's Today) with its live data, in the chosen theme.
/// Frame filters it by the name chips (#91); Paper and Dial show the family's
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
            let report = weather.shown(at: context.date)
            let age = weather.age(at: context.date)
            let members = family.tiles(
                people: people.rows(for: family, at: context.date),
                chores: toDo.liveItems(in:)
            )
            switch theme {
            case .frame:
                GlanceContent(
                    now: context.date, access: calendar.access, isLoaded: calendar.hasLoaded, days: days,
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
                    now: context.date, access: calendar.access, isLoaded: calendar.hasLoaded, days: days,
                    calendar: calendar.calendar, weather: report, weatherAge: age, members: members,
                    countdowns: countdowns, openWeather: openWeather, openMember: openMember
                )
            case .dial:
                DialGlance(
                    now: context.date, access: calendar.access, days: days,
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
/// the clock and weather across the top, then one scroll of the days opened
/// by the Today card on the left, and on the right the name filter over Home
/// Assistant's messages (#90) and a picked child's chores or the countdown (#91).
struct GlanceContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let now: Date
    let access: CalendarAccess
    /// The calendars have been read: only then is an empty agenda a free one.
    var isLoaded = true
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

    static let sideWidth: CGFloat = 330

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topRow
            FrameRule().padding(.top, 10)
            HStack(alignment: .top, spacing: 28) {
                HomeDayList(
                    days: days, now: now, calendar: calendar, family: family
                ) {
                    todayCard.padding(.bottom, 22)
                }
                .frame(maxWidth: .infinity)
                if hasSide { sideColumn }
            }
            .padding(.top, 18)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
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

    private var hasSide: Bool {
        !members.isEmpty || !messages.isEmpty || !Countdowns.upcoming(countdowns, now: now, calendar: calendar).isEmpty
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !members.isEmpty {
                HomeNameFilter(tiles: members, selected: filter, tap: tapMember, open: openMember)
            }
            let choresShown = chores != nil && family.member(filter) != nil
            if !messages.isEmpty {
                // A picked child's chores keep their room: one message above them.
                HomeMessages(
                    messages: messages, shown: choresShown ? 1 : 3, now: now, calendar: calendar,
                    dismiss: dismissMessage
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            if let chores, let member = family.member(filter) {
                PersonToDoList(toDo: chores, big: true, compact: true, tint: member.swatch, look: .of(.frame))
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            } else if messages.isEmpty {
                CountdownCard(countdowns: countdowns, now: now, calendar: calendar)
                    .transition(.opacity)
            }
        }
        .frame(width: Self.sideWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var topRow: some View {
        HStack(alignment: .top, spacing: 22) {
            // The digits' line is taller than they are: the date tucks under them.
            VStack(alignment: .leading, spacing: -14) {
                let time = ClockText.time(now, locale: .app, timeZone: calendar.timeZone)
                Text(time)
                    .rollingDigits(time)
                    // A 12-hour time is half as wide again.
                    .font(Frame.number(time.count > 5 ? 96 : 128))
                    .lineLimit(1)
                FrameDateLine(date: now, size: 16)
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
    /// a free card naming what comes next.
    @ViewBuilder private var todayCard: some View {
        if access == .denied {
            AccessOffCard()
        } else if let today = days.first, let event = HomeLayout.today(days) {
            HomeEventCard(event: event, now: now, calendar: calendar, family: family, day: today, days: days)
        } else if isLoaded, let today = days.first {
            HomeFreeCard(today: today, days: days, next: next, now: now, calendar: calendar)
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
