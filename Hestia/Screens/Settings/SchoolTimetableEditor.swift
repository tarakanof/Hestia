import HestiaKit
import SwiftUI

/// One student's timetable: on or off, a week whose shift is known, and a grid
/// per shift. Save refuses one with a problem and says which.
struct SchoolTimetableEditor: View {
    /// What the lessons' rows show: one weekday's subjects, or the times, which
    /// are the same every day. Apart, because date pickers are the slowest
    /// control to build and times are set once (ADR 0009).
    enum Shown: Hashable {
        case weekday(Int)
        case times
    }

    /// Each choice puts other controls in every lesson's row.
    private struct Rows: Hashable {
        let shift: SchoolShift
        let shown: Shown
    }

    private let panel: PanelSettingsModel
    private let member: UUID
    private let original: SchoolTimetable
    private let isNew: Bool
    @State private var draft: SchoolTimetable
    @State private var shift = SchoolShift.first
    @State private var shown: Shown
    @State private var problem: String?
    @FocusState private var focused: UUID?

    init(
        panel: PanelSettingsModel, member: UUID, shown: Shown = .weekday(0),
        today: CountdownDay = CountdownDay(.now, calendar: .autoupdatingCurrent)
    ) {
        self.panel = panel
        self.member = member
        let saved = panel.settings.family.timetables[member]
        isNew = saved == nil
        original = saved ?? SchoolTimetable(referenceWeek: today)
        _draft = State(initialValue: original)
        _shown = State(initialValue: shown)
    }

    var body: some View {
        // The switch, the week, the two choices, then the lessons a few at a
        // time.
        SettingsForm(steps: 4 + draft[shift].count / rowsAStep, rebuilding: Rows(shift: shift, shown: shown), from: 3) { step in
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
            if step > 2 { lessons(built: (step - 3) * rowsAStep) }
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
            if let shown = first.shift { shift = shown }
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

    // MARK: The lessons

    private var showsTimes: Bool { shown == .times }
    /// A lesson's times are two date pickers, its subject one text field.
    private var rowsAStep: Int { showsTimes ? 1 : 3 }

    /// Every lesson has its row at once, so the page keeps its height; the
    /// controls come in the first `built` of them.
    private func lessons(built: Int) -> some View {
        Section {
            Picker("Shift", selection: $shift) {
                ForEach(SchoolShift.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
            }
            .pickerStyle(.segmented)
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
                        case .times: times(of: period)
                        case .weekday(let day): subject(of: period, on: day)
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
        } header: {
            Text("Lessons")
        } footer: {
            Text("Leave a lesson empty on the days it doesn't take place. Swipe left to remove it from every day.")
        }
    }

    @ViewBuilder private func times(of period: SchoolPeriod) -> some View {
        Spacer()
        DatePicker("Starts", selection: time(\.start, of: period).date, displayedComponents: .hourAndMinute)
            .labelsHidden()
        Text(verbatim: "–")
        DatePicker("Ends", selection: time(\.end, of: period).date, displayedComponents: .hourAndMinute)
            .labelsHidden()
    }

    @ViewBuilder private func subject(of period: SchoolPeriod, on day: Int) -> some View {
        Text(verbatim: "\(SchoolText.time(period.start))–\(SchoolText.time(period.end))")
            .monospacedDigit()
            .foregroundColor(.secondary)
        TextField("Subject", text: text(of: period, on: day), prompt: Text("No lesson"))
            .textInputAutocapitalization(.sentences)
            .autocorrectionDisabled()
            .focused($focused, equals: period.id)
            .submitLabel(.next)
            .onSubmit { focusLesson(after: period.id) }
            .tappableField()
            // A field per day: text still being typed stays on its own.
            .id("\(period.id)-\(day)")
    }

    private func focusLesson(after id: UUID) {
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

    private func time(_ part: WritableKeyPath<SchoolPeriod, TimeOfDay>, of period: SchoolPeriod) -> Binding<TimeOfDay> {
        let shift = shift
        return Binding {
            period[keyPath: part]
        } set: { new in
            update(period.id, in: shift) { $0[keyPath: part] = new }
        }
    }

    private func text(of period: SchoolPeriod, on day: Int) -> Binding<String> {
        let shift = shift
        return Binding {
            draft[shift].first { $0.id == period.id }?.subjects[day] ?? ""
        } set: { text in
            update(period.id, in: shift) {
                $0.subjects[day] = String(text.prefix(SchoolTimetable.maxSubjectLength))
            }
        }
    }
}
