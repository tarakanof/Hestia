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
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 14) {
                // Smaller than the clock and toned by the weather, so the two
                // don't read as one number (#84).
                Text(degrees(report.now.temperature))
                    .font(Frame.number(64))
                    .foregroundColor(HomeLayout.tone(celsius: report.now.temperature) == .warm
                        ? Frame.warmNumber : Frame.coldNumber)
                    .lineLimit(1)
                    .fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 15)
                    Text(highLowText(today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: nil))
                        .font(Frame.text(15, weight: .regular))
                    if let feels = report.now.feelsLike {
                        Text("Feels \(degrees(feels))").font(Frame.text(14, weight: .regular))
                    }
                    WeatherAgeMark(age: age, size: 12)
                }
                .foregroundColor(Frame.mute)
                .lineLimit(1)
                // Shrinks, then cuts, when the People column leaves it little
                // room (a long condition in Russian beside the rail).
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    WeatherNoteView(note: WeatherNote(report, now: now), size: 28)
                    // The source's credit goes wherever its data shows.
                    WeatherAttributionView(report: report)
                }
                .padding(.top, 6)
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
                VStack(spacing: 3) {
                    Text(hourText(column.date)).font(Frame.caps(12)).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: column.condition.symbol(daylight: column.isDaylight))
                        .font(.system(size: 18))
                        .foregroundColor(column.isWet ? Frame.rain : Frame.ink)
                        .frame(height: 22)
                    Text(degrees(column.temperature)).font(Frame.caps(14))
                    Text(verbatim: column.isWet ? column.precipitationChance.map(percent) ?? " " : " ")
                        .font(Frame.text(11, weight: .bold))
                        .foregroundColor(Frame.rain)
                }
                .padding(.vertical, 4)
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
                Text(leadText)
                    .font(Frame.serif(26))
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
                .font(Frame.serif(46).italic())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detailText)
                .font(Frame.text(16, weight: .medium))
                .opacity(0.92)
                .lineLimit(1)
            HomeTimelineView(
                timeline: HomeLayout.cardTimeline(days, now: now, calendar: calendar),
                featured: event.id, tint: .white
            )
            .padding(.top, 12)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(event.color.color, in: RoundedRectangle(cornerRadius: 22))
    }

    private var leadText: String {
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

/// Nothing left to come in the calendars: a quiet card with today's timeline.
struct HomeFreeCard: View {
    let today: AgendaDay
    let now: Date
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nothing coming up").font(Frame.serif(40).italic())
            Text("The calendars are clear for the next few days.")
                .font(Frame.text(16, weight: .medium))
                .foregroundColor(Frame.mute)
            HomeTimelineView(
                timeline: HomeLayout.timeline(today, now: now, calendar: calendar),
                featured: nil, tint: Frame.ink
            )
            .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

/// An all-day event of the day, as an outlined tag: "○ Recycling day +1".
private struct AllDayTag: View {
    let title: String
    let more: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle().strokeBorder(lineWidth: 2).frame(width: 13, height: 13)
            Text(title).font(Frame.text(14)).lineLimit(1)
            if more > 0 {
                Text(verbatim: "+\(more)").font(Frame.text(14, weight: .semibold)).opacity(0.8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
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
    private var laneHeight: CGFloat { timeline.lanes == 1 ? 22 : timeline.lanes == 2 ? 16 : 13 }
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
                            .font(Frame.caps(12))
                            .opacity(0.75)
                            .fixedSize()
                            .position(x: inset + CGFloat(tick.position) * width, y: 8)
                    }
                    if let now = timeline.now {
                        Text("NOW")
                            .font(Frame.caps(12))
                            .tracking(0.6)
                            .fixedSize()
                            .position(x: inset + CGFloat(now) * width, y: 8)
                    }
                }
            }
            .frame(height: 16)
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

/// Today under its caps label and a thick rule, scrolling, opened at the
/// event on now or next (#84); then the days after tomorrow with events
/// (tomorrow has its own card). Runs off the bottom of the page, fading.
struct HomeDayList: View {
    @Environment(\.calendarScrolls) private var scrolls
    /// Today first.
    let days: [AgendaDay]
    let now: Date
    let calendar: Calendar
    let family: Family
    /// Says "Nothing planned" for an empty today; off when calendars can't
    /// be read, so an empty day isn't mistaken for a free one.
    var showsEmpty = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let today = days.first {
                header(today)
                list.mask(
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var list: some View {
        let target = HomeLayout.scrollTarget(days)
        // Every timed event over, which the list says.
        let isDone = days.first.map { !$0.timed.isEmpty && HomeLayout.unfinished($0).isEmpty } ?? false
        if scrolls {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    rows(days, isDone: isDone).padding(.bottom, 24)
                }
                // Again only when it moves (an event ends), so a finger
                // reading the morning isn't pulled back every minute.
                .onAppear {
                    if let target { proxy.scrollTo(target, anchor: .top) }
                    // Where it opened, no titles: for the check on the iPad.
                    Log.display.notice("home list opened at \(Self.place(target), privacy: .public)")
                }
                .onChange(of: target) { target in
                    if let target { proxy.scrollTo(target, anchor: .top) }
                }
            }
            // A new day starts from a fresh list: no offset carries over midnight.
            .id(days.first?.day)
        } else {
            // Snapshots: `ImageRenderer` draws nothing inside a `ScrollView`,
            // so the rows above the opening place are left out instead.
            Color.clear
                .overlay(alignment: .top) {
                    rows(HomeLayout.from(target, in: days), isDone: isDone)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
        }
    }

    private static func place(_ target: HomeScrollTarget?) -> String {
        switch target {
        case nil: "the top"
        case .row: "now or next"
        case .endOfToday: "today's end"
        case .allDay: "today's all-day events"
        }
    }

    /// `isDone`: today's timed events are all over.
    private func rows(_ days: [AgendaDay], isDone: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(days, id: \.day) { day in
                if calendar.isDate(day.day, inSameDayAs: now) {
                    events(day, isDone: isDone)
                    if isDone {
                        Text("Nothing more today")
                            .font(Frame.serif(22)).foregroundColor(Frame.mute)
                            .padding(.top, 10)
                            .id(HomeScrollTarget.endOfToday)
                    }
                } else if !(day.allDay.isEmpty && day.timed.isEmpty) {
                    VStack(alignment: .leading, spacing: 0) {
                        header(day)
                        events(day)
                    }
                    .padding(.top, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Today needs no date: it is under the clock (#84).
    private func header(_ day: AgendaDay) -> some View {
        let isToday = calendar.isDate(day.day, inSameDayAs: now)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text((isToday ? String(localized: "Today", bundle: .app, locale: .app) : day.day.formatted(.appDateTime.weekday(.wide))).uppercased())
                    .font(Frame.caps(15)).tracking(1)
                if !isToday {
                    Text(day.day.formatted(.appDateTime.day().month(.wide)))
                        .font(Frame.serif(22)).foregroundColor(Frame.mute)
                }
            }
            FrameRule()
        }
    }

    /// All-day events come after the finished timed ones, so the list can
    /// open with them in view (`HomeLayout.scrollTarget`).
    @ViewBuilder private func events(_ day: AgendaDay, isDone: Bool = false) -> some View {
        if day.allDay.isEmpty && day.timed.isEmpty && showsEmpty && !isDone {
            Text("Nothing planned")
                .font(Frame.serif(22)).foregroundColor(Frame.mute)
                .padding(.top, 10)
        }
        let finished = HomeLayout.finished(day)
        ForEach(finished) { row($0, on: day) }
        if !day.allDay.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(day.allDay) { event in
                    HomeDayRow(event: event, time: .allDay, isOver: false, family: family)
                }
            }
            .id(HomeScrollTarget.allDay(finished: finished.count))
        }
        ForEach(HomeLayout.unfinished(day)) { row($0, on: day) }
    }

    private func row(_ entry: AgendaEntry, on day: AgendaDay) -> some View {
        HomeDayRow(
            event: entry.event, time: HomeDayRow.Time(entry, on: day, now: now, calendar: calendar),
            isOver: entry.isOver, family: family
        )
        .id(HomeScrollTarget.row(day: day.day, id: entry.id))
    }
}

/// Tomorrow, short, in the right column (#84): a few rows and how many more.
struct HomeTomorrowCard: View {
    static let limit = 5

    let day: AgendaDay
    let now: Date
    let calendar: Calendar
    let family: Family

    var body: some View {
        let shown = HomeLayout.trimmed(day, limit: Self.limit)
        let more = day.allDay.count + day.timed.count - shown.allDay.count - shown.timed.count
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "Tomorrow", bundle: .app, locale: .app).uppercased())
                .font(Frame.caps(13)).tracking(1).foregroundColor(Frame.mute)
                .padding(.bottom, 6)
            ForEach(shown.allDay) { event in
                row(event, time: .allDay)
            }
            ForEach(shown.timed) { entry in
                row(entry.event, time: HomeDayRow.Time(entry, on: day, now: now, calendar: calendar))
            }
            if more > 0 {
                Text("+ \(more) more")
                    .font(Frame.text(14, weight: .semibold)).foregroundColor(Frame.mute)
                    .padding(.top, 4)
            } else if day.allDay.isEmpty && day.timed.isEmpty {
                Text("Nothing planned").font(Frame.serif(20)).foregroundColor(Frame.mute)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 20))
    }

    private func row(_ event: CalendarEvent, time: HomeDayRow.Time) -> some View {
        VStack(spacing: 0) {
            Divider().overlay(Frame.hairline)
            HStack(spacing: 8) {
                time.text
                    .font(Frame.caps(13))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 54, alignment: .leading)
                PersonDisc(owner: family.whose(event), color: event.color.color, size: 20)
                Text(event.title).font(Frame.text(15)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .opacity(event.shade)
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
        HStack(spacing: 12) {
            time.text
                .font(Frame.caps(14))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 66, alignment: .leading)
            PersonDisc(owner: family.whose(event), color: event.color.color)
            Text(event.title)
                .font(Frame.text(18))
                .lineLimit(1)
                .layoutPriority(1)
            if let place = event.location {
                Text(place)
                    .font(Frame.text(15, weight: .regular))
                    .foregroundColor(Frame.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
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
