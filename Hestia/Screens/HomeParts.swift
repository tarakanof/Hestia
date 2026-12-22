import HestiaKit
import SwiftUI

// The parts of Frame's Home page (`GlanceContent`). Their layout logic is
// `HomeLayout` in HestiaKit.

// MARK: Weather

/// The temperature with the condition and "High · Low", "Feels", the serif
/// note on the right, and the next twelve hours under them.
struct HomeWeather: View {
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 12) {
                // Smaller than the clock and toned by the weather, so the two
                // don't read as one number (#84).
                Text(degrees(report.now.temperature))
                    .font(Frame.number(78))
                    .foregroundColor(HomeLayout.tone(celsius: report.now.temperature) == .warm
                        ? Frame.warmNumber : Frame.coldNumber)
                    .lineLimit(1)
                    .fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 13)
                        .foregroundColor(Frame.ink)
                    Text(highLowText(today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: nil))
                        .font(Frame.text(14, weight: .regular))
                    if let feels = report.now.feelsLike {
                        Text("Feels \(degrees(feels))").font(Frame.text(12, weight: .regular))
                    }
                    WeatherAgeMark(age: age, size: 11)
                }
                .foregroundColor(Frame.mute)
                .lineLimit(1)
                // Shrinks, then cuts, when the People column leaves it little
                // room (a long condition in Russian beside the rail).
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    WeatherNoteView(note: WeatherNote(report, now: now), size: 23)
                    // The source's credit goes wherever its data shows.
                    WeatherAttributionView(report: report, size: 9)
                }
                .padding(.top, 4)
            }
            HomeHourStrip(columns: HomeLayout.columns(report.hours(from: now, count: 12), step: 2, count: 6))
        }
    }
}

