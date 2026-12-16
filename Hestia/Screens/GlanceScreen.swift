import HestiaKit
import SwiftUI

/// Home (Glance, and Active's Today) with its live data, in the chosen theme.
/// Every theme shows the family's buttons, the countdown and the next days.
struct GlanceScreen: View {
    var theme: Theme = .frame
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var weather: WeatherModel
    var family = Family()
    /// Who's home, on the members' buttons (`RootView` keeps it following).
    @ObservedObject var people: PeopleModel
    /// The members' lists, for a child's chores left (`RootView` follows them).
    @ObservedObject var toDo: ToDoModel
    var countdowns: [Countdown] = []
    var openWeather: (() -> Void)?
    /// One tap on a member's button.
    var openMember: (UUID) -> Void = { _ in }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let days = Agenda.days(
                calendar.events, now: context.date,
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
                    next: Agenda.next(calendar.events, now: context.date), calendar: calendar.calendar,
                    weather: report, weatherAge: age, family: family, members: members,
                    countdowns: countdowns, openWeather: openWeather, openMember: openMember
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
}

/// The Home layout for given data, so previews and tests can feed it directly.
struct GlanceContent: View {
    let now: Date
    let access: CalendarAccess
    /// The calendars have been read: only then is an empty agenda a free one.
    var isLoaded = true
    /// Today first, then the coming days.
    let days: [AgendaDay]
    let next: CalendarEvent?
    let calendar: Calendar
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    /// Whose each event is: the initial in its disc, the names on the card.
    var family = Family()
    /// The family strip along the foot (#78): every member, one tap to their
    /// page. None without members.
    var members: [MemberTile] = []
    /// Settings › Countdowns: the Countdown card shows the nearest to come.
    var countdowns: [Countdown] = []
    var openWeather: (() -> Void)?
    var openMember: (UUID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topRow
            FrameRule().padding(.top, 10)
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    featured
                    HomeDayList(
                        days: HomeLayout.listDays(days), now: now, calendar: calendar, family: family,
                        showsEmpty: calendarsRead
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                sideColumn
            }
            .padding(.top, 18)
            .frame(maxHeight: .infinity, alignment: .top)
            if !members.isEmpty {
                FamilyStrip(tiles: members, look: .of(.frame), open: openMember)
                    .padding(.top, 14)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
        .padding(.bottom, members.isEmpty ? 0 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
    }

    /// An empty day means a free one, not one that couldn't be read.
    private var calendarsRead: Bool { access != .denied && isLoaded }

    /// Countdown (#52) over tomorrow's short list (#84); the days' weather is
    /// one tap on the weather away.
    @ViewBuilder private var sideColumn: some View {
        let tomorrow = HomeLayout.tomorrow(days).flatMap { day in
            calendarsRead || !(day.allDay.isEmpty && day.timed.isEmpty) ? day : nil
        }
        if tomorrow != nil || !Countdowns.upcoming(countdowns, now: now, calendar: calendar).isEmpty {
            VStack(spacing: 14) {
                CountdownCard(countdowns: countdowns, now: now, calendar: calendar)
                if let tomorrow {
                    HomeTomorrowCard(day: tomorrow, now: now, calendar: calendar, family: family)
                }
            }
            .frame(width: 300, alignment: .top)
        }
    }

    private var topRow: some View {
        HStack(alignment: .top, spacing: 22) {
            // The digits' line is taller than they are: the date tucks under them.
            VStack(alignment: .leading, spacing: -14) {
                let time = ClockText.time(now, locale: .autoupdatingCurrent, timeZone: calendar.timeZone)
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

    @ViewBuilder private var featured: some View {
        if access == .denied {
            AccessOffCard()
        } else if let next {
            let day = days.first { calendar.isDate($0.day, inSameDayAs: max(next.start, now)) }
            HomeEventCard(
                event: next, now: now, calendar: calendar, family: family,
                day: day ?? Agenda.days([next], from: max(next.start, now), count: 1, now: now, calendar: calendar)[0],
                days: days
            )
        } else if isLoaded, HomeLayout.isFree(days), let today = days.first {
            HomeFreeCard(today: today, now: now, calendar: calendar)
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
