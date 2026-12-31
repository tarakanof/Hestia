import HestiaKit
import SwiftUI

/// Colours and type the family's chips and person page take from the theme.
struct FamilyLook {
    let theme: Theme
    let background: Color
    let ink: Color
    let mute: Color
    let fill: Color
    let line: Color
    let title: (CGFloat) -> Font
    let text: (CGFloat, Font.Weight) -> Font

    static func of(_ theme: Theme) -> FamilyLook {
        switch theme {
        case .frame:
            FamilyLook(
                theme: theme, background: Frame.paper, ink: Frame.ink, mute: Frame.mute, fill: Frame.fill,
                line: Frame.ink, title: { Frame.serif($0) }, text: { Frame.text($0, weight: $1) }
            )
        case .paper:
            FamilyLook(
                theme: theme, background: Paper.paper, ink: Paper.ink, mute: Paper.mute, fill: Paper.hairline,
                line: Paper.rule, title: { Paper.serif($0, weight: .regular) }, text: { Paper.text($0, weight: $1) }
            )
        case .dial:
            FamilyLook(
                theme: theme, background: DialPalette.day.background, ink: DialPalette.day.ink, mute: DialPalette.day.dim,
                fill: DialPalette.day.track, line: DialPalette.day.tick,
                title: { DialPalette.font($0, weight: .regular) }, text: { DialPalette.font($0, weight: $1) }
            )
        }
    }
}

extension FamilyMember {
    /// `Family.validated()` keeps the colour in the palette.
    var swatch: Color { CalendarPalette.colors[color].color }
}

/// A member's picture in a disc of their colour.
struct MemberPicture: View {
    let member: FamilyMember
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(member.swatch)
            switch member.picture {
            case .emoji(let emoji):
                Text(emoji).font(.system(size: size * 0.58))
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Chips

/// One chip per family member, beside the Calendar's legend. A tap filters
/// the pages to that member (again: everyone); a long press opens their page.
struct FamilyChips: View {
    let shown: CalendarShown
    let look: FamilyLook

    var body: some View {
        if !shown.family.members.isEmpty {
            // Names while they fit; pictures only when they don't.
            ViewThatFits(in: .horizontal) {
                chips(named: true)
                chips(named: false)
            }
        }
    }

    private func chips(named: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(shown.family.members) { member in
                FamilyChip(
                    member: member, selected: shown.filter == member.id, named: named, look: look,
                    tap: { shown.tapMember(member.id) }, open: { shown.openMember(member.id) }
                )
            }
        }
        .fixedSize()
    }
}

private struct FamilyChip: View {
    @Environment(\.pageLook) private var page
    let member: FamilyMember
    let selected: Bool
    let named: Bool
    let look: FamilyLook
    let tap: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            MemberPicture(member: member, size: 30)
            if named {
                Text(member.name)
                    .font(look.text(16, .semibold))
                    .lineLimit(1)
                    .padding(.trailing, 6)
            }
        }
        .padding(4)
        .controlFace(page, chosen: selected)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(page.pill)
        .onTapGesture(perform: tap)
        .onLongPressGesture(minimumDuration: 0.5, perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(member.name))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(Text("Shows only their calendars. Touch and hold for their page."))
        .accessibilityAction(.default, tap)
        .accessibilityAction(named: Text("Open Page"), open)
    }
}

/// The chips on the left of the Calendar's bottom row, the theme's legend on
/// the right; the legend gives way when both don't fit.
struct CalendarBottomRow<Legend: View>: View {
    let shown: CalendarShown
    @ViewBuilder let legend: Legend
    @Environment(\.pageLook) private var look
    @Environment(\.menuButtonShown) private var menuButtonShown

    /// Past the screen's own margin, the row stops short of the menu button.
    private static var menuRoom: CGFloat { FrameMenuButton.clearance }

    var body: some View {
        HStack(spacing: 16) {
            FamilyChips(shown: shown, look: .of(look.theme))
            ViewThatFits(in: .horizontal) {
                legend
                Color.clear.frame(height: 1)
            }
        }
        .padding(.trailing, menuButtonShown ? Self.menuRoom : 0)
        // As tall as the button reaches, so the grid above ends clear of it.
        .frame(minHeight: menuButtonShown ? FrameMenuButton.clearance + 2 : 0)
    }
}

