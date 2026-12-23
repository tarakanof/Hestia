import HestiaKit
import SwiftUI

// The parts of Frame's Home page (`GlanceContent`). Their layout logic is
// `HomeLayout` in HestiaKit.

// MARK: Weather

/// The header's middle: the temperature, then the advice big with the
/// condition, "High · Low", "Feels" and the source's credit under it.
struct HomeWeather: View {
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?
    /// By the sky behind it (#115).
    var ink = HeaderInk(isLight: false)

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // Toned by the weather, so it doesn't read as a second clock (#84).
            Text(degrees(report.now.temperature))
                .font(Frame.number(46))
                .foregroundColor(HomeLayout.tone(celsius: report.now.temperature) == .warm
                    ? ink.warm : ink.cold)
                .lineLimit(1)
                .fixedSize()
            VStack(alignment: .leading, spacing: 3) {
                WeatherNoteView(note: WeatherNote(report, now: now), size: 21, alignment: .leading)
                HStack(spacing: 10) {
                    ConditionLabel(condition: report.now.condition, daylight: report.now.isDaylight, size: 11)
                    Text(highLowText(
                        today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: report.now.feelsLike
                    ))
                    .font(Frame.text(13, weight: .regular))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                HStack(spacing: 10) {
                    WeatherAgeMark(age: age, size: 11, tint: ink.text)
                    // The source's credit goes wherever its data shows.
                    WeatherAttributionView(report: report, tint: ink.text, onDark: ink.isLight, size: 10)
                }
            }
        }
    }
}

/// The forecast across the page, under the date.
struct HomeForecast: View {
    let report: WeatherReport
    let now: Date

    var body: some View {
        HomeHourStrip(columns: HomeLayout.columns(report.hours(from: now, count: 12), step: 1, count: 12))
    }
}

