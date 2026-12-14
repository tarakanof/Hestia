import HestiaKit
import SwiftUI

/// The Calendar screen (#6): Agenda, Week and Month in the chosen theme. Read
/// only. Pages with the arrows or a swipe; Today comes back to the page with
/// today on it. The view last used is remembered.
struct CalendarScreen: View {
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var toDo: ToDoModel
    let theme: Theme
    let family: Family
    /// The member whose chip is on; it ends when Active ends.
    @Binding var filter: FamilyFilter
    @AppStorage("calendar.mode") private var modeName = CalendarMode.agenda.rawValue
    @State private var page: CalendarPage?
    @State private var direction = PageDirection()
    @State private var screenID = UUID()
    /// The member whose person page is open.
    @State private var person: UUID?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let shown = page ?? CalendarPage.current(mode, now: now, calendar: calendar.calendar)
            ThemedCalendar(theme: theme, shown: CalendarShown(
                page: shown, now: now, events: family.events(calendar.events, for: filter.member),
                access: calendar.access,
                calendar: calendar.calendar,
                direction: direction,
                family: family,
                filter: filter.member,
                select: { mode in
                    show(shown.switched(to: mode, now: now, calendar: calendar.calendar), from: shown)
                },
                move: { step in
                    let next = step > 0 ? shown.next(calendar: calendar.calendar) : shown.previous(calendar: calendar.calendar)
                    show(next, from: shown)
                },
                today: { show(CalendarPage.current(shown.mode, now: now, calendar: calendar.calendar), from: shown) },
                tapMember: { id in
                    filter.tap(id)
                    Log.calendar.notice("family filter \(filter.member == nil ? "off" : "on", privacy: .public)")
                },
                openMember: { id in
                    person = id
                    Log.calendar.notice("person page opened")
                }
            ))
            // Keyed on the day too, so a page left open past midnight loads
            // the days it moves on to.
            .task(id: Browse(
                page: page, person: family.member(person)?.layout,
                day: calendar.calendar.startOfDay(for: now)
            )) {
                await calendar.browse(browsed(now: now), by: screenID)
            }
        }
        .overlay {
            if let member = family.member(person) {
                PersonScreen(
                    member: member, family: family, theme: theme, calendar: calendar, toDo: toDo,
                    close: { person = nil }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Motion.tab), value: person)
        .onDisappear {
            Task { await calendar.browse(nil, by: screenID) }
        }
    }

    /// What the screen loads: the page on show, or the open person page's days.
    private struct Browse: Equatable {
        let page: CalendarPage?
        let person: FamilyMember.Layout?
        let day: Date
    }

    private func browsed(now: Date) -> DateInterval {
        if let layout = family.member(person)?.layout {
            return PersonAgenda.range(for: layout, now: now, calendar: calendar.calendar)
        }
        let shown = page ?? CalendarPage.current(mode, now: now, calendar: calendar.calendar)
        return shown.range(calendar: calendar.calendar)
    }

    private var mode: CalendarMode { CalendarMode(rawValue: modeName) ?? .agenda }

    private func show(_ next: CalendarPage, from current: CalendarPage) {
        direction.turn(from: current, to: next)
        modeName = next.mode.rawValue
        page = next
        Log.calendar.notice("page \(next.mode.rawValue, privacy: .public)")
    }
}

/// What every theme's Calendar page shows, and what its controls do, so
/// previews and snapshots feed the pages directly.
struct CalendarShown {
    let page: CalendarPage
    let now: Date
    let events: [CalendarEvent]
    let access: CalendarAccess
    let calendar: Calendar
    /// How this page replaced the last one.
    var direction = PageDirection()
    /// The household, for the chips.
    var family = Family()
    /// The member whose chip is on (`events` already filtered to them).
    var filter: UUID?
    var select: (CalendarMode) -> Void = { _ in }
    var move: (Int) -> Void = { _ in }
    var today: () -> Void = {}
    var tapMember: (UUID) -> Void = { _ in }
    var openMember: (UUID) -> Void = { _ in }

    var range: DateInterval { page.range(calendar: calendar) }

    /// The page shows today, so Today has nothing to come back to.
    var isCurrent: Bool { page.contains(now, calendar: calendar) }

    var legend: [CalendarLegend.Entry] { CalendarLegend.entries(events, in: range) }

