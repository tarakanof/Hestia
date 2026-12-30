import HestiaKit
import SwiftUI

/// The Calendar screen (#6): Day, 3 days, Week and Month, in the theme's look.
/// Read only: a tapped event
/// opens a card (#53). Pages with the arrows or a swipe; Today comes back to
/// the page with today on it. The view last used is remembered.
struct CalendarScreen: View {
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var toDo: ToDoModel
    let theme: Theme
    let family: Family
    /// The member whose chip is on, and the day the page holds
    /// (#107), both shared with Home; they end when Active ends.
    @Binding var reading: ReadingContext
    @AppStorage("calendar.mode") private var modeName = CalendarMode.week.rawValue
    @State private var direction = PageDirection()
    @State private var screenID = UUID()
    /// The member whose person page is open.
    @State private var person: UUID?
    /// What the open card shows, by ID. Cleared when the page or theme
    /// changes and when its events are no longer shown (a reload, the chips),
    /// so it never comes back on its own later.
    @State private var opened: CalendarSelection?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let shown = page(mode, now: now)
            let events = family.events(calendar.events, for: reading.filter.member, shared: .hidden)
            let card = opened.flatMap { CalendarCard($0, events: events) }
            ThemedCalendar(theme: theme, shown: CalendarShown(
                page: shown, now: now, events: events,
                access: calendar.access,
                calendar: calendar.calendar,
                direction: direction,
                family: family,
                filter: reading.filter.member,
                coverage: calendar.coverage(
                    of: shown.range(calendar: calendar.calendar),
                    only: family.calendars(for: reading.filter.member, shared: .hidden), family: family, now: now
                ),
                select: { mode in
                    // The other view holds the same day.
                    show(page(mode, now: now), from: shown)
                },
                move: { step in
                    reading.step(step, by: shown.mode, now: now, calendar: calendar.calendar)
                    show(page(shown.mode, now: now), from: shown)
                },
                today: {
                    reading.returnToToday()
                    show(CalendarPage.current(shown.mode, now: now, calendar: calendar.calendar), from: shown)
                },
                tapMember: { id in
                    reading.tap(id, in: family)
                    Log.calendar.notice("family filter \(reading.filter.member == nil ? "off" : "on", privacy: .public)")
                },
                openMember: { id in
                    person = id
                    Log.calendar.notice("person page opened")
                },
                opened: card,
                open: { selection in
                    opened = selection
                    Log.calendar.notice("event card \(selection?.logName ?? "closed", privacy: .public)")
                }
            ))
            .onChange(of: card == nil) { gone in
                if gone && opened != nil {
                    opened = nil
                    Log.calendar.notice("event card closed: event gone")
                }
            }
            // Keyed on the day too, so a page left open past midnight loads
            // the days it moves on to.
            .task(id: Browse(
                page: shown, person: family.member(person)?.layout,
                day: calendar.calendar.startOfDay(for: now)
            )) {
                await calendar.browse(browsed(now: now), around: neighbours(now: now), by: screenID)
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
        .onChange(of: theme) { _ in opened = nil }
        .onDisappear {
            Task { await calendar.browse(nil, by: screenID) }
        }
    }

    /// What the screen loads: the page on show, or the open person page's days.
    private struct Browse: Equatable {
        let page: CalendarPage
        let person: FamilyMember.Layout?
        let day: Date
    }

    private func browsed(now: Date) -> DateInterval {
        if let layout = family.member(person)?.layout {
            return PersonAgenda.range(for: layout, now: now, calendar: calendar.calendar)
        }
        return page(mode, now: now).range(calendar: calendar.calendar)
    }

    /// The page on show with the one before and after it, loaded ahead so
    /// paging waits for nothing; nil for a person page.
    private func neighbours(now: Date) -> DateInterval? {
        guard family.member(person) == nil else { return nil }
        let page = page(mode, now: now)
        return DateInterval(
            start: page.previous(calendar: calendar.calendar).range(calendar: calendar.calendar).start,
            end: page.next(calendar: calendar.calendar).range(calendar: calendar.calendar).end
        )
    }