/// Every other hour: time, sky and temperature, rain columns tinted with
/// their chance, and a thin temperature curve over a faint fill behind.
struct HomeHourStrip: View {
    let columns: [HomeHourColumn]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(columns, id: \.date) { column in
                VStack(spacing: 1) {
                    Text(hourText(column.date)).font(Frame.caps(10)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: column.condition.symbol(daylight: column.isDaylight))
                        .font(.system(size: 14))
                        .foregroundColor(column.isWet ? Frame.rain : Frame.ink)
                        .frame(height: 18)
                    Text(degrees(column.temperature)).font(Frame.caps(12))
                    Text(verbatim: column.isWet ? column.precipitationChance.map(percent) ?? " " : " ")
                        .font(Frame.text(9.5, weight: .bold))
                        .foregroundColor(Frame.rain)
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(column.isWet ? Frame.rainFill.opacity(0.85) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .background(TemperatureCurve(points: HomeLayout.curve(columns.map(\.temperature))))
    }

    private func percent(_ chance: Double) -> String {
        "\(Int((chance * 100).rounded()))%"
    }
}

/// The curve through each column's middle, flat out to the edges.
private struct TemperatureCurve: View {
    let points: [Double]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let step = size.width / CGFloat(max(points.count, 1))
            // The curve runs through the icons, under the times.
            let band = (top: size.height * 0.27, height: size.height * 0.3)
            let line = Path { path in
                guard let first = points.first, let last = points.last else { return }
                func y(_ value: Double) -> CGFloat { band.top + (1 - value) * band.height }
                path.move(to: CGPoint(x: 0, y: y(first)))
                for (index, value) in points.enumerated() {
                    path.addLine(to: CGPoint(x: step * (CGFloat(index) + 0.5), y: y(value)))
                }
                path.addLine(to: CGPoint(x: size.width, y: y(last)))
            }
            var fill = line
            let _ = fill.addLines([CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)])
            ZStack {
                fill.fill(LinearGradient(
                    colors: [Frame.warm.opacity(0.14), Frame.warm.opacity(0)], startPoint: .top, endPoint: .bottom
                ))
                line.stroke(Frame.warm.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Whose an event is

extension EventOwner {
    /// "Everyone", or the name.
    var name: String {
        switch self {
        case .everyone: String(localized: "Everyone", bundle: .app, locale: .app)
        case .named(let name): name
        }
    }
}

/// The person's initial (or a star) in a disc of the event's colour.
struct PersonDisc: View {
    let owner: EventOwner
    let color: Color
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            Circle().fill(color)
            if owner == .everyone {
                Image(systemName: "star.fill").font(.system(size: size * 0.45, weight: .bold))
            } else if let initial = owner.initial {
                Text(initial).font(.system(size: size * 0.5, weight: .heavy)).lineLimit(1)
            }
        }
        .foregroundColor(.white)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: The featured event

/// The current or next event, big in its colour: how long is left or how
/// soon it starts, the title, whose it is and when, an all-day event of the
/// day as a tag, and today's timeline.
struct HomeEventCard: View {
    let event: CalendarEvent
    let now: Date
    let calendar: Calendar
    let family: Family
    /// The day the event is on (today, unless nothing is left today).
    let day: AgendaDay
    /// Today first, then the coming days: the timeline is today's.
    let days: [AgendaDay]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 12) {
                Text(Self.lead(event, now: now, calendar: calendar))
                    .font(Frame.serif(20))
                    .opacity(0.92)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    // The all-day tag gives way first.
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if let allDay = day.allDay.first {
                    AllDayTag(title: allDay.title, more: day.allDay.count - 1)
                }
            }
            Text(event.title)
                .font(Frame.serif(36).italic())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detailText)
                .font(Frame.text(14, weight: .medium))
                .opacity(0.92)
                .lineLimit(1)
            HomeTimelineView(
                timeline: HomeLayout.cardTimeline(days, now: now, calendar: calendar),
                featured: event.id, tint: .white
            )
            .padding(.top, 10)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(event.color.color, in: RoundedRectangle(cornerRadius: 16))
    }

    /// "Now, 20 min left", "In 40 min", "Tomorrow, 12:00", or the weekday and time.
    static func lead(_ event: CalendarEvent, now: Date, calendar: Calendar) -> String {
        switch HomeLayout.lead(event, now: now, calendar: calendar) {
        case .now(let left): String(localized: "Now, \(left.text) left", bundle: .app, locale: .app)
        case .soon(let wait): String(localized: "In \(wait.text)", bundle: .app, locale: .app)
        case .tomorrow(let at): String(localized: "Tomorrow, \(at.formatted(Self.time))", bundle: .app, locale: .app)
        case .later(let at): at.formatted(.appDateTime.weekday(.wide).hour().minute()).capitalizedFirst
        }
    }

    /// "Everyone · since 16:00, until 18:00", or "Mila · 16:30–17:30".
    private var detailText: String {
        let who = family.whose(event).name
        let (start, end) = (shown(event.start), shown(event.end))
        let when = event.start <= now
            ? String(localized: "since \(start), until \(end)", bundle: .app, locale: .app)
            : "\(start)–\(end)"
        return who.isEmpty ? when : "\(who) · \(when)"
    }

    /// A time on the card's day, or with its weekday when on another (an
    /// overnight event).
    private func shown(_ date: Date) -> String {
        calendar.isDate(date, inSameDayAs: day.day)
            ? date.formatted(Self.time)
            : date.formatted(.appDateTime.weekday(.abbreviated).hour().minute())
    }

    static var time: Date.FormatStyle { Date.FormatStyle.appDateTime.hour().minute() }
}

/// Nothing left today: still today's card, in a deep colour, saying so (or
/// that plans may be missing), with what comes next and today's hours.
struct HomeFreeCard: View {
    let today: AgendaDay
    let days: [AgendaDay]
    /// The next event, whenever it is.
    let next: CalendarEvent?
    let now: Date
    let calendar: Calendar
    var coverage = ScheduleCoverage.confirmed

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            headline
                .font(Frame.serif(34).italic())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if case .allDay(_, let more) = HomeLayout.free(days) {
                HStack(spacing: 6) {
                    Text("ALL DAY")
                    if more > 0 { Text(verbatim: "+\(more)") }
                }
                .font(Frame.text(12, weight: .bold))
                .tracking(1.2)
                .opacity(0.85)
            }
            if let next {
                Text(verbatim: HomeEventCard.lead(next, now: now, calendar: calendar) + " · " + next.title)
                    .font(Frame.text(14, weight: .medium))
                    .opacity(0.85)
                    .lineLimit(1)
            }
            HomeTimelineView(
                timeline: HomeLayout.timeline(today, now: now, calendar: calendar),
                featured: nil, tint: .white
            )
            .padding(.top, 10)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.deep, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Today's all-day event when it has one, so the card never says
    /// nothing is planned above a birthday in the list.
    private var headline: Text {
        switch HomeLayout.free(days) {
        case .allDay(let title, _): return Text(verbatim: title)
        case .done:
            return Text(CoverageText.empty(coverage, free: String(localized: "Nothing more today", bundle: .app, locale: .app)))
        case .empty:
            return Text(CoverageText.empty(coverage, free: String(localized: "Nothing planned today", bundle: .app, locale: .app)))
        }
    }
}

/// An all-day event of the day, as an outlined tag: "○ Recycling day +1".
private struct AllDayTag: View {
    let title: String
    let more: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle().strokeBorder(lineWidth: 2).frame(width: 11, height: 11)
            Text(title).font(Frame.text(12)).lineLimit(1)
            if more > 0 {
                Text(verbatim: "+\(more)").font(Frame.text(12, weight: .semibold)).opacity(0.8)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.2), in: Capsule())
        .frame(maxWidth: 260, alignment: .trailing)
    }
}

