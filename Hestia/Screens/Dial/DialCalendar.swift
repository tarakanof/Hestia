import HestiaKit
import SwiftUI

/// The Calendar page in the Dial theme (prototype direction C): days as
/// timelines, one lane per calendar, and a month of small rings, one segment
/// per event. Pill tabs; SF Rounded on dark.
struct DialCalendar: View {
    let shown: CalendarShown

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DialCalendarHeader(shown: shown)
            CalendarPages(shown: shown, theme: .dial) {
                if shown.showsOff {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Calendars are off").font(DialPalette.font(30, weight: .regular))
                        Text("Allow Hestia in Settings › Privacy & Security › Calendars.")
                            .font(DialPalette.font(17, weight: .regular)).foregroundColor(DialPalette.day.dim)
                    }
                    .padding(.top, 40)
                } else {
                    switch shown.page.mode {
                    case .agenda: DialAgenda(shown: shown)
                    // Day and 3 days are Frame's; `CalendarPage.shown(in:)` never
                    // hands them here (#53).
                    case .day, .threeDays, .week: DialWeek(shown: shown)
                    case .month: DialMonth(shown: shown)
                    }
                }
            }
            CalendarBottomRow(shown: shown, theme: .dial) { DialLegend(entries: shown.legend) }
        }
        .padding(.horizontal, 36)
        .padding(.top, 18)
        .padding(.bottom, 8)
        .foregroundColor(DialPalette.day.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DialPalette.day.background.ignoresSafeArea())
        .calendarSwipe(shown.move)
    }
}

struct DialCalendarHeader: View {
    let shown: CalendarShown
    private let border = Color(red: 0.200, green: 0.216, blue: 0.239)  // #33373D

    private var title: some View {
        Text(shown.title).font(DialPalette.font(30, weight: .regular)).lineLimit(1)
    }

    private var subtitle: some View {
        Text(shown.subtitle).font(DialPalette.font(16, weight: .regular))
            .foregroundColor(DialPalette.day.dim).lineLimit(1)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 14) { title; subtitle }
                VStack(alignment: .leading, spacing: 0) {
                    title.minimumScaleFactor(0.6)
                    subtitle.minimumScaleFactor(0.8)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            arrow("chevron.left", label: "Previous") { shown.move(-1) }
            arrow("chevron.right", label: "Next") { shown.move(1) }
            pill("Today", selected: false, action: shown.today)
                .opacity(shown.isCurrent ? 0.35 : 1)
                .disabled(shown.isCurrent)
            HStack(spacing: 6) {
                ForEach(Theme.dial.calendarModes, id: \.self) { mode in
                    pill(mode.title, selected: mode == shown.page.mode) { shown.select(mode) }
                }
            }
            .padding(.leading, 8)
        }
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(border, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func pill(_ title: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DialPalette.font(15, weight: .regular))
                // The words stay whole; the title gives way.
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .foregroundColor(selected ? DialPalette.day.background : DialPalette.day.dim)
                .background(selected ? DialPalette.day.ink : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.clear : border, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The hours every timeline on a page shares: 7 to 23, widened to fit the
/// page's events.
private func hours(_ shown: CalendarShown) -> ClosedRange<Int> {
    WeekLayout.make(shown.events, start: shown.page.anchor, now: shown.now, calendar: shown.calendar).hours
}

// MARK: - Agenda and Week

/// The next seven days as timelines; days without events are left out
/// except today.
private struct DialAgenda: View {
    let shown: CalendarShown

    var body: some View {
        let days = Agenda.shown(
            Agenda.days(shown.events, from: shown.page.anchor, count: 7, now: shown.now, calendar: shown.calendar),
            keeping: shown.calendar.startOfDay(for: shown.now)
        )
        if days.isEmpty {
            Text(CoverageText.empty(shown.coverage, free: String(localized: "Nothing planned these seven days", bundle: .app, locale: .app)))
                .font(DialPalette.font(28, weight: .regular)).foregroundColor(DialPalette.day.dim)
                .padding(.top, 40)
        } else {
            DialDayRows(shown: shown, days: days, hours: hours(shown), minimumRows: 4) { day in
                Text(shown.dayName(day))
            }
        }
    }
}

/// Every day of the week as a timeline.
private struct DialWeek: View {
    let shown: CalendarShown

    var body: some View {
        let days = Agenda.days(shown.events, from: shown.page.anchor, count: 7, now: shown.now, calendar: shown.calendar)
        DialDayRows(shown: shown, days: days, hours: hours(shown), minimumRows: 7) { day in
            Text(day.formatted(.appDateTime.weekday(.abbreviated)))
        }
    }
}

/// Days stacked as timelines on the same hours: the day's number and name on
/// the left with its all-day events, the hour numbers under the last row and
/// a line for now on today's.
private struct DialDayRows<Name: View>: View {
    let shown: CalendarShown
    let days: [AgendaDay]
    let hours: ClosedRange<Int>
    /// Rows are sized as if there were at least this many, so a short list
    /// doesn't stretch.
    let minimumRows: Int
    @ViewBuilder let name: (Date) -> Name

    private let labelWidth: CGFloat = 140
    private let hourLabels: CGFloat = 20

    var body: some View {
        GeometryReader { geometry in
            let rowHeight = (geometry.size.height - hourLabels) / CGFloat(max(days.count, minimumRows))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.day) { index, day in
                    let isToday = shown.calendar.isDate(day.day, inSameDayAs: shown.now)
                    let isLast = index == days.count - 1
                    HStack(alignment: .top, spacing: 14) {
                        label(day, isToday: isToday).frame(width: labelWidth, alignment: .leading).padding(.top, 6)
                        DialTimeline(
                            day: day, hours: hours, calendar: shown.calendar, now: isToday ? shown.now : nil,
                            height: rowHeight - 6 + (isLast ? hourLabels : 0), labels: isLast
                        )
                        .padding(.top, 6)
                    }
                    .frame(height: rowHeight + (isLast ? hourLabels : 0), alignment: .top)
                    .overlay(alignment: .bottom) {
                        if !isLast {
                            Rectangle().fill(DialPalette.day.track).frame(height: 1).padding(.leading, labelWidth + 14)
                        }
                    }
                }
            }
        }
        .padding(.top, 14)
    }

    private func label(_ day: AgendaDay, isToday: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(day.day.formatted(.appDateTime.day()))
                    .font(DialPalette.font(28, weight: isToday ? .regular : .light))
                    .foregroundColor(isToday ? DialPalette.day.now : DialPalette.day.ink)
                name(day.day)
                    .font(DialPalette.font(14, weight: .regular))
                    .foregroundColor(isToday ? DialPalette.day.ink : DialPalette.day.dim)
                    .lineLimit(1)
            }
            ForEach(day.allDay.prefix(2)) { event in
                Text(event.title).font(DialPalette.font(13, weight: .regular))
                    .foregroundColor(event.color.color).lineLimit(1)
                    .opacity(event.shade)
            }
            if day.allDay.count > 2 {
                Text("+ \(day.allDay.count - 2) more").font(DialPalette.font(12, weight: .regular))
                    .foregroundColor(DialPalette.day.dim)
            }
        }
    }
}

