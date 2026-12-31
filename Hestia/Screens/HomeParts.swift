import HestiaKit
import SwiftUI

// The parts of the Home page (`GlanceContent`), in every theme's look. Their layout logic is
// `HomeLayout` in HestiaKit.

// MARK: Weather

/// The header's middle: the temperature, then the advice big with the
/// condition, "High · Low", "Feels" and the age once stale under it.
struct HomeWeather: View {
    @Environment(\.pageLook) private var look
    let report: WeatherReport
    let now: Date
    let age: WeatherRefresh.Age?
    /// By the sky behind it (#115).
    var ink = HeaderInk(isLight: false)
    /// The wind of now, for its figure and sock (#149).
    var wind: WeatherWind?
    var warning: WeatherWarning.Level?

    /// Never a fixed crescent: a moon on Home has its date's phase (#117).
    private var nightSymbol: String? {
        guard report.now.isDaylight == false else { return nil }
        return switch report.now.condition {
        case .clear: "sparkles"
        case .partlyCloudy: "cloud"
        default: nil
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // Toned by the weather, so it doesn't read as a second clock (#84).
            VStack(alignment: .leading, spacing: 4) {
                Text(degrees(report.now.temperature))
                    .font(look.number(46))
                    .foregroundColor(HomeLayout.tone(celsius: report.now.temperature) == .warm
                        ? ink.warm : ink.cold)
                if let wind, let strongest = wind.gust ?? wind.speed {
                    HStack(spacing: 5) {
                        WindsockView(wind: wind, stripe: look.warm, line: ink.text, height: 28, isFine: look.isRuled)
                        Text(verbatim: WeatherText.wind(strongest, locale: .app)).font(look.text(14)).monospacedDigit()
                    }
                    .windSign()
                }
            }
            .lineLimit(1)
            .fixedSize()
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 9) {
                    WeatherNoteView(note: WeatherNote(report, now: now), size: 21)
                    if let warning { WarningSign(level: warning, size: 26) }
                }
                // Between many people and the Moon it takes two lines, never "…".
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { condition(); figures() }
                    HStack(spacing: 8) { condition(0.8); figures(0.8) }
                    VStack(alignment: .leading, spacing: 1) { condition(); figures() }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                WeatherAgeMark(age: age, size: 11, tint: ink.text)
            }
        }
    }

    private func condition(_ scale: CGFloat = 1) -> some View {
        ConditionLabel(
            condition: report.now.condition, daylight: report.now.isDaylight, size: 11 * scale, symbol: nightSymbol
        )
    }

    private func figures(_ scale: CGFloat = 1) -> some View {
        Text(highLowText(
            today: report.today(now, calendar: .autoupdatingCurrent), feelsLike: report.now.feelsLike
        ))
        .font(look.text(13 * scale, weight: .regular))
    }
}

/// The selected day's forecast across the page, while the time scale is put
/// away: today the next twelve hours, another day every other of its own.
struct HomeForecast: View {
    @Environment(\.pageLook) private var look
    let report: WeatherReport
    let day: Date
    let now: Date
    let calendar: Calendar

    var body: some View {
        let slots = HomeForecastTrack(report, now: now, calendar: calendar).slots(on: day, now: now, calendar: calendar)
        ZStack {
            // Keeps its height on a day without one, so the agenda stays put.
            HomeHourStrip(slots: slots, calendar: calendar)
                .opacity(slots.contains { $0.hour != nil } ? 1 : 0)
            if !slots.contains(where: { $0.hour != nil }) {
                Text(verbatim: ForecastText.unavailable)
                    .font(look.text(15, weight: .medium))
                    .foregroundColor(look.mute)
            }
        }
    }
}

/// Each column: the hour, sky and temperature, rain columns tinted with
/// their chance, and a thin temperature curve over a faint fill behind. A
/// column without a forecast keeps only its hour.
struct HomeHourStrip: View {
    @Environment(\.pageLook) private var look
    let slots: [HomeForecastTrack.Slot]
    let calendar: Calendar