// MARK: - Person page

/// What a member's person page shows, so snapshots feed it directly.
struct PersonShown {
    let member: FamilyMember
    let days: [AgendaDay]
    let now: Date
    let calendar: Calendar
    let access: CalendarAccess
    /// Whether every plan of theirs is here: only then is an empty day free.
    var coverage = ScheduleCoverage.confirmed
    /// Nil when the member has no to-do list.
    let toDo: PersonToDo?
    var close: () -> Void = {}

    var isBig: Bool { member.layout == .bigAndSimple }

    /// The calendars are off and nothing else is known of their days.
    var showsOff: Bool { access == .denied && HomeLayout.isFree(days) }

    /// The big & simple page's first card: on now, or next (#78).
    var next: CalendarEvent? { isBig ? PersonAgenda.next(in: days, now: now) : nil }
}

/// A member's to-do list as the page shows it.
struct PersonToDo {
    let items: [HAToDoItem]
    /// Says why the list is empty or can't be ticked.
    let status: String?
    let pending: Set<String>
    let canTick: Bool
    /// A child's stars toward their goal (#65); nil without HA's helpers.
    var stars: ChoreStars?
    var toggle: (String) -> Void = { _ in }
}

/// A member's page, opened by a long press on their button on Home or on
/// their Calendar chip: today and the next days from their
/// calendars, and their to-do list. Big & simple (for a child) uses larger
/// type, puts what's next first in words a child reads, and shows the
/// chores' bar in their colour.
struct PersonPage: View {
    let shown: PersonShown
    let look: FamilyLook