    /// The page in a view: the one with the day being read.
    private func page(_ mode: CalendarMode, now: Date) -> CalendarPage {
        CalendarPage.current(mode, now: reading.day(now: now, calendar: calendar.calendar), calendar: calendar.calendar)
    }

    /// The view last chosen.
    private var mode: CalendarMode { (CalendarMode(rawValue: modeName) ?? .week).shown }

    private func show(_ next: CalendarPage, from current: CalendarPage) {
        opened = nil
        direction.turn(from: current, to: next)
        modeName = next.mode.rawValue
        Log.calendar.notice("page \(next.mode.rawValue, privacy: .public)")
    }
}

/// What a tap on the page asks to see, by event ID.
enum CalendarSelection: Equatable {
    case event(String)
    /// Overlapping events stacked on `day`.
    case group(day: Date, ids: [String])

    var logName: String {
        switch self {
        case .event: "opened"
        case .group(_, let ids): "opened for \(ids.count) events"
        }
    }
}

/// An open card's events, as they are now.
enum CalendarCard: Equatable {
    case event(CalendarEvent)
    case group(day: Date, events: [CalendarEvent])

    /// Nil when nothing it was opened for is shown any more.
    init?(_ selection: CalendarSelection, events: [CalendarEvent]) {
        switch selection {
        case .event(let id):
            guard let event = events.first(where: { $0.id == id }) else { return nil }
            self = .event(event)
        case .group(let day, let ids):
            let members = ids.compactMap { id in events.first { $0.id == id } }
            guard !members.isEmpty else { return nil }
            self = .group(day: day, events: members)
        }
    }
}

/// What the Calendar page shows, and what its controls do, so
/// previews and snapshots feed the pages directly.
struct CalendarShown {
    let page: CalendarPage
    let now: Date
    let events: [CalendarEvent]
    let access: CalendarAccess
    let calendar: Calendar
    /// Orders the title's parts.
    var locale = Locale.app
    /// How this page replaced the last one.
    var direction = PageDirection()
    /// The household, for the chips.
    var family = Family()
    /// The member whose chip is on (`events` already filtered to them).
    var filter: UUID?
    /// Whether every plan for the page is here: only then is a gap a free one.
    var coverage = ScheduleCoverage.confirmed
    var select: (CalendarMode) -> Void = { _ in }
    var move: (Int) -> Void = { _ in }
    var today: () -> Void = {}
    var tapMember: (UUID) -> Void = { _ in }
    var openMember: (UUID) -> Void = { _ in }
    /// The card that is open: an event's, or a stack's (#86).
    var opened: CalendarCard?
    /// Opens a card; nil closes it.
    var open: (CalendarSelection?) -> Void = { _ in }

    var range: DateInterval { page.range(calendar: calendar) }

    /// The calendars are off and nothing else is known: the page says so
    /// instead of showing its days.
    var showsOff: Bool { access == .denied && events.isEmpty }

    /// The page shows today, so Today has nothing to come back to.
    var isCurrent: Bool { page.contains(now, calendar: calendar) }

    var legend: [CalendarLegend.Entry] { CalendarLegend.entries(events, in: range) }

