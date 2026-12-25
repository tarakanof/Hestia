import HestiaKit
import SwiftUI

/// Home (Glance, and Active's Today) with its live data, in the chosen theme.
/// Frame filters it by the people on its top right (#91); Paper and Dial show the family's
/// buttons, the countdown and the next days.
struct GlanceScreen: View {
    var theme: Theme = .frame
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var weather: WeatherModel
    var family = Family()
    /// Who's home, on the members' buttons (`RootView` keeps it following).
    @ObservedObject var people: PeopleModel
    /// The members' lists, for a child's chores (`RootView` follows them).
    @ObservedObject var toDo: ToDoModel
    var countdowns: [Countdown] = []
    /// Whose plans and which day Frame shows, shared with the Calendar screen.
    var reading: Binding<ReadingContext> = .constant(ReadingContext())
    /// Frame's time scale is open (#112).
    var showsScale = false
    /// It can be dragged: on Glance the first touch only wakes the panel.
    var scaleMoves = true
    var openWeather: (() -> Void)?
    /// One tap on a member's button (Paper, Dial), a long press on a chip (Frame).
    var openMember: (UUID) -> Void = { _ in }
    /// Home Assistant's messages, newest first: cards on Frame's Home (#90).
    var messages: [PanelMessage] = []
    var dismissMessage: (UUID) -> Void = { _ in }
    /// Whose request for another day's events it is (`CalendarModel.browse`).
    @State private var screenID = UUID()
    /// The instant drawn instead of the clock's, for tests with a fixed day.
    var fixedNow: Date?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = fixedNow ?? context.date
            let picked = theme == .frame ? reading.wrappedValue.filter.member : nil
            // Another day than today, or another hour, on its own.
            let browsed = browsedDay(now: now)
            // The lessons join here, on the way to the screen: the calendar
            // model, and what it keeps, never has them.
            let days = HomeLayout.days(
                calendar.events, family: family, member: picked, theme: theme, browsed: browsed,
                count: CalendarModel.dayCount, now: now, calendar: calendar.calendar
            )
            let shownDays = theme == .frame ? days.count : 2
            let coverage = coverage(
                of: Agenda.range(now: browsed ?? now, count: shownDays, calendar: calendar.calendar),
                for: picked, now: now
            )
            let report = weather.shown(at: now)
            let age = weather.age(at: now)
            let warning = weather.warnings.warnings.sign(at: now)?.level
            let members = family.tiles(
                people: people.rows(for: family, at: now),
                chores: toDo.liveItems(in:)
            )
            Group {
                switch theme {
                case .frame:
                    GlanceContent(
                        now: now, access: calendar.access, coverage: coverage, days: days,
                        calendar: calendar.calendar,
                        weather: report, weatherAge: age, warning: warning, family: family, members: members,
                        countdowns: countdowns, filter: picked, chores: chores(of: picked),
                        openWeather: openWeather,
                        tapMember: { id in
                            change { $0.tap(id, in: family) }
                        },
                        openMember: openMember,
                        step: { count in
                            change { $0.stepHome(count, now: now, calendar: calendar.calendar) }
                        },
                        returnToToday: { change { $0.returnToToday() } },
                        showsSchoolWeek: reading.wrappedValue.showsSchoolWeek,
                        openDay: { day in
                            change { $0.open(day, now: now, calendar: calendar.calendar) }
                        },
                        timeline: timeline(around: browsed ?? now, for: picked, now: now),
                        // One day: what overlaps it shares out its rows all the same.
                        around: { timeline(around: $0, for: picked, now: now, margin: 0) },
                        crossed: { log(day: $0, now: now) },
                        moment: reading.wrappedValue.moment, selected: reading.wrappedValue.selected,
                        scaleMoves: scaleMoves,
                        scrub: { instant in
                            move(now: now) { $0.scrub(to: instant, calendar: calendar.calendar) }
                        },
                        choose: { event, instant in
                            move(now: now) { $0.select(event, at: instant, calendar: calendar.calendar) }
                        },
                        messages: messages, dismissMessage: dismissMessage
                    )
                case .paper:
                    PaperGlance(
                        now: now, access: calendar.access, coverage: coverage, days: days,
                        calendar: calendar.calendar, weather: report, weatherAge: age, warning: warning, members: members,
                        countdowns: countdowns, openWeather: openWeather, openMember: openMember
                    )
                case .dial:
                    DialGlance(
                        now: now, access: calendar.access, coverage: coverage, days: days,
                        calendar: calendar.calendar, weather: report, weatherAge: age, warning: warning, members: members,
                        countdowns: countdowns, openWeather: openWeather, openMember: openMember
                    )
                }
            }
            // Keyed on today too, so a page left open past midnight lets go
            // of a day that has become today; and not on the day itself, or
            // each one dragged across would start its own read.
            .task(id: Browse(
                weeks: browsed.map { HomeTimeline.loaded(around: $0, calendar: calendar.calendar) },
                today: calendar.calendar.startOfDay(for: now)
            )) {
                await calendar.browse(
                    browsed.map { HomeTimeline.loaded(around: $0, calendar: calendar.calendar) }, by: screenID
                )
            }
        }
        .onDisappear {
            Task { await calendar.browse(nil, by: screenID) }
        }
    }

    private struct Browse: Equatable {
        let weeks: DateInterval?
        let today: Date
    }

    /// The day read in Frame, today too once the time scale has left now; nil
    /// while Home follows the clock, and in the other themes.
    private func browsedDay(now: Date) -> Date? {
        guard theme == .frame, !reading.wrappedValue.isLive(now: now, calendar: calendar.calendar) else { return nil }
        return reading.wrappedValue.day(now: now, calendar: calendar.calendar)
    }

    private func coverage(of range: DateInterval, for member: UUID?, now: Date) -> ScheduleCoverage {
        calendar.coverage(
            of: range, only: family.calendars(for: member, shared: theme.sharedInPersonalView), family: family, now: now
        ).joined(with: family.schoolCoverage(for: member, theme: theme))
    }

    /// The scale's days, unless it is put away or the school week is in the
    /// day's place.
    private func timeline(around day: Date, for member: UUID?, now: Date, margin: Int? = nil) -> HomeTimeline? {
        guard theme == .frame, showsScale, !reading.wrappedValue.showsSchoolWeek else { return nil }
        return HomeTimeline(
            calendar.events, family: family, member: member, theme: theme, around: day, calendar: calendar.calendar,
            margin: margin
        ) { owner, range in
            switch owner {
            case .all: coverage(of: range, for: member, now: now)
            // Their own calendars and school: the shared ones are the household's.
            case .member(let id): coverage(of: range, for: id, now: now)
            case .household: calendar.householdCoverage(of: range, family: family, now: now)
            }
        }
    }

    /// The time scale is on another day. Only how far that is from today is
    /// logged.
    private func log(day instant: Date, now: Date) {
        let offset = calendar.calendar.dateComponents(
            [.day], from: calendar.calendar.startOfDay(for: now), to: calendar.calendar.startOfDay(for: instant)
        ).day ?? 0
        Log.display.notice("time scale on day \(offset, privacy: .public)")
    }

    /// The time scale moved the page. Only the day it is on is logged.
    private func move(now: Date, _ apply: (inout ReadingContext) -> Void) {
        let before = reading.wrappedValue.day(now: now, calendar: calendar.calendar)
        apply(&reading.wrappedValue)
        let day = reading.wrappedValue.day(now: now, calendar: calendar.calendar)
        guard day != before else { return }
        log(day: day, now: now)
    }

    /// Applies a tap and logs what it changed. The Glance page fading out sees
    /// the end of the touch that woke the panel too; it changes nothing there.
    private func change(_ apply: (inout ReadingContext) -> Void) {
        let before = reading.wrappedValue
        apply(&reading.wrappedValue)
        let after = reading.wrappedValue
        guard after != before else { return }
        if after.filter != before.filter {
            Log.display.notice("home filter \(after.filter.member == nil ? "off" : "on", privacy: .public)")
        } else {
            let isToday = after.isToday(now: Date(), calendar: calendar.calendar)
            let page = after.showsSchoolWeek ? "week" : "day"
            Log.display.notice("home \(page, privacy: .public) \(isToday ? "today" : "browsed", privacy: .public)")
        }
    }

    /// The picked member's chores, when they have a child's list.
    private func chores(of id: UUID?) -> PersonToDo? {
        guard let member = family.member(id), member.hasChores, let list = member.toDoList else { return nil }
        return toDo.personToDo(list)
    }
}