/// The hours from 3 to 21 on a faint track: the day's events as pills (the
/// featured one filled), NOW as a line, and the hours under it.
struct HomeTimelineView: View {
    let timeline: HomeTimeline
    let featured: String?
    let tint: Color

    /// Room at each end, so the first and last hours' labels fit.
    private let inset: CGFloat = 14
    /// Pills thin out a little when events overlap.
    private var laneHeight: CGFloat { timeline.lanes == 1 ? 18 : timeline.lanes == 2 ? 14 : 11 }
    private var height: CGFloat { CGFloat(timeline.lanes) * laneHeight + 6 }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let width = geometry.size.width - 2 * inset
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 13).fill(tint.opacity(0.14))
                    ForEach(timeline.pills) { pill in
                        let x = inset + CGFloat(pill.start) * width
                        let w = max(CGFloat(pill.end - pill.start) * width, 26)
                        pillShape(pill, height: laneHeight - 2)
                            .frame(width: w, height: laneHeight - 2)
                            .offset(x: x, y: 3 + CGFloat(pill.lane) * laneHeight + 1)
                    }
                    if let now = timeline.now {
                        Capsule()
                            .fill(tint)
                            .frame(width: 3, height: height + 6)
                            .offset(x: inset + CGFloat(now) * width - 1.5, y: -3)
                    }
                }
            }
            .frame(height: height)

            GeometryReader { geometry in
                let width = geometry.size.width - 2 * inset
                ZStack(alignment: .topLeading) {
                    ForEach(timeline.ticks.filter { !$0.isHidden }, id: \.hour) { tick in
                        Text(verbatim: "\(tick.hour)")
                            .font(Frame.caps(10))
                            .opacity(0.75)
                            .fixedSize()
                            .position(x: inset + CGFloat(tick.position) * width, y: 8)
                    }
                    if let now = timeline.now {
                        Text("NOW")
                            .font(Frame.caps(10))
                            .tracking(0.6)
                            .fixedSize()
                            .position(x: inset + CGFloat(now) * width, y: 8)
                    }
                }
            }
            .frame(height: 14)
        }
        .foregroundColor(tint)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func pillShape(_ pill: HomeTimeline.Pill, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: height / 2)
        if pill.id == featured {
            shape.fill(tint)
        } else {
            shape.fill(tint.opacity(0.12))
                .overlay(shape.strokeBorder(tint, lineWidth: 2))
                .opacity(pill.isOver ? 0.45 : 1)
        }
    }
}

// MARK: The coming days

/// Home's one scroll (#91): the lead (the Today card), then what is left of
/// today, tomorrow and the days after with events, each under its caps label and a
/// thick rule. Runs to the foot of the page and scrolls when it runs over.
struct HomeDayList<Lead: View>: View {
    @Environment(\.calendarScrolls) private var scrolls
    /// Today first.
    let days: [AgendaDay]
    let now: Date
    let calendar: Calendar
    let family: Family
    /// What opens the scroll and leaves with it: the Today card (#91).
    @ViewBuilder var lead: Lead