/// Each column: the hour, sky and temperature, rain columns tinted with
/// their chance, and a thin temperature curve over a faint fill behind.
struct HomeHourStrip: View {
    let columns: [HomeHourColumn]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(columns, id: \.date) { column in
                VStack(spacing: 1) {
                    Text(hourText(column.date)).font(Frame.caps(11)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: column.condition.symbol(daylight: column.isDaylight))
                        .font(.system(size: 14))
                        .foregroundColor(column.isWet ? Frame.rain : Frame.ink)
                        .frame(height: 18)
                    Text(degrees(column.temperature)).font(Frame.number(19)).lineLimit(1)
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
    /// In place of the initial: a lesson's book.
    var symbol: String?

    var body: some View {
        ZStack {
            Circle().fill(color)
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.45, weight: .bold))
            } else if owner == .everyone {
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

// MARK: The coming days

/// Whose plans the agenda holds (#107): the person picked, or Everyone, over a
/// rule. Only "Plans" for a panel without members.
struct HomeWhose: View {
    let member: FamilyMember?
    let hasMembers: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                if let member { MemberPicture(member: member, size: 28) }
                Group {
                    if let member {
                        Text(verbatim: member.name)
                    } else if hasMembers {
                        Text("Everyone")
                    } else {
                        Text("Plans")
                    }
                }
                .font(Frame.heading(25))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            Rectangle().fill(Frame.ink).frame(height: 1.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The agenda's one scroll (#91): whose plans they are and what the day says
/// when it has none, then what is left of today, and tomorrow and the days
/// after with events, each under its heading and a rule. Another day (#107)
/// shows alone and whole, what is over included, and so does today once the
/// time scale leaves now (#112): then the row on at the cursor, or the next
/// one, is lit and kept in view. Fills its card and scrolls when it runs over.
struct HomeDayList<Lead: View>: View {
    @Environment(\.calendarScrolls) private var scrolls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Today first; or the one other day.
    let days: [AgendaDay]
    let now: Date
    let calendar: Calendar
    let family: Family
    /// Everyone's plans, not one person's.
    var isEveryone = false
    /// A new value scrolls back to the top.
    var restored = 0
    /// Every row of the first day, not only what is left of it.
    var isWhole = false
    /// Whether all plans of the days are known.
    var coverage = ScheduleCoverage.confirmed
    /// The instant whose row is lit; nil lights none but today's next event.
    var moment: Date?
    /// The event chosen at `moment`.
    var selected: String?
    /// Follows the finger on the time scale.
    @ObservedObject var scrub: HomeScrub
    /// A tap on a row; nil without a time scale to show it on.
    var choose: ((CalendarEvent, Date) -> Void)?
    /// What opens the scroll and leaves with it.
    @ViewBuilder var lead: Lead

    private var focus: HomeFocus? {
        guard let first = days.first, let instant = scrub.instant ?? moment else { return nil }
        return HomeFocus(at: instant, in: first, selected: scrub.instant == nil ? selected : nil)
    }

    /// The row to bring into view.
    private func target(_ focus: HomeFocus?) -> HomeRowID? {
        guard let focus, let day = days.first?.day else { return nil }
        if let row = focus.row { return .event(row, day) }
        return focus.place == .after ? .end : nil
    }

    var body: some View {
        let focus = focus
        let target = target(focus)
        return Group {
            if scrolls {
                ScrollViewReader { reader in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            lead
                            rows(focus)
                        }
                        .id(Self.top)
                        .padding(.bottom, 24)
                    }
                    .onChange(of: restored) { _ in withAnimation { reader.scrollTo(Self.top, anchor: .top) } }
                    .onChange(of: target) { target in
                        guard let target else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo(target, anchor: Self.sight) }
                    }
                    .onAppear {
                        if let target { reader.scrollTo(target, anchor: Self.sight) }
                    }
                }
                // A new day starts from the top.
                .id(days.first?.day)
            } else {
                // Snapshots: `ImageRenderer` draws nothing inside a `ScrollView`.
                Color.clear
                    .overlay(alignment: .top) {
                        VStack(alignment: .leading, spacing: 0) {
                            lead
                            rows(focus)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .clipped()
            }
        }
        .mask(
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private static var top: String { "top" }
    /// Where the lit row comes to rest: with the ones before it above.
    private static var sight: UnitPoint { UnitPoint(x: 0.5, y: 0.32) }

    private func rows(_ focus: HomeFocus?) -> some View {
        // A day with nothing (the first included: the lead says so) is left out.
        let shown = (isWhole ? days : HomeLayout.listed(days, now: now, calendar: calendar))
            .filter { !($0.allDay.isEmpty && $0.timed.isEmpty) }
        // What is on now, or next today, is marked and says how soon.
        let featured = isWhole ? nil : HomeLayout.today(days)?.id
        let alongside = focus?.alongside ?? (isWhole ? [] : HomeFocus.alongsideNow(days, now: now))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.day) { index, day in
                // The page's date row names the first day.
                if day.day != days.first?.day {
                    header(day).padding(.top, index == 0 ? 8 : 16)
                }
                events(
                    day, featured: calendar.isDate(day.day, inSameDayAs: now) ? featured : nil,
                    focus: day.day == days.first?.day ? focus : nil,
                    alongside: day.day == days.first?.day ? alongside : []
                )
            }
            if focus?.place == .after, let text = HomeFocusText.place(.after, coverage: coverage) {
                Text(verbatim: text)
                    .font(Frame.text(15, weight: .medium))
                    .foregroundColor(Frame.mute)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .id(HomeRowID.end)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Tomorrow, then the weekday, with the date beside it.
    private func header(_ day: AgendaDay) -> some View {
        let label: String
        if RelativeDay(day.day, now: now, calendar: calendar) == .tomorrow {
            label = String(localized: "Tomorrow", bundle: .app, locale: .app)
        } else {
            label = day.day.formatted(.appDateTime.weekday(.wide)).capitalizedFirst
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).font(Frame.heading(21))
                Text(day.day.formatted(.appDateTime.day().month(.wide)))
                    .font(Frame.text(15, weight: .medium)).foregroundColor(Frame.mute)
            }
            Rectangle().fill(Frame.ink).frame(height: 1.5)
        }
    }

    /// All-day events first, then the timed ones.
    @ViewBuilder private func events(
        _ day: AgendaDay, featured: String?, focus: HomeFocus?, alongside: Set<String>
    ) -> some View {
        ForEach(day.allDay) { event in
            HomeDayRow(event: event, time: .allDay, family: family)
        }
        ForEach(day.timed) { entry in
            HomeDayRow(
                event: entry.event, time: HomeDayRow.Time(entry, on: day, now: now, calendar: calendar),
                family: family,
                lead: entry.event.id == featured
                    ? HomeDayRow.lead(entry.event, now: now, calendar: calendar)
                    : focus.flatMap { $0.row == entry.event.id ? HomeFocusText.place($0.place, coverage: coverage) : nil },
                isAlongside: alongside.contains(entry.event.id),
                namesStudent: isEveryone,
                choose: choose.map { choose in { choose(entry.event, day.day) } }
            )
            .id(HomeRowID.event(entry.event.id, day.day))
        }
    }
}

/// Where the agenda can scroll to. An event through midnight has a row on
/// each of its days.
private enum HomeRowID: Hashable {
    case event(String, Date)
    /// The words after the day's last row.
    case end
}

/// One event: the time (All day, or Now in red), the person's disc, the title
/// and the place in grey; a lesson has a book in the disc and says whose and
/// which it is. The featured one is lit and says how long is left or
/// how soon it starts. With a time scale over the agenda a tap shows it there.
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
            let time = Date.FormatStyle.appDateTime.hour().minute()
            switch entry.time {
            case .starts(let start): self = .at(start.formatted(time))
            case .ends(let end): self = .at("…" + end.formatted(time))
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
    let family: Family
    /// "In 40 min" or "Now, 20 min left", on the featured row only; "At this
    /// time" or "Up next" where the time scale stands.
    var lead: String?
    /// On at the same time as the lit row.
    var isAlongside = false
    /// Everyone's plans are listed, so a lesson says whose it is.
    var namesStudent = false
    var choose: (() -> Void)?

    private var title: some View {
        Text(event.schoolTitle)
            .font(Frame.text(19, weight: .semibold))
            .lineLimit(1)
    }

    /// "Mila · Lesson 3" in everyone's view, "Lesson 3" in the student's own.
    /// Where there is no room for it all, whose it is matters most.
    private var school: (full: String, short: String)? {
        guard let caption = event.schoolCaption else { return nil }
        guard namesStudent, case .named(let name) = family.whose(event) else { return (caption, caption) }
        return ("\(name) · \(caption)", name.count > 12 ? "\(name.prefix(11))…" : name)
    }

    private func detail(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Frame.text(14, weight: .regular))
            .foregroundColor(Frame.mute)
            .lineLimit(1)
            .fixedSize()
    }

    /// "Now, 20 min left", "In 40 min", "Tomorrow, 12:00", or the weekday and time.
    static func lead(_ event: CalendarEvent, now: Date, calendar: Calendar) -> String {
        let time = Date.FormatStyle.appDateTime.hour().minute()
        switch HomeLayout.lead(event, now: now, calendar: calendar) {
        case .now(let left): return String(localized: "Now, \(left.text) left", bundle: .app, locale: .app)
        case .soon(let wait): return String(localized: "In \(wait.text)", bundle: .app, locale: .app)
        case .tomorrow(let at): return String(localized: "Tomorrow, \(at.formatted(time))", bundle: .app, locale: .app)
        case .later(let at): return at.formatted(.appDateTime.weekday(.wide).hour().minute()).capitalizedFirst
        }
    }

    var body: some View {
        if let choose {
            Button(action: choose) { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Shows it on the time scale"))
        } else {
            row
        }
    }

    private var light: Color {
        lead != nil ? Frame.lit.opacity(0.55) : isAlongside ? Frame.lit.opacity(0.25) : .clear
    }

    private var row: some View {
        HStack(spacing: 10) {
            time.text
                .font(Frame.text(15, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 68, alignment: .leading)
            PersonDisc(
                owner: family.whose(event), color: event.color.color, size: 22,
                symbol: event.school == nil ? nil : SchoolText.symbol
            )
            // The place only where it can be read, never squeezed to a stub. A
            // lesson always says whose it is; its subject gives way.
            if let school {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        title.fixedSize()
                        detail(school.full)
                    }
                    HStack(spacing: 10) {
                        title
                        detail(school.short)
                    }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        title.fixedSize()
                        if let place = event.location { detail(place) }
                    }
                    title
                }
            }
            Spacer(minLength: 0)
            if let lead {
                Text(lead)
                    .font(Frame.text(14, weight: .semibold))
                    .foregroundColor(Frame.teal)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 40)
        .background(light, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottom) { Rectangle().fill(Frame.rule).frame(height: 1) }
        .opacity(event.shade)
        .background(GeometryReader { box in
            Color.clear.preference(key: HomeRowFrames.self, value: [event.id: box.frame(in: .global)])
        })
        .accessibilityElement(children: .combine)
    }
}

/// Where each agenda row is, so tests can hold the page to what it shows.
struct HomeRowFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { first, _ in first }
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