/// Frame's Home for given data, so previews and tests can feed it directly: a
/// newspaper page (#105). Across the top the clock, the weather and the people
/// over a soft fade, the date on its lower edge, the time scale (#112), the
/// forecast, then the agenda and beside it the countdown, Home Assistant's messages (#90), a picked
/// child's chores and the next school day (#109), when there are any.
struct GlanceContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The menu button floats over the page's bottom right corner (#106).
    @Environment(\.menuButtonShown) private var menuButtonShown
    let now: Date
    let access: CalendarAccess
    /// Whether every plan for the days is here: only then is an empty agenda
    /// a free one.
    var coverage = ScheduleCoverage.confirmed
    /// The day in the date row: today, or the one other day being read.
    /// Already filtered. The first is the day the page is headed with.
    let days: [AgendaDay]
    let calendar: Calendar
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    /// The level of the warning that holds or is near (#155).
    var warning: WeatherWarning.Level?
    /// Whose each event is: the initial in its disc.
    var family = Family()
    /// A chip per member on the top right. None without members.
    var members: [MemberTile] = []
    /// Settings › Calendar: the Countdown card shows the nearest to come.
    var countdowns: [Countdown] = []
    /// The member picked; nil for everyone.
    var filter: UUID?
    /// Their chores, when they have a child's list: shown on the right.
    var chores: PersonToDo?
    var openWeather: (() -> Void)?
    /// A tap on a name; nil for Everyone.
    var tapMember: (UUID?) -> Void = { _ in }
    var openMember: (UUID) -> Void = { _ in }
    /// So many days on, or back.
    var step: (Int) -> Void = { _ in }
    var returnToToday: () -> Void = {}
    /// The school week in place of the day; a day when there are no students.
    var showsSchoolWeek = false
    /// The next school day's card, or a day of the school week.
    var openDay: (CountdownDay) -> Void = { _ in }
    /// The time scale's days; nil while it is put away.
    var timeline: HomeTimeline?
    /// The same around another day, for the strip while it moves.
    var around: ((Date) -> HomeTimeline?)?
    var crossed: (Date) -> Void = { _ in }
    /// The instant the scale was moved to; nil on a day as it opens.
    var moment: Date?
    /// The event chosen at that instant.
    var selected: String?
    var scaleMoves = true
    /// The scale has come to rest at another instant, or was stepped or
    /// tapped to one.
    var scrub: (Date) -> Void = { _ in }
    /// An event chosen in the agenda or on the scale, and its instant.
    var choose: (String, Date) -> Void = { _, _ in }
    /// Home Assistant's messages, newest first, until Done.
    var messages: [PanelMessage] = []
    var dismissMessage: (UUID) -> Void = { _ in }

    static let margin: CGFloat = 18
    static let spacing: CGFloat = 14
    /// Between the clock and the weather, besides the spacing: with it Kula
    /// Belgrade stands behind neither, however much the weather says (#174). The
    /// city grows with the header, the clock doesn't. `clock`: its width.
    static func towerRoom(height: CGFloat, clock: CGFloat) -> CGFloat {
        let tower = (HeaderArt.towerX + HeaderArt.towerHalf + 4) * height / HeaderArt.designHeight
        return max(tower - margin - clock - spacing, 0)
    }
    /// The header's clocks, whose widths don't change with the time.
    static let clockWidth: CGFloat = 180
    static let longClockWidth: CGFloat = 220
    /// The date row's height; half of it lies over the header's fade.
    private static let dateRow = HomeDateRow.height
    /// Counts taps on Now, each of which brings the agenda back to its top.
    @State private var restored = 0
    /// Not observed here: only the cursor and the agenda follow the finger.
    @State private var finger = HomeScrub()

    /// The day on the page, by the rows it shows.
    private var day: Date { days.first?.day ?? calendar.startOfDay(for: now) }
    private var isToday: Bool { calendar.isDate(day, inSameDayAs: now) }
    /// Today as it goes by.
    private var isLive: Bool { isToday && moment == nil }
    /// Where the scale stands, and whose row the agenda lights once it has
    /// left now. With the scale put away an opened day lights none.
    private var center: Date? {
        guard let day = days.first, timeline != nil || moment != nil else { return nil }
        return HomeTimeline.center(of: day, moment: moment, now: now, calendar: calendar)
    }

    var body: some View {
        let school = HomeSchool(
            family: family, member: family.member(filter)?.id, day: CountdownDay(day, calendar: calendar),
            showsWeek: showsSchoolWeek
        )
        let hasSide = choresShown || countdownShown || !messages.isEmpty || !school.next.isEmpty
        GeometryReader { page in
            let headerHeight = HomeLayout.headerHeight(screen: page.size.height)
            let scene = HeaderScene(weather, now: now)
            let columns = HomeLayout.columnWidths(
                total: page.size.width - 2 * Self.margin, spacing: Self.spacing, hasSide: hasSide
            )
            VStack(alignment: .leading, spacing: 0) {
                header(height: headerHeight, scene: scene)
                date(isWeek: !school.weeks.isEmpty)
                    .frame(height: Self.dateRow)
                    .padding(.top, -Self.dateRow / 2)
                    .padding(.horizontal, Self.margin)
                // The scale carries the forecast on its own axis; put away, the
                // selected day's forecast stands in its place.
                if school.weeks.isEmpty, let timeline, let center, let shown = days.first {
                    HomeScale(
                        timeline: timeline, day: shown, coverage: coverage, center: center, selected: selected,
                        family: family, now: now, calendar: calendar, scrub: finger,
                        around: around, crossed: crossed,
                        forecast: weather.map { HomeForecastTrack($0, now: now, calendar: calendar) },
                        openWeather: openWeather, moves: scaleMoves, read: scrub, choose: { choose($0, on: day) }
                    )
                    .padding(.horizontal, Self.margin)
                    .padding(.top, 2)
                } else if school.weeks.isEmpty, let weather {
                    HomeForecast(report: weather, day: day, now: now, calendar: calendar)
                        .opensWeather(openWeather)
                        .padding(.horizontal, Self.margin)
                        .padding(.top, 2)
                }
                Group {
                    if school.weeks.isEmpty {
                        HStack(alignment: .top, spacing: Self.spacing) {
                            agenda(school, hasSide: hasSide).frame(width: columns.agenda)
                            if let side = columns.side {
                                sideColumn(school).frame(width: side)
                            }
                        }
                    } else {
                        SchoolWeekView(
                            weeks: school.weeks, named: filter == nil,
                            day: CountdownDay(day, calendar: calendar), open: open
                        )
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.top, 8)
                .padding(.bottom, Self.spacing)
            }
            // On Glance the first touch only wakes the panel.
            .skySigns(
                moon: scene.moon, wind: scene.wind, height: headerHeight, moonInset: moonInset,
                look: WeatherLook(.frame), isOn: openWeather != nil
            )
        }
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
        .tint(Frame.teal)
        // The filter swaps the days and the right side: a glide, or a fade
        // under Reduce Motion.
        .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.9), value: filter)
        // A message arrives or goes, the first and the last included: the
        // side column's cards glide (#90 review).
        .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.85), value: messages.map(\.id))
    }

    /// The clock on the left, the weather in the middle and the people on the
    /// right, over Belgrade in the weather and the light of now (#115).
    private func header(height: CGFloat, scene: HeaderScene) -> some View {
        HStack(alignment: .top, spacing: Self.spacing) {
            let time = ClockText.time(now, locale: .app, timeZone: calendar.timeZone)
            // A 12-hour time is half as wide again.
            FrameClock(time: time, size: time.count > 5 ? 56 : 74)
                .fixedSize()
            // There without weather too, so the people stay on the right.
            ZStack {
                if let weather {
                    HomeWeather(report: weather, now: now, age: weatherAge, ink: scene.ink, wind: scene.wind, warning: warning)
                        .opensWeather(openWeather)
                } else if let warning {
                    WarningSign(level: warning, size: 44).opensWeather(openWeather)
                }
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.leading, Self.towerRoom(height: height, clock: time.count > 5 ? Self.longClockWidth : Self.clockWidth))
            // Words don't lie over the Moon or a bolt.
            if scene.moon != nil || scene.lightning { Color.clear.frame(width: HeaderScenery.moonRoom(height: height)) }
            if !members.isEmpty {
                HomePeople(
                    tiles: members, selected: filter, tap: switchReader, open: openMember,
                    // Clear of the date row and the padding above.
                    height: height - Self.dateRow / 2 - 12
                )
                .foregroundColor(Frame.ink)
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 8)
        .frame(height: height, alignment: .top)
        .foregroundColor(scene.ink.text)
        .background(HeaderScenery(scene: scene, height: height, moonInset: moonInset).ignoresSafeArea())
    }

    /// The Moon's room is beside the people, who are on the right.
    private var moonInset: CGFloat {
        Self.margin + (members.isEmpty ? 0 : HomePeople.width(members.count) + Self.spacing)
    }

    /// Another person keeps the time the scale stands at. An opened day stands
    /// at its first plan, which would be another for them, so that instant is
    /// held first. Today goes on following the clock.
    private func switchReader(to id: UUID?) {
        if !settle(), timeline != nil, !isToday, moment == nil, let center { scrub(center) }
        tapMember(id)
    }

    /// Ends a scale still moving where it stands, so that what follows starts
    /// from the day the date shows. Says whether it was moving.
    @discardableResult
    private func settle() -> Bool {
        guard let instant = finger.instant else { return false }
        finger.stop()
        scrub(instant)
        return true
    }

    private func date(isWeek: Bool) -> some View {
        GlidingDateRow(scrub: finger, day: day, now: now, calendar: calendar, showsWeek: isWeek, step: {
            settle()
            step($0)
        }, returnToToday: {
            finger.stop()
            restored += 1
            returnToToday()
        })
    }

    /// Whatever takes the page to another time stops a scale still gliding.
    private func open(_ day: CountdownDay) {
        finger.stop()
        openDay(day)
    }

    private func choose(_ event: CalendarEvent, on day: Date) {
        finger.stop()
        choose(event.id, HomeTimeline.start(of: event, on: day, calendar: calendar))
    }

    private func agenda(_ school: HomeSchool, hasSide: Bool) -> some View {
        HomeDayList(
            days: days, now: now, calendar: calendar, family: family, isEveryone: filter == nil, restored: restored,
            isWhole: !isLive, coverage: coverage, moment: isLive ? nil : center, selected: selected,
            choose: timeline == nil || !scaleMoves ? nil : { choose($0, on: $1) }
        ) {
            agendaLead(school)
        }
        .padding(.horizontal, 14)
        // With no side column this card is the one under the menu button: it
        // keeps its width and its rows stop short of it.
        .padding(.trailing, menuButtonShown && !hasSide ? FrameMenuButton.clearance - 14 : 0)
        .padding(.top, 8)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Whose plans these are and the day's school; then calendars off, or a day
    /// with nothing left or nothing at all (or whose plans may be missing).
    @ViewBuilder private func agendaLead(_ school: HomeSchool) -> some View {
        HomeWhose(member: family.member(filter), hasMembers: !members.isEmpty)
        if !school.today.isEmpty {
            // Tight: seven rows fit under it and the household's lanes (#118).
            SchoolSummary(students: school.today, named: filter == nil)
                .padding(.vertical, 2)
        }
        // Lessons are there with the calendars off: a line says so over them.
        if access == .denied, HomeLayout.isFree(days) {
            AccessOffCard(sides: 0)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let empty {
                    Text(CoverageText.empty(coverage, free: empty))
                        .font(Frame.text(19, weight: .semibold))
                        .padding(.top, 10)
                }
                // Without calendars the headline says so.
                if !coverage.hasNoCalendars {
                    CoverageLine(coverage: coverage, now: now, calendar: calendar, look: .of(.frame))
                }
            }
            .padding(.top, coverage.isConfirmed ? 0 : 6)
            .padding(.bottom, coverage.isConfirmed && empty == nil ? 0 : 8)
        }
    }

    /// What the day says when it has no row to show; nil when it has one. An
    /// all-day event has its own row.
    private var empty: String? {
        guard days.first?.allDay.isEmpty ?? true else { return nil }
        guard isLive else {
            guard days.first?.timed.isEmpty ?? true else { return nil }
            return isToday
                ? String(localized: "Nothing planned today", bundle: .app, locale: .app)
                : String(localized: "Nothing planned", bundle: .app, locale: .app)
        }
        guard HomeLayout.today(days) == nil else { return nil }
        return HomeLayout.free(days) == .done
            ? String(localized: "Nothing more today", bundle: .app, locale: .app)
            : String(localized: "Nothing planned today", bundle: .app, locale: .app)
    }

    private var choresShown: Bool { chores != nil && family.member(filter) != nil }

    /// The list is this week's, whichever day is read.
    private var isAnotherWeek: Bool {
        !CountdownDay(day, calendar: calendar).isSameWeek(as: CountdownDay(now, calendar: calendar))
    }

    private var countdownShown: Bool {
        !choresShown && !Countdowns.upcoming(countdowns, now: now, calendar: calendar).isEmpty
    }

    /// The Countdown first, then Home Assistant's messages, or a picked child's
    /// chores, and the next school day at the foot. The last card before it
    /// takes the room left. One stack for every mix, so the Countdown keeps the
    /// one picked and the cards glide.
    private func sideColumn(_ school: HomeSchool) -> some View {
        // The menu button is over the last card: the school cards keep clear
        // of it themselves.
        let above = school.next.isEmpty ? foot : 0
        return VStack(alignment: .leading, spacing: 12) {
            if countdownShown {
                CountdownCard(countdowns: countdowns, now: now, calendar: calendar, fills: messages.isEmpty)
                    // Its text can shrink, so it would ask for less room than
                    // it takes and push the last card off the page.
                    .fixedSize(horizontal: false, vertical: !messages.isEmpty)
                    .environment(\.cardFoot, messages.isEmpty ? above : 0)
                    .transition(.opacity)
            }
            if !messages.isEmpty {
                // Messages that don't fit are counted. A picked child's chores
                // keep their room: one message above them.
                let most = choresShown ? 1 : 4
                ViewThatFits(in: .vertical) {
                    messageCard(shown: most)
                    messageCard(shown: min(3, most))
                    messageCard(shown: min(2, most))
                    messageCard(shown: 1)
                }
                .environment(\.cardFoot, choresShown ? 0 : above)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            if choresShown, let chores, let member = family.member(filter) {
                PersonToDoList(
                    toDo: chores, big: true, compact: true, anotherWeek: isAnotherWeek,
                    tint: member.swatch, look: .of(.frame), fills: true
                )
                .environment(\.cardFoot, above)
                // The next person's card is a new one: nothing of the earlier
                // list stays, and its ticks are no celebration of theirs.
                .id(member.id)
                .transition(.asymmetric(
                    insertion: reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)),
                    removal: .identity
                ))
            }
            if !school.next.isEmpty {
                NextSchoolDays(
                    students: school.next, named: filter == nil,
                    fills: !choresShown && !countdownShown && messages.isEmpty, open: open
                )
                // The cards above can count or scroll what doesn't fit.
                .layoutPriority(1)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The room the side column's last card keeps under the menu button.
    private var foot: CGFloat { menuButtonShown ? FrameMenuButton.clearance : 0 }

    private func messageCard(shown: Int) -> some View {
        HomeMessages(
            messages: messages, shown: shown, now: now, calendar: calendar,
            fills: !choresShown, dismiss: dismissMessage
        )
    }
}

/// The date row, which goes with the time scale while it moves; the rest of
/// the page waits for it to stop.
private struct GlidingDateRow: View {
    @ObservedObject var scrub: HomeScrub
    let day: Date
    let now: Date
    let calendar: Calendar
    let showsWeek: Bool
    let step: (Int) -> Void
    let returnToToday: () -> Void

    var body: some View {
        HomeDateRow(
            day: scrub.day ?? day, now: now, calendar: calendar, showsWeek: showsWeek,
            step: step, returnToToday: returnToToday
        )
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
    /// The text's side inset: none where it sits inside another card.
    var sides: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Calendars are off").font(Frame.heading(25))
            Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                .font(Frame.text(17, weight: .medium))
                .foregroundColor(Frame.mute)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, sides)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

#Preview("Home") {
    GlanceContent(
        now: .now, access: .granted, days: GlanceSample.days,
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
        Agenda.days(events, now: .now, count: 1, calendar: calendar)
    }
}