    /// "December", "8 December", "7 – 13 December".
    var title: String {
        switch page.mode {
        case .agenda, .month:
            return page.anchor.formatted(.appDateTime.month(.wide))
        case .day:
            // The weekday goes in the subtitle, so the title fits beside the
            // buttons on a narrow page.
            return page.anchor.formatted(.appDateTime.day().month(.wide))
        case .threeDays, .week:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end)!
            // The locale orders the parts: "December 13 – 19", "13 – 19 декабря".
            let style = Date.IntervalFormatStyle(
                locale: locale, calendar: calendar, timeZone: calendar.timeZone
            ).day().month(.wide)
            return (page.anchor..<last).formatted(style)
        }
    }

    /// "2026", "Tuesday · Today", "Week 50 · From today", "Week 50 · This
    /// week", "Next 7 days".
    var subtitle: String {
        let week = calendar.component(.weekOfYear, from: page.anchor)
        switch page.mode {
        case .month:
            return page.anchor.formatted(.appDateTime.year())
        case .day:
            let today = calendar.startOfDay(for: now)
            let offset = calendar.dateComponents([.day], from: today, to: page.anchor).day ?? 0
            let weekday = page.anchor.formatted(.appDateTime.weekday(.wide))
            switch offset {
            case -1: return "\(weekday) · \(String(localized: "Yesterday", bundle: .app, locale: .app))"
            case 0, 1: return "\(weekday) · \(dayName(page.anchor))"
            default: return "\(weekday) · \(page.anchor.formatted(.appDateTime.year()))"
            }
        case .threeDays:
            return isCurrent ? String(localized: "Week \(week) · From today", bundle: .app, locale: .app) : String(localized: "Week \(week)", bundle: .app, locale: .app)
        case .week:
            return isCurrent ? String(localized: "Week \(week) · This week", bundle: .app, locale: .app) : String(localized: "Week \(week)", bundle: .app, locale: .app)
        case .agenda:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end)!
            let span = "\(page.anchor.formatted(.appDateTime.day().month(.abbreviated))) – \(last.formatted(.appDateTime.day().month(.abbreviated)))"
            return isCurrent ? String(localized: "Next 7 days", bundle: .app, locale: .app) : span
        }
    }

    /// "Today", "Tomorrow", then weekdays.
    func dayName(_ day: Date) -> String {
        Self.dayName(day, now: now, calendar: calendar)
    }

    static func dayName(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Today", bundle: .app, locale: .app) }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        if calendar.isDate(day, inSameDayAs: tomorrow) { return String(localized: "Tomorrow", bundle: .app, locale: .app) }
        // Russian weekdays are lower case; "Today" beside them isn't.
        let name = day.formatted(.appDateTime.weekday(.wide))
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

/// The Calendar page in the chosen theme.
struct ThemedCalendar: View {
    let theme: Theme
    let shown: CalendarShown

    var body: some View {
        CalendarContent(shown: shown).environment(\.pageLook, PageLook(theme))
    }
}

/// The part of a theme's page that changes with paging: a new page slides or
/// fades in, the header above it stays put. Over the days, a line says when
/// plans may be missing or old; while a page is first read it lies on the
/// page instead, so the days don't jump when it goes.
struct CalendarPages<Content: View>: View {
    @Environment(\.pageLook) private var look
    let shown: CalendarShown
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !shown.showsOff && !shown.coverage.isChecking {
                notice.padding(.top, 8)
            }
            pages
                .overlay {
                    if shown.coverage.isChecking {
                        notice
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(FamilyLook.of(look.theme).background, in: Capsule())
                            .overlay(Capsule().stroke(FamilyLook.of(look.theme).mute.opacity(0.4)))
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    private var notice: some View {
        CoverageLine(coverage: shown.coverage, now: shown.now, calendar: shown.calendar, look: .of(look.theme), size: 15)
    }

    private var pages: some View {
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
        modifier(CalendarSwipe(move: move))
    }
}

private struct CalendarSwipe: ViewModifier {
    let move: (Int) -> Void
    /// The rail is shut: a drag from the right edge opens it (#106).
    @Environment(\.menuButtonShown) private var menuButtonShown

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 40, coordinateSpace: .global).onEnded { drag in
                    // The panel is full screen, so the screen's width is the window's.
                    if menuButtonShown, RailMetrics.isEdge(
                        x: drag.startLocation.x, screenWidth: UIScreen.main.bounds.width
                    ) { return }
                    let dx = drag.translation.width
                    guard abs(dx) > 80, abs(dx) > abs(drag.translation.height) * 1.5 else { return }
                    move(dx < 0 ? 1 : -1)
                }
            )
    }
}