    @Environment(\.menuButtonShown) private var menuButtonShown
    private var page: PageLook { PageLook(look.theme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // Paper's columns have rules of their own.
            if !(showsColumns && page.isRuled) {
                Rectangle().fill(look.line).frame(height: shown.isBig ? 3 : 2).padding(.top, 14)
            }
            HStack(alignment: .top, spacing: shown.isBig ? 40 : 14) {
                if showsColumns {
                    column(shown.days.prefix(1), size: 1.15)
                    column(shown.days.dropFirst(), size: 1)
                } else {
                CalendarScroll {
                    VStack(alignment: .leading, spacing: shown.isBig ? 28 : 20) {
                        if shown.showsOff {
                            Text("Calendars are off").font(look.title(30)).foregroundColor(look.mute)
                        } else if shown.coverage.hasNoCalendars {
                            Text("No calendars to show").font(look.title(30)).foregroundColor(look.mute)
                        } else {
                            CoverageLine(
                                coverage: shown.coverage, now: shown.now, calendar: shown.calendar, look: look,
                                size: shown.isBig ? 20 : 15
                            )
                            if let next = shown.next {
                                ChildNextCard(
                                    event: next, now: shown.now, calendar: shown.calendar,
                                    tint: shown.member.swatch, look: look
                                )
                            }
                            ForEach(Array(shown.days.enumerated()), id: \.element.day) { index, day in
                                PersonDay(shown: shown, day: day, big: shown.isBig && index == 0, look: look)
                            }
                        }
                    }
                    .padding(.top, 18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                }
                if let toDo = shown.toDo {
                    PersonToDoList(toDo: toDo, big: shown.isBig, tint: shown.member.swatch, look: look)
                        .environment(\.cardFoot, menuButtonShown ? FrameMenuButton.clearance : 0)
                        .frame(width: shown.isBig ? 420 : 250)
                        .padding(.top, shown.isBig ? 18 : 14)
                }
            }
            // With no chores card there, the days stop short of the menu button.
            .padding(.trailing, menuButtonShown && shown.toDo == nil && !showsColumns ? FrameMenuButton.clearance : 0)
        }
        .padding(.horizontal, PageLook.margin)
        .padding(.top, 14)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(look.ink)
        .background(look.background.ignoresSafeArea())
        .environment(\.pageLook, page)
    }

    /// Today beside the days after it, on cards as Home's.
    private var showsColumns: Bool { !shown.isBig && !shown.showsOff && !shown.coverage.hasNoCalendars }

    private func column(_ days: ArraySlice<AgendaDay>, size: CGFloat) -> some View {
        let isLast = days.endIndex == shown.days.endIndex && shown.toDo == nil
        return CalendarScroll {
            VStack(alignment: .leading, spacing: 22) {
                if days.startIndex == shown.days.startIndex {
                    CoverageLine(coverage: shown.coverage, now: shown.now, calendar: shown.calendar, look: look, size: 15)
                }
                ForEach(days, id: \.day) { PersonDay(shown: shown, day: $0, big: false, size: size, look: look) }
            }
            .padding(.vertical, 16)
            .padding(.bottom, isLast && menuButtonShown ? FrameMenuButton.clearance : 0)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, page.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .homeCard(page)
        .padding(.top, 14)
    }

    private var header: some View {
        HStack(spacing: 18) {
            MemberPicture(member: shown.member, size: shown.isBig ? 84 : 60)
            Text(shown.member.name)
                .font(look.title(shown.isBig ? 60 : 44))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 12)
            // A child closes their page too: a target they can hit.
            CloseButton(look: page, size: shown.isBig ? 64 : 54, close: shown.close)
        }
    }
}

private struct PersonDay: View {
    let shown: PersonShown
    let day: AgendaDay
    /// Today on the big & simple page.
    let big: Bool
    /// The words' size on a card with room for it.
    var size: CGFloat = 1
    let look: FamilyLook

    var body: some View {
        let rows = day.allDay.map { (event: $0, time: String(localized: "All day", bundle: .app, locale: .app), isOver: false) }
            + day.timed.map { (event: $0.event, time: time(of: $0), isOver: $0.isOver) }
        VStack(alignment: .leading, spacing: big ? 12 : (shown.isBig ? 6 : 2)) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(DayLineText.day(day.day, now: shown.now, calendar: shown.calendar))
                    .font(look.text(big ? 34 : (shown.isBig ? 24 : 21 * size), .bold))
                if !shown.isBig {
                    Text(day.day.formatted(.appDateTime.day().month(.wide)))
                        .font(look.title(20 * size)).foregroundColor(look.mute)
                }
            }
            if rows.isEmpty {
                Text(CoverageText.empty(shown.coverage, free: shown.isBig && shown.calendar.isDate(day.day, inSameDayAs: shown.now)
                     ? String(localized: "Nothing more today", bundle: .app, locale: .app) : String(localized: "Nothing planned", bundle: .app, locale: .app)))
                    .font(look.title(big ? 30 : 20 * size)).foregroundColor(look.mute)
            }
            ForEach(rows, id: \.event.id) { row in
                HStack(spacing: big ? 16 : 10) {
                    Text(row.time)
                        .font(look.text(big ? 26 : (shown.isBig ? 20 : 15 * size), .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: big ? 110 : (shown.isBig ? 86 : 58 * size), alignment: .leading)
                    if let symbol = row.event.schoolSymbol {
                        Image(systemName: symbol)
                            .font(.system(size: big ? 18 : 13 * size, weight: .semibold))
                            .foregroundColor(row.event.color.color)
                            .frame(width: big ? 16 : 16 * size)
                            // The big page shows the icon alone.
                            .accessibilityLabel(Text(verbatim: row.event.schoolCaption ?? ""))
                            .accessibilityHidden(!shown.isBig)
                    } else {
                        Circle().fill(row.event.color.color).frame(width: big ? 16 : 11 * size, height: big ? 16 : 11 * size)
                            .frame(width: big ? 16 : 16 * size)
                    }
                    Text(row.event.title)
                        .font(look.text(big ? 32 : (shown.isBig ? 24 : 18 * size), big ? .semibold : .medium))
                        .lineLimit(big ? 2 : 1)
                        .layoutPriority(1)
                    if !shown.isBig, let from = row.event.schoolCaption ?? (row.event.calendarTitle.isEmpty ? nil : row.event.calendarTitle) {
                        Text(verbatim: from)
                            .font(look.text(14 * size, .regular)).foregroundColor(look.mute).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .opacity(row.isOver ? 0.4 : 1)
                // As Home's rows.
                .frame(minHeight: shown.isBig ? nil : 36 * size)
                .overlay(alignment: .bottom) {
                    if !shown.isBig { Rectangle().fill(PageLook(look.theme).rule).frame(height: 1) }
                }
            }
        }
    }

    private func time(of entry: AgendaEntry) -> String {
        let style = Date.FormatStyle.appDateTime.hour().minute()
        switch entry.time {
        case .starts(let start): return start.formatted(style)
        case .ends(let end): return "…" + end.formatted(style)
        case .allDay: return String(localized: "All day", bundle: .app, locale: .app)
        }
    }
}

/// A member's to-do list with ticks; big & simple shows the chores' bar and
/// celebrates the last tick. On their page, and on Home while the name filter
/// picks them (#91).
struct PersonToDoList: View {
    let toDo: PersonToDo
    let big: Bool
    /// Home's card for the week (#110): the count beside its name in place of
    /// the bar, and smaller rows, so three show above the next school day. It
    /// takes the height it is offered.
    var compact = false
    /// The day being read is in another week: the card says whose list this is.
    var anotherWeek = false
    /// The member's colour: the bar, the ticks and the celebration take it.
    let tint: Color
    let look: FamilyLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cardFoot) private var cardFoot
    @Environment(\.pageLook) private var page
    /// What is being celebrated, for a few seconds.
    @State private var celebrating: Celebration.Kind?
    @State private var celebration = ChoreCelebration()
    @State private var goalCelebration = StarGoalCelebration()

    private var progress: ChoreProgress { ChoreProgress(toDo.items) }
    private var reading: ChoreCelebration.Reading {
        .init(progress: progress, live: toDo.canTick, settled: toDo.pending.isEmpty)
    }
    private var starReading: StarGoalCelebration.Reading {
        .init(stars: toDo.stars, live: toDo.canTick, settled: toDo.pending.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : big ? 10 : 4) {
            if compact {
                weekHeading
            } else {
                Text(big ? "Chores" : "To-do").font(look.text(big ? 30 : 20, .bold))
                    .padding(.bottom, big ? 6 : 4)
            }
            if big, let stars = toDo.stars { StarGoalRow(stars: stars, compact: compact, tint: tint, look: look, reduceMotion: reduceMotion) }
            if big && !compact && progress.total > 0 { ChoreBar(progress: progress, tint: tint, look: look, reduceMotion: reduceMotion) }
            // On Home it stays in view over a list that scrolls.
            if compact, let status = toDo.status { statusLine(status) }
            // A list longer than the page scrolls inside the card.
            ViewThatFits(in: .vertical) {
                rows
                CalendarScroll { rows }
            }
        }
        .padding(.vertical, compact ? 14 : big ? 24 : 16)
        .padding(.horizontal, compact ? 14 : big ? 24 : page.inset)
        .padding(.bottom, cardFoot)
        .frame(maxWidth: .infinity, maxHeight: compact || !big ? .infinity : nil, alignment: .topLeading)
        .background {
            if compact {
                page.shape(16).fill(page.lit.opacity(0.5))
            } else {
                // Under a rule in Paper, on a card in the others.
                Color.clear.homeCard(page)
            }
        }
        .background(GeometryReader { box in
            Color.clear.preference(key: ChoreCardFrame.self, value: compact ? box.frame(in: .global) : .zero)
        })
        .overlay { if let celebrating { Celebration(kind: celebrating, tint: tint, look: look, reduceMotion: reduceMotion) } }
        .onChange(of: reading) { [reading] new in
            guard big, celebration.update(from: reading, to: new) else { return }
            Log.toDo.notice("chores: all done, celebrating")
            celebrate(.allDone)
        }
        .onChange(of: starReading) { [starReading] new in
            guard big, goalCelebration.update(from: starReading, to: new) else { return }
            Log.toDo.notice("stars: goal reached, celebrating")
            // The goal outshines the last chore of the day.
            celebrate(.goal(new.stars?.reward))
        }
    }

    /// "Chores this week" and how many are done; the count only while the
    /// list is live, so it is never a stale one.
    private var weekHeading: some View {
        let counts = toDo.canTick && progress.total > 0
        let title = String(localized: "Chores this week", bundle: .app, locale: .app)
        let week = String(localized: "Current week", bundle: .app, locale: .app)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: title).font(look.text(21, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if counts {
                    Text(verbatim: "\(progress.done)/\(progress.total)")
                        .font(look.text(19, .bold)).monospacedDigit()
                }
            }
            if anotherWeek {
                Text(verbatim: week).font(look.text(14, .semibold)).foregroundColor(look.mute)
            }
        }
        .padding(.bottom, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: anotherWeek ? "\(title), \(week)" : title))
        .accessibilityValue(counts ? Text("\(progress.done) of \(progress.total)") : Text(verbatim: ""))
        .accessibilityAddTraits(.isHeader)
    }

