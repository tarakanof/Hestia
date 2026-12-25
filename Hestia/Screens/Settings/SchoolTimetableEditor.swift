import HestiaKit
import SwiftUI

/// One student's timetable: on or off, a week whose shift is known, a grid per
/// shift, and the holidays. Save refuses one with a problem and says which.
struct SchoolTimetableEditor: View {
    /// What the lessons' rows show: one weekday's subjects, or the times, which
    /// are the same every day. Apart, because date pickers are the slowest
    /// control to build and times are set once (ADR 0009).
    enum Shown: Hashable {
        case weekday(Int)
        case times
    }

    /// What the page lists: a shift's lessons or the holidays. One at a time,
    /// because a holiday has two date pickers.
    enum Listed: Hashable {
        case lessons(SchoolShift)
        case holidays
    }

    /// Each choice puts other controls in every row.
    private struct Rows: Hashable {
        let listed: Listed
        let shown: Shown
    }

    private let panel: PanelSettingsModel
    private let member: UUID
    private let original: SchoolTimetable
    private let isNew: Bool
    private let today: CountdownDay
    @State private var draft: SchoolTimetable
    @State private var listed: Listed
    @State private var shown: Shown
    @State private var problem: String?
    @FocusState private var focused: UUID?

    init(
        panel: PanelSettingsModel, member: UUID, listed: Listed = .lessons(.first), shown: Shown = .weekday(0),
        today: CountdownDay = CountdownDay(.now, calendar: .autoupdatingCurrent)
    ) {
        self.panel = panel
        self.member = member
        self.today = today
        let saved = panel.settings.family.timetables[member]
        isNew = saved == nil
        original = saved ?? SchoolTimetable(referenceWeek: today)
        _draft = State(initialValue: original)
        _listed = State(initialValue: listed)
        _shown = State(initialValue: shown)
    }

