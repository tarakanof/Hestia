import HestiaKit
import SwiftUI

// School on Home (#109): the day's shift and times over the agenda,
// the card of the next school day, and the school week. What they show is
// `HomeSchool` in HestiaKit.

extension SchoolHoliday {
    var title: String { name.isEmpty ? String(localized: "Holidays", bundle: .app, locale: .app) : name }
}

extension SchoolDay {
    /// "First shift · 09:00–11:40"; the holiday's name, or "No lessons", on a
    /// day without any.
    var summary: String {
        if let holiday { return holiday.title }
        guard start != nil else { return times }
        return "\(shift.title) · \(times)"
    }

    /// The same without the shift: "09:00–11:40".
    var times: String {
        if let holiday { return holiday.title }
        guard let start, let end else { return String(localized: "No lessons", bundle: .app, locale: .app) }
        return "\(SchoolText.time(start))–\(SchoolText.time(end))"
    }
}

/// The shown day's shift and first-to-last times, a line a student; named in
/// everyone's view.
struct SchoolSummary: View {
    @Environment(\.pageLook) private var look
    let students: [StudentDay]
    let named: Bool
    var walks: [UUID: DateInterval] = [:]
    var forecast: HomeForecastTrack?
    var age: WeatherRefresh.Age?
    var now = Date()
    var calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(students) { student in
                // One size for the whole line; where it is short of room the
                // shift goes first, then the bell's own words, which the times
                // say too; the weather on the way back stays.
                ViewThatFits(in: .horizontal) {
                    line(student, size: 15, day: student.day.summary)
                    line(student, size: 15, day: student.day.times)
                    line(student, size: 14, day: student.day.times)
                    line(student, size: 14, day: student.day.times, namesDismissal: false)
                    line(student, size: 13, day: student.day.times, namesDismissal: false).minimumScaleFactor(0.7)
                }
                .lineLimit(1)
                .foregroundColor(look.mute)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func line(_ student: StudentDay, size: CGFloat, day: String, namesDismissal: Bool = true) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: SchoolText.symbol).font(.system(size: 12, weight: .semibold))
            Text(verbatim: named ? "\(student.member.name) · \(day)" : day)
                .monospacedDigit()
            if let walk = walks[student.id], walk.end >= now {
                let journey = SchoolJourney(walk: walk, forecast: forecast, age: age, now: now)
                Spacer(minLength: 5)
                if now <= walk.start {
                    stop("Leave by", walk.start, journey.outbound)
                }
                if let returning = journey.returning {
                    Spacer(minLength: 5)
                    if namesDismissal {
                        stop("Dismissal", walk.end, returning)
                    } else {
                        sky(returning).foregroundColor(look.accent)
                    }
                }
            }
        }
        .font(look.text(size, weight: .semibold))
    }

    private func stop(_ label: LocalizedStringKey, _ date: Date, _ hour: HomeForecastTrack.Hour?) -> some View {
        HStack(spacing: 4) {
            Text(label)
            Text(verbatim: ClockText.time(date, locale: .app, timeZone: calendar.timeZone))
            if let hour { sky(hour) }
        }
        .foregroundColor(look.accent)
    }

    private func sky(_ hour: HomeForecastTrack.Hour) -> some View {
        let sky = hour.journeyCondition
        return HStack(spacing: 4) {
            Image(systemName: sky.symbol(daylight: hour.isDaylight))
                .accessibilityLabel(Text(verbatim: sky.title))
            Text(verbatim: degrees(hour.temperature))
        }
    }
}