    private func statusLine(_ status: String) -> some View {
        Text(status).font(look.text(compact ? 15 : big ? 20 : 15, .regular)).foregroundColor(look.mute)
    }

    private func celebrate(_ kind: Celebration.Kind) {
        if case .goal = celebrating { return }
        celebrating = kind
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if celebrating == kind { celebrating = nil }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : big ? 10 : 4) {
            ForEach(toDo.items) { item in
                Button { toDo.toggle(item.uid) } label: {
                    HStack(spacing: compact ? 10 : big ? 16 : 12) {
                        Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: compact ? 26 : big ? 38 : 26, weight: .regular))
                            .foregroundColor(item.isDone ? (big ? tint : look.mute) : look.ink)
                        Text(item.summary)
                            .font(look.text(compact ? 18 : big ? 28 : 19, .medium))
                            .strikethrough(item.isDone)
                            .foregroundColor(item.isDone ? look.mute : look.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if toDo.pending.contains(item.uid) { ProgressView() }
                    }
                    .frame(minHeight: big && !compact ? 60 : 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!toDo.canTick)
                .accessibilityAddTraits(item.isDone ? .isSelected : [])
                .background(GeometryReader { box in
                    Color.clear.preference(key: ChoreRowFrames.self, value: compact ? [item.uid: box.frame(in: .global)] : [:])
                })
            }
            if !compact, let status = toDo.status { statusLine(status) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where Home's chores card is, and each of its rows.
struct ChoreCardFrame: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct ChoreRowFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

/// The chores' progress bar: it fills with each tick.
private struct ChoreBar: View {
    let progress: ChoreProgress
    let tint: Color
    let look: FamilyLook
    let reduceMotion: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.18))
                    Capsule().fill(tint)
                        .frame(width: box.size.width * progress.fraction)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress.fraction)
                }
            }
            .frame(height: 22)
            Text("\(progress.done) of \(progress.total)")
                .font(look.text(20, .semibold)).foregroundColor(look.mute).monospacedDigit()
        }
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Chores done"))
        .accessibilityValue(Text("\(progress.done) of \(progress.total)"))
    }
}

