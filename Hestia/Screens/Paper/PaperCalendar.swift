import HestiaKit
import SwiftUI

/// The Calendar page in the Paper theme (prototype direction A): a serif
/// title, quiet text tabs, hairlines and thin colour marks.
struct PaperCalendar: View {
    let shown: CalendarShown

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaperCalendarHeader(shown: shown)
            Rectangle().fill(Paper.rule).frame(height: 1).padding(.top, 10)
            CalendarPages(shown: shown, theme: .paper) {
                if shown.showsOff {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Calendars are off").font(Paper.serif(34, weight: .regular))
                        Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                            .font(Paper.text(18)).foregroundColor(Paper.mute)
                    }
                    .padding(.top, 28)
                } else {
                    switch shown.page.mode {
                    case .agenda: PaperAgenda(shown: shown)
                    // Day and 3 days are Frame's; `CalendarPage.shown(in:)` never
                    // hands them here (#53).
                    case .day, .threeDays, .week: PaperWeek(shown: shown)
                    case .month: PaperMonth(shown: shown)
                    }
                }
            }
            CalendarBottomRow(shown: shown, theme: .paper) { PaperLegend(entries: shown.legend) }
        }
        .padding(.horizontal, 36)
        .padding(.top, 18)
        .padding(.bottom, 8)
        .foregroundColor(Paper.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Paper.paper.ignoresSafeArea())
        .calendarSwipe(shown.move)
        .calendarCard(shown, theme: .paper)
    }
}

struct PaperCalendarHeader: View {
    let shown: CalendarShown

    private var title: some View {
        Text(shown.title).font(Paper.serif(40, weight: .regular)).lineLimit(1)
    }