/// The Calendar page, after ha-frame-starter (#53): Day,
/// 3 days, Week and Month, and a card for a tapped event.
struct CalendarContent: View {
    @Environment(\.pageLook) private var look
    let shown: CalendarShown

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for the subtitle under the title, so the buttons stay put
            // whichever way the title is laid out.
            CalendarHeader(shown: shown).frame(height: 76)
            FrameRule().padding(.top, 12)
            CalendarPages(shown: shown) {
                if shown.showsOff {
                    AccessOffCard().frame(maxWidth: 560).padding(.top, 24)
                    Spacer(minLength: 0)
                } else {
                    switch shown.page.mode {
                    case .month: MonthPage(shown: shown)
                    // Agenda is no view of the Calendar; `CalendarMode.shown`
                    // never hands it here.
                    case .agenda, .day, .threeDays, .week: TimeGridPage(shown: shown)
                    }
                }
            }
            CalendarBottomRow(shown: shown) { FrameLegend(entries: shown.legend) }
        }
        .padding(.horizontal, 32)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(look.page.ignoresSafeArea())
        .foregroundColor(look.ink)
        .calendarSwipe(shown.move)
        .calendarCard(shown, theme: look.theme)
    }
}

extension CalendarShown {
    /// Whose event it is, for its card: the family member with the
    /// calendar, else the calendar's name.
    func owner(of event: CalendarEvent) -> String {
        family.owner(of: event.calendarID)?.name ?? event.calendarTitle
    }
}

extension View {
    /// The open card over a page: an event's, or a stack's list (#86).
    func calendarCard(_ shown: CalendarShown, theme: Theme) -> some View {
        overlay {
            if let card = shown.opened {
                CalendarCardLayer(close: { shown.open(nil) }) {
                    switch card {
                    case .event(let event):
                        EventCard(event: event, owner: shown.owner(of: event), calendar: shown.calendar) {
                            shown.open(nil)
                        }
                    case .group(let day, let events):
                        EventGroupCard(
                            day: day, events: events, calendar: shown.calendar, look: .of(theme),
                            open: { shown.open(.event($0)) },
                            close: { shown.open(nil) }
                        )
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Motion.tab), value: shown.opened)
    }
}

// MARK: - Header

/// The serif title with its caps subtitle, the view buttons, then
/// ‹ Today ›. The buttons keep their size; the title gives way (#44). Laid
/// out for the width it is given: on a narrow page the buttons tighten.
struct CalendarHeader: View {
    @Environment(\.pageLook) private var look
    let shown: CalendarShown
    /// Below this width the buttons tighten: beside the rail (about 865 pt),
    /// so the longest Russian week title fits unclipped.
    static let compactWidth: CGFloat = 900

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < Self.compactWidth
            HStack(alignment: .center, spacing: compact ? 10 : 16) {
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
                Spacer(minLength: 0)
                CalendarHeaderControls(shown: shown, compact: compact)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    /// The title's least room before it is too small to read; the header
    /// tests check the buttons leave it this much.
    static let titleRoom: CGFloat = 200

    private var title: some View {
        Text(shown.title)
            .font(look.serif(50))
            .lineLimit(1)
    }

    private var subtitle: some View {
        Text(shown.subtitle.uppercased())
            .font(look.caps(13)).tracking(1)
            .foregroundColor(look.mute)
            .lineLimit(1)
    }
}

/// The view buttons, then ‹ Today ›, at their own size.
struct CalendarHeaderControls: View {
    let shown: CalendarShown
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 10 : 16) {
            HStack(spacing: compact ? 4 : 6) {
                ForEach(CalendarMode.offered, id: \.self) { mode in
                    CapsuleButton(title: mode.title, selected: mode == shown.page.mode, compact: compact) {
                        shown.select(mode)
                    }
                }
            }
            HStack(spacing: compact ? 4 : 6) {
                RoundButton(symbol: "chevron.left", label: "Previous") { shown.move(-1) }
                // In ink while it leads back to today; plain and faded on
                // today's page, where it has nothing to do.
                CapsuleButton(title: "Today", filled: !shown.isCurrent, compact: compact, action: shown.today)
                    .opacity(shown.isCurrent ? 0.45 : 1)
                    .disabled(shown.isCurrent)
                RoundButton(symbol: "chevron.right", label: "Next") { shown.move(1) }
            }
        }
        .fixedSize()
    }
}

private struct CapsuleButton: View {
    @Environment(\.pageLook) private var look
    let title: LocalizedStringKey
    var selected = false
    /// Drawn in ink without being the selected view (Today).
    var filled = false
    var compact = false
    let action: () -> Void