/// Shown for a few seconds when the last chore is ticked, or a tick reaches
/// the stars' goal (#65). Under Reduce Motion it is a still card; otherwise
/// the stars burst and settle.
private struct Celebration: View {
    enum Kind: Equatable {
        case allDone
        /// The goal reached, with its reward when the parent set one.
        case goal(String?)
    }

    let kind: Kind
    let tint: Color
    let look: FamilyLook
    let reduceMotion: Bool
    @State private var burst = false

    private static let angles = Array(stride(from: 0.0, to: 360.0, by: 45.0))

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16).fill(look.background.opacity(0.94))
            if !reduceMotion {
                ForEach(Self.angles, id: \.self) { angle in
                    Image(systemName: "star.fill")
                        .font(.system(size: 26))
                        .foregroundColor(tint.opacity(0.85))
                        .offset(x: burst ? 150 * cos(angle * .pi / 180) : 0,
                                y: burst ? 150 * sin(angle * .pi / 180) : 0)
                        .opacity(burst ? 0.9 : 0)
                }
            }
            VStack(spacing: 12) {
                Image(systemName: "star.fill").font(.system(size: 64)).foregroundColor(tint)
                title.font(look.title(40)).multilineTextAlignment(.center).padding(.horizontal, 16)
            }
            .scaleEffect(reduceMotion || burst ? 1 : 0.6)
        }
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.6)) { burst = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    private var title: Text {
        switch kind {
        case .allDone: Text("All done!")
        case .goal(let reward?): Text("Goal reached: \(reward)!")
        case .goal(nil): Text("Goal reached!")
        }
    }
}

/// A child's stars toward their goal (#65): the count in gold with the
/// reward and a bar, today's new stars under it; once reached, a card in
/// their colour that stays until a parent resets the count in Home Assistant.
private struct StarGoalRow: View {
    let stars: ChoreStars
    /// Home's narrower column.
    let compact: Bool
    let tint: Color
    let look: FamilyLook
    let reduceMotion: Bool

