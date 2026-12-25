import HestiaKit
import SwiftUI

/// The Paper theme (design note "Look and themes"): quiet editorial. A thin
/// serif clock on paper, hairlines, thin colour marks; New York and SF.
enum Paper {
    static let paper = Color(red: 0.953, green: 0.937, blue: 0.906)  // #F3EFE7
    static let ink = Color(red: 0.114, green: 0.106, blue: 0.094)  // #1D1B18
    static let mute = Color(red: 0.478, green: 0.447, blue: 0.408)  // #7A7268
    static let rule = Color(red: 0.847, green: 0.820, blue: 0.769)  // #D8D1C4
    static let hairline = Color(red: 0.878, green: 0.851, blue: 0.800)  // #E0D9CC
    /// Today's number and the line for now on the Calendar pages.
    static let accent = Color(red: 0.886, green: 0.341, blue: 0.298)  // #E2574C
    static let nightClock = Color(red: 0.231, green: 0.184, blue: 0.145)  // #3B2F25
    static let nightText = Color(red: 0.173, green: 0.141, blue: 0.114)  // #2C241D

    static func serif(_ size: CGFloat, weight: Font.Weight = .light) -> Font {
        .system(size: size, weight: weight, design: .serif).monospacedDigit()
    }

    static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func time(_ date: Date) -> String {
        ClockText.time(date, locale: .app, timeZone: .autoupdatingCurrent)
    }

    /// "Tuesday, 8 December", in the iPad's language and region.
    static func longDate(_ date: Date) -> String {
        date.formatted(.appDateTime.weekday(.wide).day().month(.wide))
    }
}

/// Paper Ambient: the date, a large thin serif clock, a hairline, then what's
/// next. Weather joins the bottom row with #5.
struct PaperAmbient: View {
    let now: Date
    let next: CalendarEvent?
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Paper.longDate(now)).font(Paper.text(22)).foregroundColor(Paper.mute)
            Text(Paper.time(now))
                .rollingDigits(Paper.time(now))
                .font(Paper.serif(300))
                .tracking(-8)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Rectangle().fill(Paper.rule).frame(height: 1)
            HStack(alignment: .top, spacing: 28) {
                if let next {
                    Circle().fill(next.color.color).frame(width: 14, height: 14).padding(.top, 14)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(next.title).font(Paper.serif(44, weight: .regular)).lineLimit(1)
                        Text(PaperWhen.text(Agenda.when(next, now: now, calendar: calendar), calendar: next.calendarTitle))
                            .font(Paper.text(20)).foregroundColor(Paper.mute)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 150, alignment: .top)
            .padding(.top, 30)
        }
        .padding(.horizontal, 72)
        .padding(.top, 60)
        .foregroundColor(Paper.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.paper.ignoresSafeArea())
    }
}

/// Paper's Home (Glance, and Active's Today): the header with its engraved
/// scene (#152) over a hairline, Today and then Tomorrow as quiet lists, the countdown and the next days
/// beside them, and the family along the foot.
struct PaperGlance: View {
    let now: Date
    let access: CalendarAccess
    /// Whether every plan for the days is here: only then is an empty day a
    /// free one.
    var coverage = ScheduleCoverage.confirmed
    let days: [AgendaDay]
    var calendar: Calendar = .autoupdatingCurrent
    /// Nil hides the temperature; a tap on it opens the weather screen.
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    /// The level of the warning that holds or is near (#155).
    var warning: WeatherWarning.Level?
    var members: [MemberTile] = []
    var countdowns: [Countdown] = []
    var openWeather: (() -> Void)?
    var openMember: (UUID) -> Void = { _ in }