    private var subtitle: some View {
        Text(shown.subtitle).font(Paper.text(16)).foregroundColor(Paper.mute).lineLimit(1)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            // The buttons keep their size; when title and subtitle don't fit
            // side by side, the subtitle goes under the title (#48, as #44).
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 14) { title; subtitle }
                VStack(alignment: .leading, spacing: 0) {
                    title.minimumScaleFactor(0.6)
                    subtitle.minimumScaleFactor(0.8)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            PaperArrow(symbol: "chevron.left", label: "Previous") { shown.move(-1) }
            PaperArrow(symbol: "chevron.right", label: "Next") { shown.move(1) }
            Button(action: shown.today) {
                Text("Today").font(Paper.text(16)).fixedSize().padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(shown.isCurrent ? 0.35 : 1)
            .disabled(shown.isCurrent)
            Rectangle().fill(Paper.rule).frame(width: 1, height: 22).padding(.horizontal, 6)
            ForEach(Theme.paper.calendarModes, id: \.self) { mode in
                let selected = mode == shown.page.mode
                Button { shown.select(mode) } label: {
                    Text(mode.title)
                        .font(Paper.text(16, weight: selected ? .medium : .regular))
                        .foregroundColor(selected ? Paper.ink : Paper.mute)
                        // The words stay whole; the title gives way.
                        .fixedSize()
                        .padding(.bottom, 4)
                        .overlay(alignment: .bottom) {
                            if selected { Rectangle().fill(Paper.ink).frame(height: 2) }
                        }
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private struct PaperArrow: View {
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .regular))
                .foregroundColor(Paper.mute)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Agenda

/// Seven days in two columns of quiet lists; empty days are left out except
/// today.
private struct PaperAgenda: View {
    let shown: CalendarShown
    private let maxRows = 9

    var body: some View {
        let days = Agenda.days(shown.events, from: shown.page.anchor, count: 7, now: shown.now, calendar: shown.calendar)
        let (left, right) = Agenda.columns(days, keeping: shown.calendar.startOfDay(for: shown.now))
        if left.isEmpty && right.isEmpty {
            Text(CoverageText.empty(shown.coverage, free: String(localized: "Nothing planned these seven days", bundle: .app, locale: .app)))
                .font(Paper.serif(30, weight: .regular)).foregroundColor(Paper.mute)
                .padding(.top, 28)
        } else {
            CalendarScroll {
                HStack(alignment: .top, spacing: 56) {
                    column(left)
                    column(right)
                }
                .padding(.top, 22)
            }
        }
    }

    private func column(_ days: [AgendaDay]) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(days, id: \.day) { day in
                section(day)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func section(_ day: AgendaDay) -> some View {
        let isToday = shown.calendar.isDate(day.day, inSameDayAs: shown.now)
        let rows = day.allDay.map { ($0, nil as AgendaEntry?) } + day.timed.map { ($0.event, $0 as AgendaEntry?) }
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(shown.dayName(day.day)) \(day.day.formatted(.appDateTime.day()))".uppercased())
                .font(Paper.text(14, weight: isToday ? .semibold : .regular)).tracking(1.1)
                .foregroundColor(isToday ? Paper.ink : Paper.mute)
                .padding(.bottom, 4)
            if rows.isEmpty {
                Text(CoverageText.empty(shown.coverage, free: String(localized: "Nothing planned", bundle: .app, locale: .app)))
                    .font(Paper.text(18)).foregroundColor(Paper.mute).padding(.vertical, 7)
            }
            ForEach(rows.prefix(maxRows), id: \.0.id) { event, entry in
                HStack(alignment: .center, spacing: 12) {
                    Text(PaperWhen.row(entry))
                        .font(Paper.text(17).monospacedDigit()).foregroundColor(Paper.mute)
                        .lineLimit(1)
                        .frame(width: 96, alignment: .leading)
                    RoundedRectangle(cornerRadius: 2).fill(event.color.color).frame(width: 4, height: 20)
                    Text(event.title).font(Paper.text(18)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 7)
                .overlay(alignment: .bottom) { Rectangle().fill(Paper.hairline).frame(height: 1) }
                .opacity(entry?.isOver == true ? 0.4 : event.shade)
            }
            if rows.count > maxRows {
                Text("+ \(rows.count - maxRows) more").font(Paper.text(14)).foregroundColor(Paper.mute).padding(.top, 6)
            }
        }
    }
}

// MARK: - Week

/// Seven days on a time grid of hairlines: all-day events as tinted labels on
/// top, timed ones as tinted blocks with a colour edge (overlapping ones side
/// by side, or stacked where that is too narrow to read), a red line for now.
private struct PaperWeek: View {
    let shown: CalendarShown

    private let gutter: CGFloat = 52
    private let headerHeight: CGFloat = 44
    private let allDayRow: CGFloat = 20
    private let maxAllDayRows = 2

    var body: some View {
        let calendar = shown.calendar
        let layout = WeekLayout.make(shown.events, start: shown.page.anchor, now: shown.now, calendar: calendar)
        let allDayRows = min(maxAllDayRows, layout.days.map(\.allDay.count).max() ?? 0)
        GeometryReader { geometry in
            let width = (geometry.size.width - gutter) / 7
            let gridTop = headerHeight + CGFloat(allDayRows) * allDayRow + 8
            let hours = layout.hours
            let hourHeight = (geometry.size.height - gridTop - 6) / CGFloat(hours.upperBound - hours.lowerBound)
            let y = { (date: Date, day: Date) -> CGFloat in
                gridTop + CGFloat(WeekLayout.hour(of: date, in: day, calendar: calendar) - Double(hours.lowerBound)) * hourHeight
            }

            ZStack(alignment: .topLeading) {
                ForEach(Array(hours), id: \.self) { hour in
                    let top = gridTop + CGFloat(hour - hours.lowerBound) * hourHeight
                    Rectangle().fill(Paper.hairline).frame(width: geometry.size.width - gutter, height: 1)
                        .offset(x: gutter, y: top)
                    if (hour - hours.lowerBound) % 2 == 0 && hour < hours.upperBound {
                        Text(verbatim: String(format: "%d:00", hour))
                            .font(Paper.text(12).monospacedDigit()).foregroundColor(Paper.mute)
                            .offset(x: 0, y: top - 8)
                    }
                }
                ForEach(Array(layout.days.enumerated()), id: \.offset) { index, day in
                    let left = gutter + CGFloat(index) * width
                    dayLabel(day).frame(width: width, height: headerHeight).offset(x: left)
                    ForEach(Array(day.allDay.prefix(maxAllDayRows).enumerated()), id: \.element.id) { row, event in
                        let more = day.allDay.count - maxAllDayRows
                        let isLast = row == maxAllDayRows - 1 && more > 0
                        Text(isLast ? String(localized: "+ \(more + 1) more", bundle: .app, locale: .app) : event.title)
                            .font(Paper.text(11, weight: .medium))
                            .foregroundColor(isLast ? Paper.mute : event.color.color)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(width: width - 6, height: allDayRow - 3, alignment: .leading)
                            .background(isLast ? Paper.hairline : event.color.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 3))
                            .opacity(isLast ? 1 : event.shade)
                            .offset(x: left + 3, y: headerHeight + CGFloat(row) * allDayRow)
                    }
                    ForEach(day.items(width: Double(width - 6))) { item in
                        switch item {
                        case .block(let block):
                            let top = y(block.start, day.day)
                            let height = max(16, y(block.end, day.day) - top)
                            let columnWidth = (width - 6) / CGFloat(block.columns)
                            PaperBlock(block: block, height: height)
                                .frame(width: columnWidth - 2, height: height - 2)
                                .offset(x: left + 3 + CGFloat(block.column) * columnWidth, y: top + 1)
                        case .stack(let stack):
                            let top = y(stack.start, day.day)
                            let height = max(16, y(stack.end, day.day) - top)
                            WeekStackView(stack: stack, height: height - 2, theme: .paper) {
                                shown.open(.group(day: day.day, ids: stack.blocks.map(\.id)))
                            }
                            .frame(width: width - 8, height: height - 2)
                            .offset(x: left + 3, y: top + 1)
                        }
                    }
                }
                if let todayIndex = layout.days.firstIndex(where: \.isToday) {
                    let top = y(shown.now, layout.days[todayIndex].day)
                    if top >= gridTop && top <= geometry.size.height {
                        Rectangle().fill(Paper.accent).frame(width: width, height: 2)
                            .offset(x: gutter + CGFloat(todayIndex) * width, y: top - 1)
                            .liveAnimation(shown.now)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .padding(.top, 8)
    }

    /// "Tue 8", today's number in red.
    private func dayLabel(_ day: WeekDay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(day.day.formatted(.appDateTime.weekday(.abbreviated)))
                .font(Paper.text(15, weight: day.isToday ? .medium : .regular))
                .foregroundColor(day.isToday ? Paper.ink : Paper.mute)
            Text(day.day.formatted(.appDateTime.day()))
                .font(Paper.serif(24, weight: .regular))
                .foregroundColor(day.isToday ? Paper.accent : Paper.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PaperBlock: View {
    let block: WeekBlock
    let height: CGFloat

    var body: some View {
        let color = block.event.color.color
        (Text(start).fontWeight(.semibold) + Text(verbatim: " ") + Text(block.event.title))
            .font(Paper.text(12).monospacedDigit())
            .lineLimit(height > 40 ? 3 : 1)
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color.opacity(0.11))
            .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3) }
            .clipped()
            .opacity(block.isOver ? 0.5 : block.event.shade)
    }

    private var start: String {
        block.startsBeforeDay ? "…" : block.event.start.formatted(.appDateTime.hour().minute())
    }
}

// MARK: - Month

/// Whole weeks under hairlines: a serif number per day, then a dot and title
/// per event; today's number in red.
private struct PaperMonth: View {
    let shown: CalendarShown

    var body: some View {
        let layout = MonthLayout.make(shown.events, month: shown.page.anchor, now: shown.now, calendar: shown.calendar)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(layout.weeks.first ?? [], id: \.day) { cell in
                    Text(cell.day.formatted(.appDateTime.weekday(.abbreviated)).uppercased())
                        .font(Paper.text(13)).tracking(1).foregroundColor(Paper.mute)
                        .padding(.leading, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 8)
            GeometryReader { geometry in
                let rowHeight = geometry.size.height / CGFloat(max(layout.weeks.count, 1))
                VStack(spacing: 0) {
                    ForEach(Array(layout.weeks.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 0) {
                            ForEach(week) { cell in
                                PaperMonthCell(cell: cell, height: rowHeight).frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: rowHeight)
                    }
                }
            }
        }
        .padding(.top, 4)
    }
}

private struct PaperMonthCell: View {
    let cell: MonthCell
    let height: CGFloat

    var body: some View {
        let lineHeight: CGFloat = 16
        let room = max(0, Int((height - 40) / lineHeight))
        let shown = cell.events.count > room ? max(0, room - 1) : cell.events.count
        VStack(alignment: .leading, spacing: 2) {
            Text(cell.day.formatted(.appDateTime.day()))
                .font(Paper.serif(22, weight: .regular))
                .foregroundColor(cell.isToday ? Paper.accent : Paper.ink)
                .opacity(cell.inMonth ? 1 : 0.3)
            ForEach(cell.events.prefix(shown)) { event in
                HStack(spacing: 5) {
                    Circle().fill(event.color.color).frame(width: 6, height: 6)
                    Text(event.title).font(Paper.text(11)).lineLimit(1)
                }
                .frame(height: lineHeight - 2)
                .opacity((cell.inMonth ? 1 : 0.5) * event.shade)
            }
            if cell.events.count > shown {
                Text("+ \(cell.events.count - shown) more").font(Paper.text(10)).foregroundColor(Paper.mute)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .top) { Rectangle().fill(Paper.rule).frame(height: 1) }
    }
}

// MARK: - Legend

private struct PaperLegend: View {
    let entries: [CalendarLegend.Entry]

    var body: some View {
        HStack(spacing: 18) {
            Spacer(minLength: 0)
            ForEach(entries, id: \.title) { entry in
                HStack(spacing: 6) {
                    Circle().fill(entry.color.color).frame(width: 8, height: 8)
                    Text(entry.title).font(Paper.text(13)).foregroundColor(Paper.mute).lineLimit(1)
                }
            }
        }
        .frame(height: 24)
        .padding(.top, 4)
    }
}

#Preview("Paper Agenda") { PaperCalendar(shown: CalendarSample.shown(.agenda)) }
#Preview("Paper Week") { PaperCalendar(shown: CalendarSample.shown(.week)) }
#Preview("Paper Month") { PaperCalendar(shown: CalendarSample.shown(.month)) }