    var body: some View {
        // No gaps: the rain of neighbouring hours is one patch.
        HStack(spacing: 0) {
            ForEach(slots, id: \.date) { slot in
                let hour = slot.hour
                let isWet = hour?.wet != nil
                VStack(spacing: 1) {
                    Text(hourText(slot.date, timeZone: calendar.timeZone))
                        .font(look.caps(11)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.7)
                    ForecastSymbol(
                        condition: hour?.condition ?? .unknown, isDaylight: hour?.isDaylight,
                        date: hour?.date ?? slot.date, size: 14, tones: look.tones
                    )
                        .frame(height: 18)
                    Text(verbatim: hour.map { degrees($0.temperature) } ?? " ").font(look.number(19)).lineLimit(1)
                    Text(verbatim: isWet ? hour?.precipitationChance.map(DayLineText.percent) ?? " " : " ")
                        .font(look.text(9.5, weight: .bold))
                        .foregroundColor(look.rain)
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity)
                .background(isWet ? look.rainFill.opacity(0.85) : Color.clear)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: [
                    hourText(slot.date, timeZone: calendar.timeZone), ForecastText.spoken(hour),
                ].joined(separator: ", ")))
            }
        }
        .background(TemperatureCurve(temperatures: slots.map { $0.hour?.temperature }))
    }
}