// MARK: - Month

/// Whole weeks; each day's number sits in a small ring with one coloured
/// segment per event. Today is a filled disc.
private struct DialMonth: View {
    let shown: CalendarShown

    var body: some View {
        let layout = MonthLayout.make(shown.events, month: shown.page.anchor, now: shown.now, calendar: shown.calendar)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(layout.weeks.first ?? [], id: \.day) { cell in
                    Text(cell.day.formatted(.appDateTime.weekday(.abbreviated)))
                        .font(DialPalette.font(13, weight: .regular)).foregroundColor(DialPalette.day.dim)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 10)
            GeometryReader { geometry in
                let rowHeight = geometry.size.height / CGFloat(max(layout.weeks.count, 1))
                VStack(spacing: 0) {
                    ForEach(Array(layout.weeks.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 0) {
                            ForEach(week) { cell in
                                DialMonthCell(cell: cell, size: min(rowHeight, geometry.size.width / 7))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(height: rowHeight)
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct DialMonthCell: View {
    let cell: MonthCell
    let size: CGFloat

    var body: some View {
        let radius = min(30, size / 2 - 8)
        let segments = DialLayout.segments(count: cell.events.count, gap: 0.06)
        ZStack {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                Circle()
                    .trim(from: segment.start, to: segment.end)
                    .stroke(cell.events[index].color.color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .opacity(cell.events[index].shade)
                    .rotationEffect(.degrees(-90))
                    .frame(width: radius * 2, height: radius * 2)
            }
            if cell.isToday {
                Circle().fill(DialPalette.day.ink).frame(width: radius * 1.45, height: radius * 1.45)
            }
            Text(cell.day.formatted(.appDateTime.day()))
                .font(DialPalette.font(20, weight: cell.isToday ? .semibold : .regular))
                .foregroundColor(cell.isToday ? DialPalette.day.background : DialPalette.day.ink)
        }
        .opacity(cell.inMonth ? 1 : 0.25)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(cell.day.formatted(.appDateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(Text(cell.events.map(\.title).joined(separator: ", ")))
    }
}

// MARK: - Legend

private struct DialLegend: View {
    let entries: [CalendarLegend.Entry]

    var body: some View {
        HStack(spacing: 18) {
            Spacer(minLength: 0)
            ForEach(entries, id: \.title) { entry in
                HStack(spacing: 6) {
                    Capsule().fill(entry.color.color).frame(width: 16, height: 8)
                    Text(entry.title).font(DialPalette.font(13, weight: .regular))
                        .foregroundColor(DialPalette.day.dim).lineLimit(1)
                }
            }
        }
        .frame(height: 24)
        .padding(.top, 4)
    }
}

#Preview("Dial Agenda") { DialCalendar(shown: CalendarSample.shown(.agenda)) }
#Preview("Dial Week") { DialCalendar(shown: CalendarSample.shown(.week)) }
#Preview("Dial Month") { DialCalendar(shown: CalendarSample.shown(.month)) }