    var body: some View {
        Group {
            if scrolls {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        lead
                        rows
                    }
                    .padding(.bottom, 24)
                }
                // A new day starts from the top.
                .id(days.first?.day)
            } else {
                // Snapshots: `ImageRenderer` draws nothing inside a `ScrollView`.
                Color.clear
                    .overlay(alignment: .top) {
                        VStack(alignment: .leading, spacing: 0) {
                            lead
                            rows
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .clipped()
            }
        }
        .mask(
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var rows: some View {
        // A day with nothing (today included: the Today card says so) is left out.
        let shown = HomeLayout.ahead(days).filter { !($0.allDay.isEmpty && $0.timed.isEmpty) }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.day) { index, day in
                header(day).padding(.top, index == 0 ? 0 : 18)
                events(day)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// TODAY, TOMORROW, then the weekday, with the date in serif beside it.
    /// Today needs no date: it is under the clock (#84).
    private func header(_ day: AgendaDay) -> some View {
        let isToday = calendar.isDate(day.day, inSameDayAs: now)
        let label: String
        if isToday {
            label = String(localized: "Today", bundle: .app, locale: .app)
        } else if calendar.isDate(day.day, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now) ?? now) {
            label = String(localized: "Tomorrow", bundle: .app, locale: .app)
        } else {
            label = day.day.formatted(.appDateTime.weekday(.wide))
        }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label.uppercased()).font(Frame.caps(12.5)).tracking(1.2)
                if !isToday {
                    Text(day.day.formatted(.appDateTime.day().month(.wide)))
                        .font(Frame.serif(18)).foregroundColor(Frame.mute)
                }
            }
            FrameRule(height: 2)
        }
        .padding(.bottom, 4)
    }

    /// All-day events first, then the timed ones.
    @ViewBuilder private func events(_ day: AgendaDay) -> some View {
        ForEach(day.allDay) { event in
            HomeDayRow(event: event, time: .allDay, isOver: false, family: family)
        }
        ForEach(day.timed) { entry in
            HomeDayRow(
                event: entry.event, time: HomeDayRow.Time(entry, on: day, now: now, calendar: calendar),
                isOver: entry.isOver, family: family
            )
        }
    }
}

/// One event: the time (ALL DAY, or NOW in red), the person's disc, the
/// title in bold and the place in grey. Finished events fade.
struct HomeDayRow: View {
    enum Time {
        case allDay, now
        case at(String)

        /// A timed event's time column on `day`.
        init(_ entry: AgendaEntry, on day: AgendaDay, now: Date, calendar: Calendar) {
            if HomeLayout.isNow(entry, on: day, now: now, calendar: calendar) {
                self = .now
                return
            }
            switch entry.time {
            case .starts(let start): self = .at(start.formatted(HomeEventCard.time))
            case .ends(let end): self = .at("…" + end.formatted(HomeEventCard.time))
            case .allDay: self = .allDay
            }
        }

        var text: Text {
            switch self {
            case .allDay: Text("ALL DAY")
            case .now: Text("NOW").foregroundColor(Frame.alert)
            case .at(let text): Text(verbatim: text)
            }
        }
    }

    let event: CalendarEvent
    let time: Time
    let isOver: Bool
    let family: Family

    var body: some View {
        HStack(spacing: 10) {
            time.text
                .font(Frame.caps(11.5))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 60, alignment: .leading)
            PersonDisc(owner: family.whose(event), color: event.color.color, size: 21)
            Text(event.title)
                .font(Frame.text(15.5))
                .lineLimit(1)
                .layoutPriority(1)
            if let place = event.location {
                Text(place)
                    .font(Frame.text(12.5, weight: .regular))
                    .foregroundColor(Frame.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .opacity(isOver ? 0.4 : event.shade)
    }
}

// MARK: Text

extension HomeDuration {
    /// "20 min", "1 h 35 min", "4 h".
    var text: String {
        switch (hours, minutes) {
        case (0, let m): String(localized: "\(m) min", bundle: .app, locale: .app)
        case (let h, 0): String(localized: "\(h) h", bundle: .app, locale: .app)
        case (let h, let m): String(localized: "\(h) h \(m) min", bundle: .app, locale: .app)
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