    private var inked: Bool { selected || filled }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(look.caps(14)).tracking(0.8)
                .textCase(.uppercase)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 12 : 18)
                .frame(minHeight: 44)
                .foregroundColor(inked ? look.page : look.ink)
                .background(inked ? look.ink : look.fill, in: look.pill)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct RoundButton: View {
    @Environment(\.pageLook) private var look
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .heavy))
                .frame(width: 44, height: 44)
                .background(look.fill, in: look.pill)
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
        case .day: "Day"
        case .threeDays: "3 days"
        case .week: "Week"
        case .month: "Month"
        }
    }
}

// MARK: - Time grid

/// Day, 3 days or Week: a column per day on a time grid, all-day events on
/// top, timed ones as blocks (overlapping ones side by side, or stacked where
/// that is too narrow to read), today shaded, a red line for now. Columns share the width the page is given.
private struct TimeGridPage: View {
    @Environment(\.pageLook) private var look
    let shown: CalendarShown

    private let gutter: CGFloat = 40
    private let headerHeight: CGFloat = 34
    private let allDayRow: CGFloat = 20
    private let maxAllDayRows = 3

    private var calendar: Calendar { shown.calendar }

    var body: some View {
        let count = shown.page.mode.dayCount ?? 7
        let layout = WeekLayout.make(shown.events, start: shown.page.anchor, days: count, now: shown.now, calendar: calendar)
        let allDayRows = min(maxAllDayRows, layout.days.map(\.allDay.count).max() ?? 0)
        GeometryReader { geometry in
            let width = (geometry.size.width - gutter) / CGFloat(count)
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
                    if day.isToday && count > 1 {
                        Rectangle().fill(look.fill.opacity(0.7))
                            .frame(width: width, height: geometry.size.height)
                            .offset(x: gutter + CGFloat(index) * width)
                    }
                }
                // Hour lines and labels.
                ForEach(Array(hours), id: \.self) { hour in
                    let top = gridTop + CGFloat(hour - hours.lowerBound) * hourHeight
                    Rectangle().fill(look.grid).frame(height: 1)
                        .frame(width: geometry.size.width - gutter)
                        .offset(x: gutter, y: top)
                    // The first hour starts at the rule, so its label would sit on it.
                    if hour > hours.lowerBound && hour < hours.upperBound {
                        Text(String(format: "%02d", hour))
                            .font(look.caps(11)).foregroundColor(look.mute)
                            .offset(x: 4, y: top - 7)
                    }
                }
                // Day separators.
                ForEach(0...count, id: \.self) { index in
                    Rectangle().fill(look.grid)
                        .frame(width: 1, height: geometry.size.height)
                        .offset(x: gutter + CGFloat(index) * width)
                }
                ForEach(Array(layout.days.enumerated()), id: \.offset) { index, day in
                    let left = gutter + CGFloat(index) * width
                    dayLabel(day).frame(width: width - 1, height: headerHeight).offset(x: left + 1)
                    ForEach(Array(day.allDay.prefix(maxAllDayRows).enumerated()), id: \.element.id) { row, event in
                        let more = day.allDay.count - maxAllDayRows
                        let isLast = row == maxAllDayRows - 1 && more > 0
                        Button { shown.open(.event(event.id)) } label: {
                            Text(isLast ? String(localized: "+ \(more + 1) more", bundle: .app, locale: .app) : event.title)
                                .font(look.text(11, weight: .heavy))
                                .foregroundColor(isLast ? look.ink : look.onBlock)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .frame(width: width - 6, height: allDayRow - 3, alignment: .leading)
                                .background(isLast ? look.fill : look.block(event.color.color), in: look.shape(5))
                                .blockMark(look, isLast ? .clear : event.color.color)
                                .opacity(isLast ? 1 : event.shade)
                        }
                        .buttonStyle(.plain)
                        .disabled(isLast)
                        .offset(x: left + 3, y: headerHeight + CGFloat(row) * allDayRow)
                    }
                    ForEach(day.items(width: Double(width - 6))) { item in
                        switch item {
                        case .block(let block):
                            let start = y(block.start, day.day)
                            let height = max(16, y(block.end, day.day) - start)
                            let top = WeekGrid.top(start, height: height, page: geometry.size.height)
                            let columnWidth = (width - 6) / CGFloat(block.columns)
                            Button { shown.open(.event(block.event.id)) } label: {
                                WeekBlockView(block: block, height: height, showsPlace: count == 1)
                                    .frame(width: columnWidth - 2, height: height - 2)
                            }
                            .buttonStyle(.plain)
                            .offset(x: left + 3 + CGFloat(block.column) * columnWidth, y: top + 1)
                        case .stack(let stack):
                            let start = y(stack.start, day.day)
                            let height = max(16, y(stack.end, day.day) - start)
                            let top = WeekGrid.top(start, height: height, page: geometry.size.height)
                            WeekStackView(stack: stack, height: height - 2) {
                                shown.open(.group(day: day.day, ids: stack.blocks.map(\.id)))
                            }
                            .frame(width: width - 8, height: height - 2)
                            .offset(x: left + 3, y: top + 1)
                        }
                    }
                }
                // Now.
                if let todayIndex = layout.days.firstIndex(where: \.isToday) {
                    let day = layout.days[todayIndex].day
                    let top = y(shown.now, day)
                    if top >= gridTop && top <= geometry.size.height {
                        let left = gutter + CGFloat(todayIndex) * width
                        Rectangle().fill(look.alert).frame(width: width, height: 2).offset(x: left, y: top - 1)
                            .liveAnimation(shown.now)
                            .allowsHitTesting(false)
                        Circle().fill(look.alert).frame(width: 9, height: 9).offset(x: left - 4.5, y: top - 4.5)
                            .liveAnimation(shown.now)
                            .allowsHitTesting(false)
                    }
                }
                Rectangle().fill(look.ink).frame(height: 2)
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
            Text(day.day.formatted(.appDateTime.weekday(.abbreviated)).uppercased()).font(look.caps(12))
            Text(day.day.formatted(.appDateTime.day())).font(look.number(22))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .foregroundColor(day.isToday ? look.page : look.ink)
        .background(day.isToday ? look.ink : Color.clear, in: RoundedRectangle(cornerRadius: look.theme == .dial ? 10 : 0))
    }
}