    var body: some View {
        // As Frame's: the weather now over the city, on the hairline.
        let scene = HeaderScene(weather, now: now)
        GeometryReader { page in
            let moonInset = PaperHomeHeader.moonInset(width: page.size.width, now: now)
            VStack(spacing: 0) {
                PaperHomeHeader(
                    now: now, scene: scene, weather: weather, weatherAge: weatherAge, warning: warning, openWeather: openWeather,
                    moonInset: moonInset
                )
                content
            }
            // On Glance the first touch only wakes the panel.
            .skySigns(
                moon: scene.moon, wind: weather == nil ? nil : scene.wind, height: PaperHomeHeader.height, moonInset: moonInset,
                look: WeatherLook(.paper), isWindBelow: true, isOn: openWeather != nil
            )
        }
        .foregroundColor(Paper.ink)
        .background(Paper.paper.ignoresSafeArea())
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Paper.ink.opacity(0.7)).frame(height: 1)
            HStack(alignment: .top, spacing: 0) {
                agenda
                if HomeCardColumn.hasCards(countdowns: countdowns, weather: weather, now: now, calendar: calendar) {
                    Rectangle().fill(Paper.hairline).frame(width: 1).padding(.horizontal, 28)
                    HomeCardColumn(
                        theme: .paper, countdowns: countdowns, weather: weather, now: now, calendar: calendar,
                        openWeather: openWeather
                    )
                    .frame(width: 260, alignment: .top)
                }
            }
            .padding(.top, 15)
            .frame(maxHeight: .infinity, alignment: .top)
            if !members.isEmpty {
                FamilyStrip(tiles: members, look: .of(.paper), open: openMember)
                    .padding(.top, 14)
            }
        }
        .padding(.horizontal, PaperHomeHeader.margin)
        .padding(.bottom, members.isEmpty ? 0 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var agenda: some View {
        if access == .denied {
            VStack(alignment: .leading, spacing: 8) {
                Text("Calendars are off").font(Paper.serif(34, weight: .regular))
                Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                    .font(Paper.text(18)).foregroundColor(Paper.mute)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            // An overlay, so long days take the room left and never push the
            // family off the screen; they fade out at the bottom.
            Color.clear
                .overlay(alignment: .top) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Without calendars the days themselves say so.
                        if !coverage.hasNoCalendars {
                            CoverageLine(coverage: coverage, now: now, calendar: calendar, look: .of(.paper), size: 16)
                        }
                        if let today = days.first {
                            PaperDayList(title: "Today", day: today, coverage: coverage)
                        }
                        if days.count > 1 {
                            PaperDayList(title: "Tomorrow", day: days[1], coverage: coverage)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
                .background(GeometryReader { box in
                    Color.clear.preference(key: HomeRowFrames.self, value: [HomeRowFrames.page: box.frame(in: .global)])
                })
                .mask(
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36)
                    }
                )
        }
    }
}

private struct PaperDayList: View {
    let title: LocalizedStringKey
    let day: AgendaDay
    var coverage = ScheduleCoverage.confirmed
    /// Few enough that Tomorrow still shows under a busy Today.
    private let maxRows = 5