    static let gold = Color(red: 0.96, green: 0.69, blue: 0.11)

    var body: some View {
        Group {
            if stars.reached { reached } else { counting }
        }
        .padding(.bottom, compact ? 4 : 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Stars"))
        .accessibilityValue(value)
    }

    private var counting: some View {
        HStack(alignment: .center, spacing: compact ? 10 : 14) {
            Image(systemName: "star.fill")
                .font(.system(size: compact ? 26 : 34))
                .foregroundColor(Self.gold)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(stars.total) / \(stars.goal)")
                        .font(look.text(compact ? 20 : 26, .bold)).monospacedDigit()
                    if stars.today > 0 {
                        Text("+\(stars.today) today")
                            .font(look.text(compact ? 13 : 16, .semibold)).foregroundColor(look.mute)
                    }
                    Spacer(minLength: 6)
                    if let reward = stars.reward {
                        Text(reward)
                            .font(look.text(compact ? 15 : 20, .bold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Self.gold.opacity(0.22))
                        Capsule().fill(Self.gold)
                            .frame(width: box.size.width * stars.fraction)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: stars.fraction)
                    }
                }
                .frame(height: compact ? 8 : 12)
            }
        }
    }

    private var reached: some View {
        HStack(spacing: compact ? 10 : 14) {
            Image(systemName: "star.circle.fill")
                .font(.system(size: compact ? 28 : 38))
                .foregroundColor(Self.gold)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let reward = stars.reward { Text("Goal reached: \(reward)!") } else { Text("Goal reached!") }
                }
                .font(look.text(compact ? 17 : 22, .heavy))
                .lineLimit(2).minimumScaleFactor(0.7)
                Text(verbatim: "\(stars.total) / \(stars.goal)")
                    .font(look.text(compact ? 13 : 16, .semibold)).monospacedDigit().opacity(0.85)
            }
            Spacer(minLength: 0)
        }
        .foregroundColor(.white)
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.vertical, compact ? 8 : 12)
        .background(tint, in: RoundedRectangle(cornerRadius: 14))
    }

    private var value: Text {
        let count = Text("\(stars.total) of \(stars.goal)")
        guard let reward = stars.reward else { return count }
        return count + Text(verbatim: ", \(reward)")
    }
}

/// The person page over Home or the Calendar screen, fed by the calendar and
/// the member's to-do list (`RootView` follows every member's list).
struct PersonScreen: View {
    let member: FamilyMember
    let family: Family
    let theme: Theme
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var toDo: ToDoModel
    let close: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            PersonPage(shown: PersonShown(
                member: member,
                days: PersonAgenda.days(
                    calendar.events, member: member, family: family,
                    school: true, now: context.date, calendar: calendar.calendar
                ),
                now: context.date, calendar: calendar.calendar, access: calendar.access,
                coverage: calendar.coverage(
                    of: PersonAgenda.range(for: member.layout, now: context.date, calendar: calendar.calendar),
                    only: Set(member.calendars), family: family, now: context.date
                ).joined(with: family.schoolCoverage(for: member.id)),
                toDo: member.toDoList.map { toDo.personToDo($0, now: context.date) },
                close: close
            ), look: .of(theme))
        }
    }

}

extension ToDoModel {
    /// A list as a page shows it: its items, why it can't be ticked, ticks
    /// on their way.
    func personToDo(_ list: String, now: Date = Date()) -> PersonToDo {
        let items = items(in: list)
        return PersonToDo(
            items: items,
            status: statusMessage(in: list),
            pending: Set(items.map(\.uid).filter { isPending($0, in: list) }),
            canTick: connection(of: list) == .live,
            stars: stars(for: list, now: now, calendar: .autoupdatingCurrent),
            toggle: { uid in Task { await self.toggle(uid, in: list) } }
        )
    }
}