private struct WeekBlockView: View {
    @Environment(\.pageLook) private var look
    let block: WeekBlock
    let height: CGFloat
    /// The Day view's blocks are wide enough for the place.
    var showsPlace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if height > 36 {
                title.lineLimit(height > 44 ? 2 : 1)
                Text(details).font(look.text(10, weight: .bold)).opacity(0.85).lineLimit(1)
            } else {
                // A short block: the start time beside the title when it fits.
                ViewThatFits(in: .horizontal) {
                    if showsPlace, let place = block.event.location {
                        beside("\(startTime) · \(place)")
                    }
                    beside(startTime)
                    title.lineLimit(1)
                }
            }
        }
        .foregroundColor(look.onBlock)
        .padding(.horizontal, look.isRuled ? 8 : 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(look.block(block.event.color.color), in: look.shape(6))
        .blockMark(look, block.event.color.color)
        .opacity(block.isOver ? 0.5 : block.event.shade)
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }

    private var title: some View {
        Text(block.event.title).font(look.text(12, weight: .heavy))
    }

    private func beside(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            title.lineLimit(1).fixedSize()
            Text(text).font(look.text(10, weight: .bold)).opacity(0.85).lineLimit(1).fixedSize()
        }
    }

    private var startTime: String {
        block.startsBeforeDay ? "…" : block.event.start.formatted(.appDateTime.hour().minute())
    }

    private var details: String {
        let style = Date.FormatStyle.appDateTime.hour().minute()
        let end = block.endsAfterDay ? "…" : block.event.end.formatted(style)
        guard showsPlace, let place = block.event.location else { return "\(startTime)–\(end)" }
        return "\(startTime)–\(end) · \(place)"
    }
}