    var body: some View {
        // The switch, the week, the choices, then the rows a few at a time.
        SettingsForm(steps: 4 + rowCount / rowsAStep, rebuilding: Rows(listed: listed, shown: shown), from: 3) { step in
            Section {
                Toggle("Use This Timetable", isOn: $draft.isOn)
                if step > 1 {
                    DatePicker("Known Week", selection: knownDay, displayedComponents: .date)
                    Picker("Its Shift", selection: $draft.referenceShift) {
                        ForEach(SchoolShift.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
                    }
                }
            } footer: {
                // What the choice gives, so it can be checked: the weeks alternate.
                VStack(alignment: .leading, spacing: 4) {
                    ForEach([0, 7], id: \.self) { days in
                        let week = draft.referenceWeek.adding(days: days)
                        Text(verbatim: "\(SchoolText.dates(of: week)): \(draft.shift(on: week).title)")
                    }
                }
            }
            if step > 2 { list(built: (step - 3) * rowsAStep) }
            if step > 2, !isNew {
                SettingsRemoveButton(title: "Remove Timetable", question: Text("Remove this timetable?")) {
                    panel.setTimetable(nil, for: member)
                }
            }
        }
        .settingsEditor(Text("School Timetable"), isChanged: draft != original, save: save)
        .alert("Not Saved", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func save() -> Bool {
        if let first = draft.problems.first {
            if let shown = first.shift { listed = .lessons(shown) }
            problem = first.message
            return false
        }
        guard panel.setTimetable(draft, for: member) else {
            problem = SchoolTimetable.Problem.damaged.message
            return false
        }
        return true
    }

    /// Any day of a week chooses that week.
    private var knownDay: Binding<Date> {
        Binding {
            SchoolText.date(draft.referenceWeek)
        } set: {
            draft.moveReference(to: CountdownDay($0, calendar: .autoupdatingCurrent))
        }
    }

    // MARK: The list

    private var rowCount: Int {
        switch listed {
        case .lessons(let shift): draft[shift].count
        case .holidays: draft.holidays.count
        }
    }

    /// A lesson's times and a holiday's days are two date pickers, a lesson's
    /// subject one text field.
    private var rowsAStep: Int { shown == .times || listed == .holidays ? 1 : 3 }

    /// Every row is there at once, so the page keeps its height; the controls
    /// come in the first `built` of them.
    private func list(built: Int) -> some View {
        Section {
            Picker("Lessons", selection: $listed) {
                ForEach(SchoolShift.allCases, id: \.self) { Text(verbatim: $0.title).tag(Listed.lessons($0)) }
                Text("Holidays").tag(Listed.holidays)
            }
            .pickerStyle(.segmented)
            switch listed {
            case .lessons(let shift): lessons(of: shift, built: built)
            case .holidays: holidays(built: built)
            }
        } header: {
            Text("Lessons and Holidays")
        } footer: {
            if listed == .holidays {
                Text("No lessons from the first day to the last. Swipe left to remove.")
            } else {
                Text("Leave a lesson empty on the days it doesn't take place. Swipe left to remove it from every day.")
            }
        }
    }

    @ViewBuilder private func holidays(built: Int) -> some View {
        ForEach(Array(draft.holidays.enumerated()), id: \.element.id) { index, holiday in
            HStack(spacing: 14) {
                if index < built {
                    TextField("Holiday Name", text: holidayBinding(holiday, \.name), prompt: Text("Holidays"))
                        .autocorrectionDisabled()
                        .tappableField()
                    DatePicker("First Day", selection: holidayBinding(holiday, \.first).noon, displayedComponents: .date)
                        .labelsHidden()
                    Text(verbatim: "–")
                    DatePicker("Last Day", selection: holidayBinding(holiday, \.last).noon, displayedComponents: .date)
                        .labelsHidden()
                } else {
                    Text(verbatim: holiday.title).foregroundColor(.secondary)
                }
            }
            // Else the line starts at the row's dash.
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
        .onDelete { draft.holidays.remove(atOffsets: $0) }
        if draft.holidays.count < SchoolTimetable.maxHolidays {
            Button("Add Holidays") { draft.addHoliday(on: today) }
        }
    }

    /// By ID, as `update` for lessons.
    private func holidayBinding<Value>(
        _ holiday: SchoolHoliday, _ part: WritableKeyPath<SchoolHoliday, Value>
    ) -> Binding<Value> {
        Binding {
            (draft.holidays.first { $0.id == holiday.id } ?? holiday)[keyPath: part]
        } set: { new in
            guard let index = draft.holidays.firstIndex(where: { $0.id == holiday.id }) else { return }
            draft.holidays[index][keyPath: part] = new
        }
    }

    @ViewBuilder private func lessons(of shift: SchoolShift, built: Int) -> some View {
        Picker("Day", selection: $shown) {
            ForEach(0..<SchoolTimetable.weekdays, id: \.self) {
                Text(verbatim: SchoolText.shortWeekday($0)).tag(Shown.weekday($0))
            }
            Text("Times").tag(Shown.times)
        }
        .pickerStyle(.segmented)
        ForEach(Array(draft[shift].enumerated()), id: \.element.id) { index, period in
            HStack(spacing: 14) {
                Text(verbatim: "\(index + 1)").monospacedDigit().foregroundColor(.secondary)
                if index < built {
                    switch shown {
                    case .times: times(of: period, in: shift)
                    case .weekday(let day): subject(of: period, on: day, in: shift)
                    }
                }
            }
        }
        .onDelete { offsets in
            focused = nil
            draft[shift].remove(atOffsets: offsets)
        }
        if draft[shift].count < SchoolTimetable.maxLessons {
            Button("Add Lesson") { draft.addLesson(to: shift) }
        }
    }

    @ViewBuilder private func times(of period: SchoolPeriod, in shift: SchoolShift) -> some View {
        Spacer()
        DatePicker("Starts", selection: time(\.start, of: period, in: shift).date, displayedComponents: .hourAndMinute)
            .labelsHidden()
        Text(verbatim: "–")
        DatePicker("Ends", selection: time(\.end, of: period, in: shift).date, displayedComponents: .hourAndMinute)
            .labelsHidden()
    }

    @ViewBuilder private func subject(of period: SchoolPeriod, on day: Int, in shift: SchoolShift) -> some View {
        Text(verbatim: "\(SchoolText.time(period.start))–\(SchoolText.time(period.end))")
            .monospacedDigit()
            .foregroundColor(.secondary)
        // Shows whether the name was understood.
        let subject = text(of: period, on: day, in: shift).wrappedValue
        Image(systemName: SchoolText.symbol(of: subject))
            .foregroundColor(.accentColor)
            .frame(width: 28)
            .opacity(subject.isEmpty ? 0 : 1)
        TextField("Subject", text: text(of: period, on: day, in: shift), prompt: Text("No lesson"))
            .textInputAutocapitalization(.sentences)
            .autocorrectionDisabled()
            .focused($focused, equals: period.id)
            .submitLabel(.next)
            .onSubmit { focusLesson(after: period.id, in: shift) }
            .tappableField()
            // A field per day: text still being typed stays on its own.
            .id("\(period.id)-\(day)")
    }

    private func focusLesson(after id: UUID, in shift: SchoolShift) {
        let ids = draft[shift].map(\.id)
        guard let index = ids.firstIndex(of: id), index + 1 < ids.count else { return }
        // Return ends editing after this handler, so focus on the next turn.
        DispatchQueue.main.async { focused = ids[index + 1] }
    }

    /// Bindings go by the lesson's ID: a removed row's field may still read or
    /// write once more.
    private func update(_ id: UUID, in shift: SchoolShift, _ change: (inout SchoolPeriod) -> Void) {
        guard let index = draft[shift].firstIndex(where: { $0.id == id }) else { return }
        change(&draft[shift][index])
    }

    private func time(
        _ part: WritableKeyPath<SchoolPeriod, TimeOfDay>, of period: SchoolPeriod, in shift: SchoolShift
    ) -> Binding<TimeOfDay> {
        Binding {
            period[keyPath: part]
        } set: { new in
            update(period.id, in: shift) { $0[keyPath: part] = new }
        }
    }

    private func text(of period: SchoolPeriod, on day: Int, in shift: SchoolShift) -> Binding<String> {
        Binding {
            draft[shift].first { $0.id == period.id }?.subjects[day] ?? ""
        } set: { text in
            update(period.id, in: shift) {
                $0.subjects[day] = String(text.prefix(SchoolTimetable.maxSubjectLength))
            }
        }
    }
}

private extension Binding where Value == CountdownDay {
    /// The day at noon, for a `DatePicker`.
    var noon: Binding<Date> {
        Binding<Date> {
            SchoolText.date(wrappedValue)
        } set: {
            wrappedValue = CountdownDay($0, calendar: .autoupdatingCurrent)
        }
    }
}