    /// "December", "7 – 13 December".
    var title: String {
        switch page.mode {
        case .agenda, .month:
            return page.anchor.formatted(.dateTime.month(.wide))
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end)!
            let sameMonth = calendar.isDate(page.anchor, equalTo: last, toGranularity: .month)
            let first = sameMonth
                ? page.anchor.formatted(.dateTime.day())
                : page.anchor.formatted(.dateTime.day().month(.wide))
            return "\(first) – \(last.formatted(.dateTime.day().month(.wide)))"
        }
    }

    /// "2026", "Week 50 · This week", "Next 7 days".
    var subtitle: String {
        let week = calendar.component(.weekOfYear, from: page.anchor)
        switch page.mode {
        case .month:
            return page.anchor.formatted(.dateTime.year())
        case .week:
            return isCurrent ? String(localized: "Week \(week) · This week") : String(localized: "Week \(week)")
        case .agenda:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end)!
            let span = "\(page.anchor.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
            return isCurrent ? String(localized: "Next 7 days") : span
        }
    }

    /// "Today", "Tomorrow", then weekdays.
    func dayName(_ day: Date) -> String {
        Self.dayName(day, now: now, calendar: calendar)
    }

    static func dayName(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Today") }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        if calendar.isDate(day, inSameDayAs: tomorrow) { return String(localized: "Tomorrow") }
        return day.formatted(.dateTime.weekday(.wide))
    }
}

/// The Calendar page in the chosen theme.
struct ThemedCalendar: View {
    let theme: Theme
    let shown: CalendarShown

    var body: some View {
        switch theme {
        case .frame: CalendarContent(shown: shown)
        case .paper: PaperCalendar(shown: shown)
        case .dial: DialCalendar(shown: shown)
        }
    }
}

/// The part of a theme's page that changes with paging: a new page slides or
/// fades in, the header above it stays put.
struct CalendarPages<Content: View>: View {
    let shown: CalendarShown
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .liveAnimation(shown.events)
                .transition(Motion.page(shown.page, shown.direction, reduceMotion: reduceMotion))
                .id(shown.page)
        }
        .clipped()
        .animation(.easeInOut(duration: Motion.tab), value: shown.page)
    }
}

/// The Agenda pages scroll when their days don't fit. Snapshots turn it off:
/// `ImageRenderer` draws nothing inside a `ScrollView`.
struct CalendarScroll<Content: View>: View {
    @Environment(\.calendarScrolls) private var scrolls
    @ViewBuilder let content: Content

    var body: some View {
        if scrolls {
            ScrollView(.vertical, showsIndicators: false) { content }
        } else {
            // Drawn over the space it's given, so a long agenda is cut off
            // at the bottom instead of pushing the header out.
            Color.clear
                .overlay(alignment: .top) { content.fixedSize(horizontal: false, vertical: true) }
                .clipped()
        }
    }
}

private struct CalendarScrollsKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var calendarScrolls: Bool {
        get { self[CalendarScrollsKey.self] }
        set { self[CalendarScrollsKey.self] = newValue }
    }
}

extension View {
    /// A sideways swipe pages back or forward.
    func calendarSwipe(_ move: @escaping (Int) -> Void) -> some View {
        contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 40).onEnded { drag in
                    let dx = drag.translation.width
                    guard abs(dx) > 80, abs(dx) > abs(drag.translation.height) * 1.5 else { return }
                    move(dx < 0 ? 1 : -1)
                }
            )
    }
}

/// The Calendar page in the Frame theme.
struct CalendarContent: View {
    let shown: CalendarShown

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for the subtitle under the title, so the buttons stay put
            // whichever way the title is laid out.
            CalendarHeader(shown: shown).frame(height: 76)
            FrameRule().padding(.top, 12)
            CalendarPages(shown: shown) {
                if shown.access == .denied {
                    AccessOffCard().frame(maxWidth: 560).padding(.top, 24)
                    Spacer(minLength: 0)
                } else {
                    switch shown.page.mode {
                    case .agenda: AgendaPage(shown: shown)
                    case .week: WeekPage(page: shown.page, now: shown.now, events: shown.events, calendar: shown.calendar)
                    case .month: MonthPage(page: shown.page, now: shown.now, events: shown.events, calendar: shown.calendar)
                    }
                }
            }
            CalendarBottomRow(shown: shown, theme: .frame) { FrameLegend(entries: shown.legend) }
        }
        .padding(.horizontal, 32)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
        .calendarSwipe(shown.move)
    }
}

// MARK: - Header