    var body: some View {
        let shown = HomeLayout.trimmed(day, limit: maxRows)
        let rows = shown.allDay.map { ($0, nil as AgendaEntry?) } + shown.timed.map { ($0.event, $0 as AgendaEntry?) }
        let hidden = day.allDay.count + day.timed.count - rows.count
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Paper.serif(30, weight: .regular)).padding(.bottom, 8)
            if rows.isEmpty {
                Text(CoverageText.empty(coverage, free: String(localized: "Nothing planned", bundle: .app, locale: .app)))
                    .font(Paper.text(20)).foregroundColor(Paper.mute)
                    .padding(.top, 10)
            }
            ForEach(rows, id: \.0.id) { event, entry in
                VStack(spacing: 0) {
                    Rectangle().fill(Paper.hairline).frame(height: 1)
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(PaperWhen.row(entry))
                            .font(Paper.text(19).monospacedDigit())
                            .foregroundColor(Paper.mute)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 92, alignment: .leading)
                        Circle().fill(event.color.color).frame(width: 10, height: 10)
                        Text(event.title).font(Paper.text(22)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(event.calendarTitle).font(Paper.text(16)).foregroundColor(Paper.mute).lineLimit(1)
                    }
                    .padding(.vertical, 7)
                    .opacity(entry?.isOver == true ? 0.4 : 1)
                }
                .background(GeometryReader { box in
                    Color.clear.preference(key: HomeRowFrames.self, value: [event.id: box.frame(in: .global)])
                })
            }
            if hidden > 0 {
                Text("+ \(hidden) more").font(Paper.text(15)).foregroundColor(Paper.mute)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Paper Night: black, a dim serif clock in the middle and the date under it.
struct PaperNight: View {
    let now: Date

    var body: some View {
        VStack(spacing: 18) {
            Text(Paper.time(now))
                .rollingDigits(Paper.time(now))
                .font(Paper.serif(200))
                .tracking(-4)
                .foregroundColor(Paper.nightClock)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(Paper.longDate(now)).font(Paper.text(20)).foregroundColor(Paper.nightText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}

/// Paper's countdown: a small label, the title in serif, the date, and the
/// days left in a thin serif, over a hairline.
struct PaperCountdown: View {
    let title: String
    let date: Date?
    let days: Int
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Countdown").font(Paper.serif(19, weight: .regular).italic()).foregroundColor(Paper.mute)
            Text(title)
                .font(Paper.serif(24, weight: .regular))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if days == 0 {
                Text("TODAY").font(Paper.serif(44)).foregroundColor(Paper.accent)
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(days)").font(Paper.serif(64)).lineLimit(1).minimumScaleFactor(0.5)
                    Text(unit.lowercased()).font(Paper.text(17)).foregroundColor(Paper.mute)
                }
            }
            if let date {
                Text(date, format: .appDateTime.day().month(.wide).year())
                    .font(Paper.text(15)).foregroundColor(Paper.mute)
                    .lineLimit(1)
            }
            Rectangle().fill(Paper.rule).frame(height: 1).padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Paper's next days: hairline rows of day, sky, low and high.
struct PaperNextDays: View {
    let days: [DayForecast]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Next days").font(Paper.serif(19, weight: .regular).italic()).foregroundColor(Paper.mute)
                .padding(.bottom, 8)
            ForEach(days, id: \.date) { day in
                Rectangle().fill(Paper.hairline).frame(height: 1)
                HStack(spacing: 10) {
                    Text(day.date.formatted(.appDateTime.weekday(.abbreviated)))
                        .font(Paper.text(17))
                        .lineLimit(1)
                        .frame(width: 44, alignment: .leading)
                    Image(systemName: day.condition.symbol())
                        .font(.system(size: 17, weight: .light))
                        .frame(width: 28)
                    Spacer(minLength: 4)
                    Text(day.low.map(degrees) ?? "")
                        .font(Paper.serif(19)).foregroundColor(Paper.mute)
                    Text(degrees(day.high))
                        .font(Paper.serif(19, weight: .regular))
                        .frame(minWidth: 40, alignment: .trailing)
                }
                .lineLimit(1)
                .padding(.vertical, 8)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Paper's words for times: lower-case and plain.
enum PaperWhen {
    static func row(_ entry: AgendaEntry?) -> String {
        guard let entry else { return String(localized: "all day", bundle: .app, locale: .app) }
        let time = Date.FormatStyle.appDateTime.hour().minute()
        switch entry.time {
        case .starts(let start): return start.formatted(time)
        case .ends(let end): return "…" + end.formatted(time)
        case .allDay: return String(localized: "all day", bundle: .app, locale: .app)
        }
    }

    static func text(_ when: AgendaWhen, calendar title: String) -> String {
        let time = Date.FormatStyle.appDateTime.hour().minute()
        let when: String = switch when {
        case .now(let until): String(localized: "Now, until \(until.formatted(time))", bundle: .app, locale: .app)
        case .today(let at): at.formatted(time)
        case .tomorrow(let at): String(localized: "Tomorrow \(at.formatted(time))", bundle: .app, locale: .app)
        case .later(let at): at.formatted(.appDateTime.weekday().day().hour().minute())
        }
        return [when, title].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
