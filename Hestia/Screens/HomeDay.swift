import HestiaKit
import SwiftUI

/// The day on Home, in words (#107): "Today, Tuesday, December 22". The one
/// place the page says which day it shows.
enum HomeDayText {
    static func heading(_ day: Date, now: Date, calendar: Calendar, locale: Locale = .app) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide)
        // Another year says so, or 1 January would read as the last one.
        if !calendar.isDate(day, equalTo: now, toGranularity: .year) { style = style.year() }
        let date = day.formatted(style)
        switch RelativeDay(day, now: now, calendar: calendar) {
        case .yesterday: return String(localized: "Yesterday, \(date)", bundle: .app, locale: locale)
        case .today: return String(localized: "Today, \(date)", bundle: .app, locale: locale)
        case .tomorrow: return String(localized: "Tomorrow, \(date)", bundle: .app, locale: locale)
        case .other: return date.prefix(1).uppercased() + date.dropFirst()
        }
    }

    /// The school week's: "September 14 – 18", Monday to Friday.
    static func week(of day: Date, now: Date, calendar: Calendar, locale: Locale = .app) -> String {
        let monday = CountdownDay(day, calendar: calendar).monday
        let friday = monday.adding(days: SchoolTimetable.weekdays - 1)
        guard let from = monday.date(in: calendar), let to = friday.date(in: calendar) else { return "" }
        var style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.wide)
        // As with a day: another year says so.
        if !calendar.isDate(from, equalTo: now, toGranularity: .year)
            || !calendar.isDate(to, equalTo: now, toGranularity: .year) { style = style.year() }
        return (from..<to).formatted(style)
    }
}

/// Home's date row: a day back, the day, a day on, and the way back to now.
/// Over the school week, the week and the ones beside it.
struct HomeDateRow: View {
    let day: Date
    let now: Date
    let calendar: Calendar
    var showsWeek = false
    let step: (Int) -> Void
    let returnToToday: () -> Void

    /// Every target's height, and the arrows' width.
    static let height: CGFloat = 44

    var body: some View {
        let heading = showsWeek
            ? HomeDayText.week(of: day, now: now, calendar: calendar)
            : HomeDayText.heading(day, now: now, calendar: calendar)
        HStack(spacing: 10) {
            arrow("chevron.left", label: showsWeek ? "Previous week" : "Previous day", step: -1, heading: heading)
            Text(verbatim: heading)
                .font(Frame.heading(25))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            arrow("chevron.right", label: showsWeek ? "Next week" : "Next day", step: 1, heading: heading)
            back
        }
        .frame(height: Self.height)
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, step count: Int, heading: String) -> some View {
        Button { step(count) } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .frame(width: Self.height, height: Self.height)
                .background(Frame.card, in: Circle())
                .overlay(Circle().strokeBorder(Frame.rule, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // On Glance `RootView` steps for the touch that wakes the panel.
        .background(GeometryReader { box in
            Color.clear.preference(key: DayStepFrames.self, value: [count: box.frame(in: .global)])
        })
        .accessibilityLabel(Text(label))
        // The day stepped to is read out without leaving the button.
        .accessibilityValue(Text(verbatim: heading))
    }

    private var back: some View {
        // The week leads back to today even when it holds it.
        let isToday = calendar.isDate(day, inSameDayAs: now) && !showsWeek
        return Button(action: returnToToday) {
            // Both words keep their room, so the arrow beside never moves
            // under a finger that taps it again.
            ZStack {
                Text("Now").opacity(isToday ? 1 : 0)
                Label("Today", systemImage: "arrow.uturn.backward").opacity(isToday ? 0 : 1)
            }
            .font(Frame.text(16, weight: .bold))
            .lineLimit(1)
            .fixedSize()
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(height: Self.height)
            .background(Frame.teal, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isToday ? Text("Now") : Text("Today"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, returnToToday)
    }
}

/// Where Home's day arrows are, by the days they step, for a touch on Glance.
struct DayStepFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// What the touch that wakes Glance landed on. Active replaces Glance before
/// a button there sees the touch end, so `RootView` acts for it: one touch
/// wakes the panel and does one thing.
enum GlanceTarget: Equatable {
    case message(UUID)
    case member(UUID)
    case day(Int)
    case schoolDay(CountdownDay)
    case moon
    case menu

    static func at(
        _ point: CGPoint, messages: [UUID: CGRect], members: [UUID: CGRect], days: [Int: CGRect],
        school: [UUID: SchoolDayFrame] = [:], moon: CGRect = .zero, menu: CGRect = .zero
    ) -> GlanceTarget? {
        // It floats over the page, so it comes first.
        if menu.contains(point) { return .menu }
        if moon.contains(point) { return .moon }
        if let message = MessageDoneFrames.message(at: point, in: messages) { return .message(message) }
        if let member = MemberFrames.member(at: point, in: members) { return .member(member) }
        if let step = days.first(where: { $0.value.contains(point) }) { return .day(step.key) }
        return school.values.first { $0.frame.contains(point) }.map { .schoolDay($0.day) }
    }
}