// MARK: - Month

/// Whole weeks under a caps weekday row; each day lists all-day events as
/// filled labels, then timed ones as dot, time and title. Today's number
/// sits in an ink box; days outside the month are shaded.
private struct MonthPage: View {
    @Environment(\.pageLook) private var look
    let shown: CalendarShown

    var body: some View {
        let layout = MonthLayout.make(shown.events, month: shown.page.anchor, now: shown.now, calendar: shown.calendar)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(layout.weeks.first ?? [], id: \.day) { cell in
                    Text(cell.day.formatted(.appDateTime.weekday(.abbreviated)).uppercased())
                        .font(look.caps(12)).tracking(0.8).foregroundColor(look.mute)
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
                                MonthCellView(cell: cell, height: rowHeight, calendar: shown.calendar, open: shown.open)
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
    @Environment(\.pageLook) private var look
    let cell: MonthCell
    let height: CGFloat
    let calendar: Calendar
    let open: (CalendarSelection?) -> Void

    private let lineHeight: CGFloat = 17

    var body: some View {
        let room = max(0, Int((height - 38) / lineHeight))
        let shown = cell.events.count > room ? max(0, room - 1) : cell.events.count
        VStack(alignment: .leading, spacing: 2) {
            Text(cell.day.formatted(.appDateTime.day()))
                .font(look.number(22))
                .foregroundColor(cell.isToday ? look.page : (cell.inMonth ? look.ink : look.mute))
                .padding(.horizontal, cell.isToday ? 6 : 0)
                .padding(.vertical, cell.isToday ? 1 : 0)
                .background(cell.isToday ? look.ink : Color.clear, in: look.theme == .dial ? RoundedRectangle(cornerRadius: 500) : look.shape(7))
            ForEach(cell.events.prefix(shown)) { event in
                Button { open(.event(event.id)) } label: { row(event) }
                    .buttonStyle(.plain)
            }
            if cell.events.count > shown {
                Text("+ \(cell.events.count - shown) more")
                    .font(look.caps(10)).foregroundColor(look.mute)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.top, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cell.inMonth ? Color.clear : look.fill.opacity(0.6))
        .overlay(alignment: .trailing) { Rectangle().fill(look.grid).frame(width: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(look.grid).frame(height: 1) }
        .opacity(cell.inMonth ? 1 : 0.75)
    }

    @ViewBuilder private func row(_ event: CalendarEvent) -> some View {
        if event.isAllDay {
            Text(event.title)
                .font(look.text(11, weight: .heavy))
                .foregroundColor(look.onBlock)
                .lineLimit(1)
                .padding(.horizontal, look.isRuled ? 7 : 5)
                .frame(maxWidth: .infinity, minHeight: lineHeight - 2, alignment: .leading)
                .background(look.block(event.color.color), in: look.shape(4))
                .blockMark(look, event.color.color)
                .opacity(event.shade)
        } else {
            HStack(spacing: 4) {
                Circle().fill(event.color.color).frame(width: 7, height: 7)
                Text(time(of: event))
                    .font(look.text(11, weight: .heavy))
                Text(event.title).font(look.text(11, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: lineHeight - 2)
            .contentShape(Rectangle())
            .opacity(event.shade)
        }
    }

    /// Its start time; for an event carried over from the day before, "…"
    /// and the time it ends that day.
    private func time(of event: CalendarEvent) -> String {
        let style = Date.FormatStyle.appDateTime.hour().minute()
        guard event.start < cell.day else { return event.start.formatted(style) }
        let next = calendar.date(byAdding: .day, value: 1, to: cell.day) ?? cell.day
        return event.end <= next ? "…\(event.end.formatted(style))" : "…"
    }
}

// MARK: - Event card

/// A tapped event, read only (calendar data is never changed here): whose it
/// is, the serif title, the date and times, the place, and Close. The page
/// behind is dimmed; a tap there closes it too.
struct EventCard: View {
    @Environment(\.pageLook) private var look
    let event: CalendarEvent
    let owner: String
    let calendar: Calendar
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !owner.isEmpty {
                HStack(spacing: 8) {
                    Circle().fill(event.color.color).frame(width: 11, height: 11)
                    Text(owner.uppercased()).font(look.caps(14)).tracking(1.2).foregroundColor(look.mute)
                }
            }
            Text(event.title)
                .font(look.serif(44))
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
            Text(EventCardText.when(event, calendar: calendar))
                .font(look.text(19, weight: .heavy))
                .fixedSize(horizontal: false, vertical: true)
            if let place = event.location {
                Text(place)
                    .font(look.text(17, weight: .regular)).foregroundColor(look.mute)
                    .lineLimit(2)
            }
            HStack {
                Spacer()
                Button(action: close) {
                    Text("Close")
                        .font(look.text(18, weight: .heavy))
                        .padding(.horizontal, 24)
                        .frame(minHeight: 52)
                        .foregroundColor(look.page)
                        .background(look.ink, in: look.pill)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundColor(look.ink)
        .background(look.card)
        .overlay(alignment: .top) { Rectangle().fill(event.color.color).frame(height: 8) }
        .clipShape(look.shape(22))
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// The event card's text, built outside the view so it can be tested.
enum EventCardText {
    /// "18:00–19:00" for a row of a stack's card on `day`; "…" stands for a
    /// start or end on another day.
    static func hours(
        _ event: CalendarEvent, on day: Date, calendar: Calendar, locale: Locale = .app
    ) -> String {
        let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let start = event.start < day ? "…" : event.start.formatted(time)
        let end = event.end > next ? "…" : event.end.formatted(time)
        return "\(start)–\(end)"
    }

    /// "Wednesday 9 December · 16:30–18:00"; an all-day event says "All day",
    /// and one over several days names its first and last day.
    static func when(_ event: CalendarEvent, calendar: Calendar, locale: Locale = .app) -> String {
        var base = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        base.capitalizationContext = .beginningOfSentence
        let day = base.weekday(.wide).day().month(.wide)
        let time = base.hour().minute()
        if event.isAllDay {
            let last = calendar.date(byAdding: .day, value: -1, to: event.end) ?? event.start
            let days = calendar.isDate(event.start, inSameDayAs: last) || last < event.start
                ? event.start.formatted(day)
                : "\(event.start.formatted(day)) – \(last.formatted(day))"
            return "\(days) · \(String(localized: "All day", bundle: .app, locale: locale))"
        }
        // An event ending at midnight ends on the day it started.
        let lastMoment = max(event.start, event.end.addingTimeInterval(-1))
        if calendar.isDate(event.start, inSameDayAs: lastMoment) {
            return "\(event.start.formatted(day)) · \(event.start.formatted(time))–\(event.end.formatted(time))"
        }
        return "\(event.start.formatted(day)), \(event.start.formatted(time)) – \(event.end.formatted(day)), \(event.end.formatted(time))"
    }
}

// MARK: - Legend

/// One swatch per calendar on the page: whose colour is whose.
private struct FrameLegend: View {
    @Environment(\.pageLook) private var look
    let entries: [CalendarLegend.Entry]

    var body: some View {
        HStack(spacing: 18) {
            Spacer(minLength: 0)
            ForEach(entries, id: \.title) { entry in
                HStack(spacing: 6) {
                    look.shape(3).fill(entry.color.color).frame(width: 11, height: 11)
                    Text(entry.title.uppercased()).font(look.caps(12)).lineLimit(1)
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

/// Where the time grid puts a block.
enum WeekGrid {
    /// A block is never shorter than its title, so one in the day's last
    /// minutes moves up to stay on the page.
    static func top(_ y: CGFloat, height: CGFloat, page: CGFloat) -> CGFloat {
        max(min(y, page - height), 0)
    }
}