struct CalendarHeader: View {
    let shown: CalendarShown

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // The buttons keep their size; the title gives way (#44).
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    title
                    subtitle
                }
                VStack(alignment: .leading, spacing: 0) {
                    title.minimumScaleFactor(0.45)
                    subtitle.minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 8)
            RoundButton(symbol: "chevron.left", label: "Previous") { shown.move(-1) }
            RoundButton(symbol: "chevron.right", label: "Next") { shown.move(1) }
            CapsuleButton(title: "Today", selected: false, action: shown.today)
                .opacity(shown.isCurrent ? 0.35 : 1)
                .disabled(shown.isCurrent)
            HStack(spacing: 6) {
                ForEach(CalendarMode.allCases, id: \.self) { mode in
                    CapsuleButton(title: mode.title, selected: mode == shown.page.mode) { shown.select(mode) }
                }
            }
            .padding(.leading, 8)
        }
    }

    private var title: some View {
        Text(shown.title)
            .font(Frame.serif(50))
            .lineLimit(1)
    }

    private var subtitle: some View {
        Text(shown.subtitle.uppercased())
            .font(Frame.caps(13)).tracking(1)
            .foregroundColor(Frame.mute)
            .lineLimit(1)
    }
}

private struct CapsuleButton: View {
    let title: LocalizedStringKey
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Frame.caps(14)).tracking(0.8)
                .textCase(.uppercase)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .foregroundColor(selected ? Frame.paper : Frame.ink)
                .background(selected ? Frame.ink : Frame.fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .heavy))
                .frame(width: 44, height: 44)
                .background(Frame.fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

extension CalendarMode {
    var title: LocalizedStringKey {
        switch self {
        case .agenda: "Agenda"
        case .week: "Week"
        case .month: "Month"
        }
    }
}

// MARK: - Agenda

/// A week of days from the page's first day, in two columns; days without
/// events are left out except today.
private struct AgendaPage: View {
    let shown: CalendarShown

    var body: some View {
        let days = Agenda.days(shown.events, from: shown.page.anchor, count: 7, now: shown.now, calendar: shown.calendar)
        let (left, right) = Agenda.columns(days, keeping: shown.calendar.startOfDay(for: shown.now))
        if left.isEmpty && right.isEmpty {
            Text("Nothing planned these seven days")
                .font(Frame.serif(30)).foregroundColor(Frame.mute)
                .padding(.top, 24)
        } else {
            CalendarScroll {
                HStack(alignment: .top, spacing: 40) {
                    column(left)
                    column(right)
                }
                .padding(.top, 8)
            }
        }
    }

    private func column(_ days: [AgendaDay]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(days, id: \.day) { day in
                AgendaSection(label: shown.dayName(day.day), day: day, maxRows: 9)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - Week

/// Seven day columns on a time grid: all-day events on top, timed ones as
/// blocks (overlapping ones side by side), today shaded, a red line for now.
private struct WeekPage: View {
    let page: CalendarPage
    let now: Date
    let events: [CalendarEvent]
    let calendar: Calendar

    private let gutter: CGFloat = 40
    private let headerHeight: CGFloat = 34
    private let allDayRow: CGFloat = 20
    private let maxAllDayRows = 3

    var body: some View {
        let layout = WeekLayout.make(events, start: page.anchor, now: now, calendar: calendar)
        let allDayRows = min(maxAllDayRows, layout.days.map(\.allDay.count).max() ?? 0)
        GeometryReader { geometry in
            let width = (geometry.size.width - gutter) / 7
            let gridTop = headerHeight + CGFloat(allDayRows) * allDayRow + (allDayRows > 0 ? 6 : 0)
            let hours = layout.hours
            let hourHeight = (geometry.size.height - gridTop - 8) / CGFloat(hours.upperBound - hours.lowerBound)
            let y = { (date: Date, day: Date) -> CGFloat in
                let hour = WeekLayout.hour(of: date, in: day, calendar: calendar)
                return gridTop + CGFloat(hour - Double(hours.lowerBound)) * hourHeight
            }

            ZStack(alignment: .topLeading) {
                // Today's column, shaded.
                ForEach(Array(layout.days.enumerated()), id: \.offset) { index, day in
                    if day.isToday {
                        Rectangle().fill(Frame.fill.opacity(0.7))
                            .frame(width: width, height: geometry.size.height)
                            .offset(x: gutter + CGFloat(index) * width)
                    }
                }
                // Hour lines and labels.
                ForEach(Array(hours), id: \.self) { hour in
                    let top = gridTop + CGFloat(hour - hours.lowerBound) * hourHeight
                    Rectangle().fill(Frame.line).frame(height: 1)
                        .frame(width: geometry.size.width - gutter)
                        .offset(x: gutter, y: top)
                    // The first hour starts at the rule, so its label would sit on it.
                    if hour > hours.lowerBound && hour < hours.upperBound {
                        Text(String(format: "%02d", hour))
                            .font(Frame.caps(11)).foregroundColor(Frame.mute)
                            .offset(x: 4, y: top - 7)
                    }
                }
                // Day separators.
                ForEach(0...7, id: \.self) { index in
                    Rectangle().fill(Frame.line)
                        .frame(width: 1, height: geometry.size.height)
                        .offset(x: gutter + CGFloat(index) * width)
                }
                ForEach(Array(layout.days.enumerated()), id: \.offset) { index, day in
                    let left = gutter + CGFloat(index) * width
                    dayLabel(day).frame(width: width - 1, height: headerHeight).offset(x: left + 1)
                    ForEach(Array(day.allDay.prefix(maxAllDayRows).enumerated()), id: \.element.id) { row, event in
                        let more = day.allDay.count - maxAllDayRows
                        let isLast = row == maxAllDayRows - 1 && more > 0
                        Text(isLast ? String(localized: "+ \(more + 1) more") : event.title)
                            .font(Frame.text(11, weight: .heavy))
                            .foregroundColor(isLast ? Frame.ink : .white)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(width: width - 6, height: allDayRow - 3, alignment: .leading)
                            .background(isLast ? Frame.fill : event.color.color, in: RoundedRectangle(cornerRadius: 5))
                            .opacity(isLast ? 1 : event.shade)
                            .offset(x: left + 3, y: headerHeight + CGFloat(row) * allDayRow)
                    }
                    ForEach(day.blocks) { block in
                        let top = y(block.start, day.day)
                        let height = max(16, y(block.end, day.day) - top)
                        let columnWidth = (width - 6) / CGFloat(block.columns)
                        WeekBlockView(block: block, height: height)
                            .frame(width: columnWidth - 2, height: height - 2)
                            .offset(x: left + 3 + CGFloat(block.column) * columnWidth, y: top + 1)
                    }
                }
                // Now.
                if let todayIndex = layout.days.firstIndex(where: \.isToday) {
                    let day = layout.days[todayIndex].day
                    let top = y(now, day)
                    if top >= gridTop && top <= geometry.size.height {
                        let left = gutter + CGFloat(todayIndex) * width
                        Rectangle().fill(Frame.alert).frame(width: width, height: 2).offset(x: left, y: top - 1)
                            .liveAnimation(now)
                        Circle().fill(Frame.alert).frame(width: 9, height: 9).offset(x: left - 4.5, y: top - 4.5)
                            .liveAnimation(now)
                    }
                }
                Rectangle().fill(Frame.ink).frame(height: 2)
                    .frame(width: geometry.size.width)
                    .offset(y: gridTop - 2)
                    .opacity(0.9)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .padding(.top, 6)
    }

    private func dayLabel(_ day: WeekDay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(day.day.formatted(.dateTime.weekday(.abbreviated)).uppercased()).font(Frame.caps(12))
            Text(day.day.formatted(.dateTime.day())).font(Frame.number(22))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .foregroundColor(day.isToday ? Frame.paper : Frame.ink)
        .background(day.isToday ? Frame.ink : Color.clear)
    }
}

private struct WeekBlockView: View {
    let block: WeekBlock
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(block.event.title)
                .font(Frame.text(12, weight: .heavy))
                .lineLimit(height > 44 ? 2 : 1)
            if height > 36 {
                Text(times).font(Frame.text(10, weight: .bold)).opacity(0.85).lineLimit(1)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(block.event.color.color, in: RoundedRectangle(cornerRadius: 6))
        .opacity(block.isOver ? 0.5 : block.event.shade)
    }

    private var times: String {
        let style = Date.FormatStyle.dateTime.hour().minute()
        let start = block.startsBeforeDay ? "…" : block.event.start.formatted(style)
        let end = block.endsAfterDay ? "…" : block.event.end.formatted(style)
        return "\(start)–\(end)"
    }
}

// MARK: - Month

/// Whole weeks; each day lists all-day events as filled labels, then timed
/// ones as dot, time and title. Today's number sits in an ink box.
private struct MonthPage: View {
    let page: CalendarPage
    let now: Date
    let events: [CalendarEvent]
    let calendar: Calendar

    var body: some View {
        let layout = MonthLayout.make(events, month: page.anchor, now: now, calendar: calendar)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(layout.weeks.first ?? [], id: \.day) { cell in
                    Text(cell.day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(Frame.caps(12)).foregroundColor(Frame.mute)
                        .padding(.leading, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 6)
            FrameRule(height: 2)
            GeometryReader { geometry in
                let rowHeight = geometry.size.height / CGFloat(max(layout.weeks.count, 1))
                VStack(spacing: 0) {
                    ForEach(Array(layout.weeks.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 0) {
                            ForEach(week) { cell in
                                MonthCellView(cell: cell, height: rowHeight, calendar: calendar)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: rowHeight)
                    }
                }
            }
        }
    }
}

private struct MonthCellView: View {
    let cell: MonthCell
    let height: CGFloat
    let calendar: Calendar

    var body: some View {
        let lineHeight: CGFloat = 16
        let room = max(0, Int((height - 38) / lineHeight))
        let shown = cell.events.count > room ? max(0, room - 1) : cell.events.count
        VStack(alignment: .leading, spacing: 2) {
            Text(cell.day.formatted(.dateTime.day()))
                .font(Frame.number(22))
                .foregroundColor(cell.isToday ? Frame.paper : (cell.inMonth ? Frame.ink : Frame.mute))
                .padding(.horizontal, cell.isToday ? 6 : 0)
                .padding(.vertical, cell.isToday ? 1 : 0)
                .background(cell.isToday ? Frame.ink : Color.clear, in: RoundedRectangle(cornerRadius: 7))
            ForEach(cell.events.prefix(shown)) { event in
                if event.isAllDay {
                    Text(event.title)
                        .font(Frame.text(11, weight: .heavy))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, minHeight: lineHeight - 2, alignment: .leading)
                        .background(event.color.color, in: RoundedRectangle(cornerRadius: 4))
                        .opacity(event.shade)
                } else {
                    HStack(spacing: 4) {
                        Circle().fill(event.color.color).frame(width: 7, height: 7)
                        Text(time(of: event))
                            .font(Frame.text(11, weight: .heavy))
                        Text(event.title).font(Frame.text(11, weight: .medium)).lineLimit(1)
                    }
                    .frame(height: lineHeight - 2)
                    .opacity(event.shade)
                }
            }
            if cell.events.count > shown {
                Text("+ \(cell.events.count - shown) more")
                    .font(Frame.caps(10)).foregroundColor(Frame.mute)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.top, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cell.inMonth ? Color.clear : Frame.fill.opacity(0.6))
        .overlay(alignment: .trailing) { Rectangle().fill(Frame.line).frame(width: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Frame.line).frame(height: 1) }
        .opacity(cell.inMonth ? 1 : 0.75)
    }

    /// Its start time; for an event carried over from the day before, "…"
    /// and the time it ends that day.
    private func time(of event: CalendarEvent) -> String {
        let style = Date.FormatStyle.dateTime.hour().minute()
        guard event.start < cell.day else { return event.start.formatted(style) }
        let next = calendar.date(byAdding: .day, value: 1, to: cell.day) ?? cell.day
        return event.end <= next ? "…\(event.end.formatted(style))" : "…"
    }
}

// MARK: - Legend

/// One swatch per calendar on the page: whose colour is whose.
private struct FrameLegend: View {
    let entries: [CalendarLegend.Entry]

    var body: some View {
        HStack(spacing: 18) {
            Spacer(minLength: 0)
            ForEach(entries, id: \.title) { entry in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(entry.color.color).frame(width: 11, height: 11)
                    Text(entry.title.uppercased()).font(Frame.caps(12)).lineLimit(1)
                }
            }
        }
        .frame(height: 24)
        .padding(.top, 4)
    }
}

#Preview("Week") {
    CalendarContent(shown: CalendarSample.shown(.week))
}

/// The sample family's calendar for previews and snapshots.
enum CalendarSample {
    static func shown(
        _ mode: CalendarMode, now: Date = .now, access: CalendarAccess = .granted,
        calendar: Calendar = .autoupdatingCurrent
    ) -> CalendarShown {
        let page = CalendarPage.current(mode, now: now, calendar: calendar)
        return CalendarShown(
            page: page, now: now,
            events: SampleEvents.events(in: page.range(calendar: calendar), now: now, calendar: calendar),
            access: access, calendar: calendar
        )
    }
}

private extension Frame {
    /// Thin grid lines between hours and days.
    static let line = Frame.ink.opacity(0.12)
}