/// The next school day to pack for: its date, shift, times and every subject
/// in order. The whole card opens that day.
struct NextSchoolDayCard: View {
    @Environment(\.pageLook) private var look
    /// The menu button may float over the card's lower corner (#106).
    @Environment(\.menuButtonShown) private var menuButtonShown
    let student: StudentDay
    /// Everyone's view says whose it is.
    let named: Bool
    /// The card takes the height it is offered, to end level with the agenda.
    var fills = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if named { MemberPicture(member: student.member, size: 18) }
                    Text(verbatim: named ? "\(student.member.name) · \(title)" : title)
                        .font(look.text(13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(look.mute)
                Text(verbatim: SchoolText.heading(student.day.day))
                    .font(look.heading(20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Group {
                    Text(verbatim: student.day.summary)
                        .font(look.text(14, weight: .semibold))
                        .foregroundColor(look.accent)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if fills {
                        ViewThatFits(in: .vertical) {
                            lessons
                            subjects
                        }
                    } else {
                        subjects
                    }
                }
                .padding(.trailing, menuButtonShown ? FrameMenuButton.clearance - look.inset : 0)
            }
            .padding(.horizontal, look.inset)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
            .homeCard(look)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        // On Glance `RootView` opens it for the touch that wakes the panel.
        .background(GeometryReader { box in
            Color.clear.preference(
                key: SchoolDayFrames.self,
                value: [student.id: SchoolDayFrame(day: student.day.day, frame: box.frame(in: .global))]
            )
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityHint(Text("Shows this day."))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    private var subjects: some View {
        Text(verbatim: student.day.lessons.map(\.subject).joined(separator: " · "))
            .font(look.text(15, weight: .medium))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// With the column to itself: a row a lesson.
    private var lessons: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(student.day.lessons) { lesson in
                HStack(spacing: 10) {
                    Image(systemName: SchoolText.symbol(of: lesson.subject))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(look.accent)
                        .frame(width: 24)
                    Text(verbatim: lesson.subject).font(look.text(18, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(height: 36)
                .overlay(alignment: .top) { Rectangle().fill(look.rule).frame(height: 1) }
            }
        }
        .padding(.top, 8)
    }

    private var title: String { String(localized: "Next school day", bundle: .app, locale: .app) }

    private var spoken: String {
        ([named ? student.member.name : nil, title, SchoolText.heading(student.day.day), student.day.summary]
            .compactMap { $0 } + student.day.lessons.map(\.subject)).joined(separator: ", ")
    }
}

/// A next school day's card, for a touch on Glance.
struct SchoolDayFrame: Equatable {
    let day: CountdownDay
    let frame: CGRect
}

/// Where the cards are, by student.
struct SchoolDayFrames: PreferenceKey {
    static let defaultValue: [UUID: SchoolDayFrame] = [:]

    static func reduce(value: inout [UUID: SchoolDayFrame], nextValue: () -> [UUID: SchoolDayFrame]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension RailAction {
    /// The school week, marked while it is on screen.
    static func schoolWeek(isOpen: Bool, toggle: @escaping () -> Void) -> RailAction {
        RailAction(
            id: "school-week", title: "School week", symbol: "book",
            hint: isOpen ? "Shows Home" : "Shows the week's lessons", selected: isOpen, perform: toggle
        )
    }
}

/// A card a student. A household of students may not fit: then they scroll.
struct NextSchoolDays: View {
    let students: [StudentDay]
    let named: Bool
    /// The column's only card.
    var fills = false
    let open: (CountdownDay) -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            cards(fill: fills)
            CalendarScroll { cards(fill: false) }
        }
    }

    private func cards(fill: Bool) -> some View {
        VStack(spacing: 12) {
            ForEach(students) { student in
                NextSchoolDayCard(student: student, named: named, fills: fill && student.id == students.last?.id) {
                    open(student.day.day)
                }
            }
        }
    }
}

/// The school week in place of the day: a table a student, with the lessons'
/// times on the left. A weekday, wherever it is touched, opens that day.
struct SchoolWeekView: View {
    @Environment(\.pageLook) private var look
    @Environment(\.menuButtonShown) private var menuButtonShown
    let weeks: [StudentWeek]
    let named: Bool
    /// The day being read, lit.
    let day: CountdownDay
    let open: (CountdownDay) -> Void

    var body: some View {
        GeometryReader { card in
            CalendarScroll {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(weeks) { table($0, row: rowHeight(in: card.size.height)) }
                }
                .padding(.vertical, 12)
                // The last rows scroll clear of the menu button.
                .padding(.bottom, menuButtonShown ? FrameMenuButton.clearance : 0)
            }
        }
        .padding(.horizontal, look.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .homeCard(look)
    }

    private static let row: CGFloat = 44

    /// The tables share a page with room to spare, up to half as tall again.
    private func rowHeight(in height: CGFloat) -> CGFloat {
        let count = weeks.reduce(0) { $0 + $1.week.periods.count + 1 }
        let around = 24 + CGFloat(weeks.count) * 38 + CGFloat(weeks.count - 1) * 22 + (menuButtonShown ? FrameMenuButton.clearance : 0)
        return min(max(((height - around) / CGFloat(max(count, 1))).rounded(.down), Self.row), Self.row * 1.5)
    }

    private static let times: CGFloat = 112

    private func scale(_ row: CGFloat) -> CGFloat { 1 + (row / Self.row - 1) * 0.4 }

    private func table(_ student: StudentWeek, row: CGFloat) -> some View {
        let periods = student.week.periods
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                (named ? Text(verbatim: student.member.name) : Text("Lessons")).font(look.heading(23)).lineLimit(1)
                Text(verbatim: student.week.shift.title)
                    .font(look.text(17, weight: .semibold))
                    .foregroundColor(look.accent)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: row)
                    ForEach(periods) { period in
                        Text(verbatim: SchoolText.range(period))
                            .font(look.text(14 * scale(row), weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(look.mute)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(width: Self.times, height: row, alignment: .leading)
                            .overlay(alignment: .top) { rule }
                    }
                }
                // Each day speaks its own times.
                .accessibilityHidden(true)
                ForEach(student.week.days, id: \.day) { weekday($0, periods: periods, row: row) }
            }
        }
    }

    private func weekday(_ school: SchoolDay, periods: [SchoolLesson], row: CGFloat) -> some View {
        let isRead = school.day == day
        return Button { open(school.day) } label: {
            VStack(spacing: 0) {
                Text(verbatim: SchoolText.column(school.day))
                    .font(look.heading(17))
                    .foregroundColor(isRead ? look.onChosen : look.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: row - 6)
                    .background(isRead ? look.chosen : look.fill, in: look.shape(8))
                    .padding(.bottom, 6)
                if let holiday = school.holiday {
                    // In a whole week off there are no lessons to line up with.
                    Text(verbatim: holiday.title)
                        .font(look.text(15 * scale(row), weight: .medium))
                        .foregroundColor(look.mute)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: row)
                        .overlay(alignment: .top) { rule }
                        // As tall as the days with lessons beside it.
                        .frame(height: row * CGFloat(max(periods.count, 1)), alignment: .top)
                }
                ForEach(school.holiday == nil ? periods : []) { period in
                    HStack(spacing: 6) {
                        if let subject = school.lessons.first(where: { $0.id == period.id })?.subject {
                            Image(systemName: SchoolText.symbol(of: subject))
                                .font(.system(size: 13 * scale(row), weight: .semibold))
                                .foregroundColor(look.accent)
                                .frame(width: 20)
                            Text(verbatim: subject)
                                .font(look.text(15 * scale(row), weight: .medium))
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.leading)
                        }
                    }
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: row)
                        .overlay(alignment: .top) { rule }
                }
            }
            .background(isRead ? look.lit.opacity(0.35) : Color.clear, in: look.shape(8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: SchoolText.heading(school.day)))
        .accessibilityValue(Text(verbatim: school.lessons.isEmpty
            ? school.summary
            : school.lessons.map { "\(SchoolText.range($0)) \($0.subject)" }.joined(separator: ", ")))
        .accessibilityHint(Text("Shows this day."))
        .accessibilityAddTraits(isRead ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default) { open(school.day) }
    }

    private var rule: some View { Rectangle().fill(look.rule).frame(height: 1) }
}

extension CalendarEvent {
    /// A school row's title: the lesson's subject, or "School" for a whole day.
    var schoolTitle: String {
        guard case .day = school?.part else { return title }
        return String(localized: "School", bundle: .app, locale: .app)
    }

    /// Its lesson's icon, or the book of a whole school day. Nil for an event.
    var schoolSymbol: String? {
        switch school?.part {
        case nil: nil
        case .lesson: SchoolText.symbol(of: title)
        case .day: SchoolText.symbol
        }
    }

    /// What sets a school row apart from an appointment, in words: "Lesson 3",
    /// or "First shift · until 11:40" for a whole day. Nil for an event.
    var schoolCaption: String? {
        switch school?.part {
        case nil: return nil
        case .lesson(let number): return String(localized: "Lesson \(number)", bundle: .app, locale: .app)
        case .day(let shift):
            let time = end.formatted(.appDateTime.hour().minute())
            return "\(shift.title) · \(String(localized: "until \(time)", bundle: .app, locale: .app))"
        }
    }
}

/// Use only forecast intervals covering the actual journeys.
struct SchoolJourney {
    let walk: DateInterval
    let outbound: HomeForecastTrack.Hour?
    let returning: HomeForecastTrack.Hour?

    init(walk: DateInterval, forecast: HomeForecastTrack?, age: WeatherRefresh.Age?, now: Date) {
        self.walk = walk
        outbound = age == .fresh && now <= walk.start ? forecast?.hour(at: walk.start) : nil
        returning = age == .fresh && now <= walk.end ? forecast?.hour(at: walk.end) : nil
    }
}

private extension HomeForecastTrack.Hour {
    var journeyCondition: WeatherCondition {
        guard condition.precipitation == nil, condition != .lightning, let wet else { return condition }
        return wet == .snow ? .snow : .rain
    }
}