/// The curve through each covered column's middle, flat out to the edges of
/// its run of columns and never across an empty one.
private struct TemperatureCurve: View {
    @Environment(\.pageLook) private var look
    let temperatures: [Double?]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let step = size.width / CGFloat(max(temperatures.count, 1))
            // The curve runs through the icons, under the times.
            let band = (top: size.height * 0.27, height: size.height * 0.3)
            let heights = HomeLayout.curve(temperatures.compactMap { $0 })
            var covered = heights.makeIterator()
            let points = temperatures.map { $0 == nil ? nil : covered.next() }
            let runs = points.enumerated().reduce(into: [[(index: Int, value: Double)]]()) { runs, point in
                guard let value = point.element else { return }
                if runs.last?.last?.index == point.offset - 1 {
                    runs[runs.count - 1].append((point.offset, value))
                } else {
                    runs.append([(point.offset, value)])
                }
            }
            ZStack {
                ForEach(runs, id: \.first?.index) { run in
                    let line = Path { path in
                        func y(_ value: Double) -> CGFloat { band.top + (1 - value) * band.height }
                        path.move(to: CGPoint(x: step * CGFloat(run[0].index), y: y(run[0].value)))
                        for point in run {
                            path.addLine(to: CGPoint(x: step * (CGFloat(point.index) + 0.5), y: y(point.value)))
                        }
                        path.addLine(to: CGPoint(x: step * CGFloat(run[run.count - 1].index + 1), y: y(run[run.count - 1].value)))
                    }
                    var fill = line
                    let _ = fill.addLines([
                        CGPoint(x: step * CGFloat(run[run.count - 1].index + 1), y: size.height),
                        CGPoint(x: step * CGFloat(run[0].index), y: size.height),
                    ])
                    fill.fill(LinearGradient(
                        colors: [look.warm.opacity(0.14), look.warm.opacity(0)], startPoint: .top, endPoint: .bottom
                    ))
                    line.stroke(look.warm.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Whose an event is

/// The person's initial (or a star) in a disc of the event's colour.
struct PersonDisc: View {
    let owner: EventOwner
    let color: Color
    var size: CGFloat = 26
    /// In place of the initial: a lesson's icon.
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

/// Whose plans the agenda holds (#107): the person picked, or Everyone. Only
/// "Plans" for a panel without members.
struct HomeWhose: View {
    @Environment(\.pageLook) private var look
    let member: FamilyMember?
    let hasMembers: Bool

    var body: some View {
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
            .font(look.heading(25))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The agenda's one scroll (#91): whose plans they are and what the day says
/// when it has none, then what is left of today, and no other day's (#118).
/// Another day (#107) shows whole, what is over included, and so does today
/// once the time scale leaves now (#112): then the row on at the cursor, or
/// the next one, is lit and kept in view. Fills its card and scrolls when it
/// runs over.
struct HomeDayList<Lead: View>: View {
    @Environment(\.pageLook) private var look
    @Environment(\.calendarScrolls) private var scrolls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The one day listed: today, or the one being read.
    let days: [AgendaDay]
    let now: Date
    let calendar: Calendar
    let family: Family
    /// Everyone's plans, not one person's.
    var isEveryone = false
    /// A new value scrolls back to the top.
    var restored = 0
    /// Every row of the day, not only what is left of it.
    var isWhole = false
    /// Whether all plans of the days are known.
    var coverage = ScheduleCoverage.confirmed
    /// The instant whose row is lit; nil lights none but today's next event.
    var moment: Date?
    /// The event chosen at `moment`.
    var selected: String?
    /// About what the lead takes, for the rows to share the rest.
    var leadHeight: CGFloat = 48
    /// A tap on a row; nil without a time scale to show it on.
    var choose: ((CalendarEvent, Date) -> Void)?
    /// What opens the scroll and leaves with it.
    @ViewBuilder var lead: Lead

    private var focus: HomeFocus? {
        guard let first = days.first, let moment else { return nil }
        return HomeFocus(at: moment, in: first, selected: selected)
    }

    /// The row to bring into view.
    private func target(_ focus: HomeFocus?) -> HomeRowID? {
        guard let focus, let day = days.first?.day else { return nil }
        if let row = focus.row { return .event(row, day) }
        return focus.place == .after ? .end : nil
    }

    /// What the list was last brought to.
    private struct Sight: Equatable {
        let day: Date?
        let row: HomeRowID?
    }

    /// The day the list stands on.
    @State private var shown: Date?

    var body: some View {
        let focus = focus
        let target = target(focus)
        return GeometryReader { card in list(focus, target: target, row: Self.rowHeight(count, lead: leadHeight, in: card.size.height)) }
    }

    private func list(_ focus: HomeFocus?, target: HomeRowID?, row: CGFloat) -> some View {
        Group {
            if scrolls {
                ScrollViewReader { reader in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            lead
                            rows(focus, height: row)
                        }
                        .id(Self.top)
                        .padding(.bottom, 24)
                    }
                    .onChange(of: restored) { _ in
                        withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(Self.top, anchor: .top) }
                    }
                    .onChange(of: Sight(day: days.first?.day, row: target)) { sight in
                        // A new day starts from the top, in the same scroll
                        // view: a new one at each day crossed was slow.
                        if sight.day != shown {
                            shown = sight.day
                            reader.scrollTo(Self.top, anchor: .top)
                            if let row = sight.row { reader.scrollTo(row, anchor: Self.sight) }
                        } else if let row = sight.row {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo(row, anchor: Self.sight) }
                        }
                    }
                    .onAppear {
                        shown = days.first?.day
                        if let target { reader.scrollTo(target, anchor: Self.sight) }
                    }
                }
            } else {
                // Snapshots: `ImageRenderer` draws nothing inside a `ScrollView`.
                Color.clear
                    .overlay(alignment: .top) {
                        VStack(alignment: .leading, spacing: 0) {
                            lead
                            rows(focus, height: row)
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
    /// The rows share a card with room to spare, up to half as tall again.
    static func rowHeight(_ rows: Int, lead: CGFloat, in height: CGFloat) -> CGFloat {
        let room = height - lead - 30
        return min(max((room / CGFloat(max(rows, 1))).rounded(.down), HomeDayRow.height), HomeDayRow.height * 1.5)
    }

    /// The rows and the words after them.
    private var count: Int {
        guard let day = (isWhole ? days : HomeLayout.ahead(days)).first else { return 0 }
        return day.allDay.count + day.timed.count + (focus?.place == .after ? 1 : 0)
    }

    /// Where the lit row comes to rest: with the ones before it above.
    private static var sight: UnitPoint { UnitPoint(x: 0.5, y: 0.32) }

    private func rows(_ focus: HomeFocus?, height: CGFloat) -> some View {
        // A day with nothing has no rows: the lead says so.
        let day = (isWhole ? days : HomeLayout.ahead(days)).first
        // What is on now, or next today, is marked and says how soon.
        let featured = isWhole ? nil : HomeLayout.today(days)?.id
        let alongside = focus?.alongside ?? (isWhole ? [] : HomeFocus.alongsideNow(days, now: now))
        return VStack(alignment: .leading, spacing: 0) {
            if let day {
                events(day, featured: featured, focus: focus, alongside: alongside, height: height)
            }
            if focus?.place == .after, let text = HomeFocusText.place(.after, coverage: coverage) {
                Text(verbatim: text)
                    .font(look.text(15, weight: .medium))
                    .foregroundColor(look.mute)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .id(HomeRowID.end)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// All-day events first, then the timed ones.
    @ViewBuilder private func events(
        _ day: AgendaDay, featured: String?, focus: HomeFocus?, alongside: Set<String>, height: CGFloat
    ) -> some View {
        let conflicts = days.first?.conflicts(in: family, calendar: calendar) ?? []
        ForEach(day.allDay) { event in
            HomeDayRow(event: event, time: .allDay, family: family, height: height)
        }
        ForEach(day.timed) { entry in
            HomeDayRow(
                event: entry.event, time: HomeDayRow.Time(entry, on: day, now: now, calendar: calendar),
                family: family,
                lead: entry.event.id == featured
                    ? HomeDayRow.lead(entry.event, now: now)
                    : focus.flatMap { $0.row == entry.event.id ? HomeFocusText.place($0.place, coverage: coverage) : nil },
                shortLead: entry.event.id == featured ? HomeDayRow.shortLead(entry.event, now: now) : nil,
                isAlongside: alongside.contains(entry.event.id),
                hasConflict: conflicts.contains(entry.event.id),
                namesStudent: isEveryone, height: height,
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
    @Environment(\.pageLook) private var look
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

        func text(_ look: PageLook) -> Text {
            switch self {
            case .allDay: Text("ALL DAY")
            case .now: Text("NOW").foregroundColor(look.alert)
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
    /// The same in fewer words, for a row where `lead` would cut the title.
    var shortLead: String?
    /// On at the same time as the lit row.
    var isAlongside = false
    var hasConflict = false
    /// Everyone's plans are listed, so a lesson says whose it is.
    var namesStudent = false
    /// Its least, at which seven fit on the wall's page.
    static let height: CGFloat = 40
    /// A taller row has larger words.
    var height = Self.height
    private var scale: CGFloat { 1 + (height / Self.height - 1) * 0.4 }
    var choose: (() -> Void)?

    private var title: some View {
        Text(event.schoolTitle)
            .font(look.text(19 * scale, weight: .semibold))
            .lineLimit(1)
    }

    /// "Mila · Lesson 3" in everyone's view, "Lesson 3" in the student's own.
    /// Where there is no room for it all, whose it is stays, and a student's
    /// own row says nothing.
    private var school: (full: String, short: String?)? {
        guard let caption = event.schoolCaption else { return nil }
        guard namesStudent, case .named(let name) = family.whose(event) else { return (caption, nil) }
        return ("\(name) · \(caption)", name.count > 12 ? "\(name.prefix(11))…" : name)
    }

    private func detail(_ text: String) -> some View {
        Text(verbatim: text)
            .font(look.text(14 * scale, weight: .regular))
            .foregroundColor(look.mute)
            .lineLimit(1)
            .fixedSize()
    }

    /// "Now, 20 min left" or "In 40 min".
    static func lead(_ event: CalendarEvent, now: Date) -> String {
        switch HomeLayout.lead(event, now: now) {
        case .now(let left): return String(localized: "Now, \(left.text) left", bundle: .app, locale: .app)
        case .soon(let wait): return String(localized: "In \(wait.text)", bundle: .app, locale: .app)
        }
    }

    /// "20 min left", beside a time column that says NOW.
    static func shortLead(_ event: CalendarEvent, now: Date) -> String? {
        guard case .now(let left) = HomeLayout.lead(event, now: now) else { return nil }
        return String(localized: "\(left.text) left", bundle: .app, locale: .app)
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
        lead != nil ? look.lit.opacity(0.55) : isAlongside ? look.lit.opacity(0.25) : .clear
    }

    /// The title whole for as long as anything beside it can give way: first
    /// the place or the lesson's number, then the longer lead. The place only
    /// where it can be read, never squeezed to a stub; in everyone's view a
    /// lesson always says whose it is.
    private var words: some View {
        ViewThatFits(in: .horizontal) {
            line(school?.full ?? event.location, lead)
            line(school?.short, lead)
            if let shortLead { line(school?.short, shortLead) }
            line(school?.short, shortLead ?? lead, squeezed: true)
        }
    }

    private func line(_ beside: String?, _ lead: String?, squeezed: Bool = false) -> some View {
        HStack(spacing: 10) {
            if squeezed { title.minimumScaleFactor(0.75) } else { title.fixedSize() }
            if let beside { detail(beside) }
            Spacer(minLength: 0)
            if let lead {
                Text(lead)
                    .font(look.text(14 * scale, weight: .semibold))
                    .foregroundColor(look.accent)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            time.text(look)
                .font(look.text(15 * scale, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 68, alignment: .leading)
            PersonDisc(
                owner: family.whose(event), color: event.color.color, size: 22 * scale,
                symbol: event.schoolSymbol
            )
            if hasConflict {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(look.accent)
                    .accessibilityLabel(Text("Schedule conflict"))
            }
            words
        }
        .padding(.horizontal, 8)
        .frame(minHeight: height)
        .background(light, in: look.shape(8))
        .overlay(alignment: .bottom) { Rectangle().fill(look.rule).frame(height: 1) }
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