/// A sample family over `SampleEvents`' calendars, for previews and snapshots.
enum FamilySample {
    static let mila = FamilyMember(
        id: UUID(uuidString: "5A3B1E2C-0000-4000-8000-000000000001")!,
        name: "Mila", color: 2, picture: .emoji("🦊"),
        calendars: [SampleEvents.mila.entityID], toDoList: "todo.mila", layout: .bigAndSimple
    )
    static let mum = FamilyMember(
        id: UUID(uuidString: "5A3B1E2C-0000-4000-8000-000000000002")!,
        name: "Mum", color: 1, picture: .symbol("heart.fill"), calendars: [SampleEvents.mum.entityID]
    )
    static let dad = FamilyMember(
        id: UUID(uuidString: "5A3B1E2C-0000-4000-8000-000000000003")!,
        name: "Dad", color: 0, picture: .symbol("bicycle"), calendars: [SampleEvents.dad.entityID],
        toDoList: "todo.dad"
    )
    static let family = Family(members: [mum, dad, mila], sharedCalendars: [SampleEvents.family.entityID])

    /// A made-up school: two shifts whose orders differ, a double lesson, a
    /// day without a first lesson and a free Thursday in the first shift. The
    /// week of Monday 7 September 2026 has the first shift.
    static let timetable: SchoolTimetable = {
        func period(_ start: (Int, Int), _ end: (Int, Int), _ subjects: [String]) -> SchoolPeriod {
            SchoolPeriod(
                start: TimeOfDay(hour: start.0, minute: start.1), end: TimeOfDay(hour: end.0, minute: end.1),
                subjects: subjects
            )
        }
        return SchoolTimetable(
            first: [
                period((9, 0), (9, 40), ["Pottery", "", "Botany", "", "Drama"]),
                period((9, 50), (10, 30), ["Pottery", "Chess", "Chess", "", "Botany"]),
                period((10, 45), (11, 25), ["Botany", "Drama", "Music", "", "Pottery"]),
                period((11, 35), (12, 15), ["Chess", "Music", "Astronomy", "", "Pottery"]),
                period((12, 25), (13, 5), ["Music", "Botany", "", "", "Chess"]),
            ],
            second: [
                period((13, 30), (14, 10), ["Music", "Botany", "Drama", "Chess", "Astronomy"]),
                period((14, 20), (15, 0), ["Botany", "Botany", "Pottery", "Music", "Drama"]),
                period((15, 15), (15, 55), ["Drama", "Chess", "Pottery", "Astronomy", "Botany"]),
                period((16, 5), (16, 45), ["Pottery", "Music", "", "Drama", "Chess"]),
            ],
            referenceWeek: CountdownDay(year: 2026, month: 9, day: 7)
        )
    }()

    /// The family with Mila, and `others`, at school.
    static func school(_ others: [FamilyMember] = []) -> Family {
        var family = family
        for student in [mila] + others { family.setTimetable(timetable, for: student.id) }
        return family
    }

    static let items = [
        HAToDoItem(uid: "1", summary: "Feed the cat", status: .completed),
        HAToDoItem(uid: "2", summary: "Pack the swimming bag", status: .needsAction),
        HAToDoItem(uid: "3", summary: "Read for 20 minutes", status: .needsAction),
        HAToDoItem(uid: "4", summary: "Tidy the desk", status: .needsAction),
    ]

    /// More items than the big & simple page has room for.
    static let longList = items + (5...16).map {
        HAToDoItem(uid: "\($0)", summary: "Chore \($0)", status: .needsAction)
    }

    static func person(
        _ member: FamilyMember, now: Date = .now, calendar: Calendar = .autoupdatingCurrent,
        items: [HAToDoItem] = FamilySample.items, stars: ChoreStars? = nil, family: Family = FamilySample.family
    ) -> PersonShown {
        let range = PersonAgenda.range(for: member.layout, now: now, calendar: calendar)
        let events = SampleEvents.events(in: range, now: now, calendar: calendar)
        return PersonShown(
            member: member,
            days: PersonAgenda.days(events, member: member, family: family, school: true, now: now, calendar: calendar),
            now: now, calendar: calendar, access: .granted,
            toDo: PersonToDo(items: items, status: nil, pending: [], canTick: true, stars: stars)
        )
    }
}

#Preview("Person") { PersonPage(shown: FamilySample.person(FamilySample.dad), look: .of(.frame)) }
#Preview("Person, big & simple") { PersonPage(shown: FamilySample.person(FamilySample.mila), look: .of(.paper)) }
