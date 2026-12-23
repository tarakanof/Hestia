import HestiaKit
import SwiftUI

/// Settings › Family › a member: the row that opens their school timetable
/// (#108). It is saved by itself, by the member's ID, not with the member.
struct SchoolSection: View {
    let member: FamilyMember
    /// Not in the family yet, so there is nobody to keep a timetable for.
    let isNew: Bool
    @ObservedObject var panel: PanelSettingsModel
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsSection(
            title: "School",
            footer: Text("For a school with two shifts that alternate week by week.")
        ) {
            if isNew {
                SettingsNote(text: Text("Save the member first, then open them again to add a timetable."))
            } else {
                SettingsLink("School Timetable", value: value) {
                    SchoolTimetableEditor(
                        timetable: saved, today: today, onActivity: onActivity,
                        save: { panel.setTimetable($0, for: member.id) },
                        remove: saved == nil ? nil : { panel.setTimetable(nil, for: member.id) }
                    )
                }
            }
        }
    }

    private var saved: SchoolTimetable? { panel.settings.family.timetables[member.id] }
    private var today: CountdownDay { CountdownDay(.now, calendar: .autoupdatingCurrent) }

    private var value: String {
        panel.settings.family.activeTimetable(of: member.id) == nil
            ? String(localized: "Off", bundle: .app, locale: .app)
            : String(localized: "On", bundle: .app, locale: .app)
    }
}

/// One student's timetable: on or off, a week whose shift is known, what that
/// gives for two weeks, and a grid per shift. Nothing is kept until Save, and
/// Save refuses one with a problem.
struct SchoolTimetableEditor: View {
    let today: CountdownDay
    var onActivity: () -> Void = {}
    /// False when it was refused.
    let save: (SchoolTimetable) -> Bool
    let remove: (() -> Void)?
    private let original: SchoolTimetable
    @State private var draft: SchoolTimetable
    @State private var shift: SchoolShift
    @State private var weekday = 0
    @State private var problem: String?
    @State private var confirmsCancel = false
    @State private var confirmsRemove = false
    @State private var lessonToRemove: UUID?
    @FocusState private var focused: UUID?
    @Environment(\.dismiss) private var dismiss

    init(
        timetable: SchoolTimetable?, today: CountdownDay, onActivity: @escaping () -> Void = {},
        save: @escaping (SchoolTimetable) -> Bool, remove: (() -> Void)?
    ) {
        self.today = today
        self.onActivity = onActivity
        self.save = save
        self.remove = remove
        original = timetable ?? SchoolTimetable(referenceWeek: today)
        _draft = State(initialValue: original)
        _shift = State(initialValue: .first)
    }

    var body: some View {
        SettingsPage(title: Text("School Timetable"), cancel: cancel) {
            Button("Save", action: trySaving)
                .buttonStyle(FrameButtonStyle())
        } content: {
            SettingsSection(footer: Text("Turned off, the timetable is kept but not used.")) {
                Toggle("Use This Timetable", isOn: $draft.isOn)
                    .toggleStyle(FrameToggleStyle())
                    .settingsRow()
            }
            knownWeek
            preview
            lessons
            if remove != nil {
                Button("Remove Timetable") { confirmsRemove = true }
                    .buttonStyle(FrameButtonStyle(kind: .destructive))
                    .confirmationDialog("Remove this timetable?", isPresented: $confirmsRemove, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) {
                            remove?()
                            dismiss()
                        }
                    }
            }
        }
        .onChange(of: draft) { _ in onActivity() }
        .alert("Not Saved", isPresented: isPresented($problem)) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
        .confirmationDialog("Discard the changes?", isPresented: $confirmsCancel, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { dismiss() }
        }
    }

    private func isPresented<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    private func cancel() {
        if draft == original { dismiss() } else { confirmsCancel = true }
    }

    private func trySaving() {
        if let first = draft.problems.first {
            if let shown = first.shift { shift = shown }
            problem = first.message
        } else if save(draft) {
            dismiss()
        } else {
            problem = SchoolTimetable.Problem.damaged.message
        }
    }

    // MARK: The known week

    private var knownWeek: some View {
        SettingsSection(
            title: "Known Week",
            footer: Text("Choose a week and its shift; the weeks before and after it alternate. If the school changes the order, correct it here.")
        ) {
            HStack(spacing: 8) {
                Text(SchoolText.dates(of: draft.referenceWeek))
                    .font(Frame.serif(20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Button("This Week") { draft.moveReference(to: today) }
                    .buttonStyle(FrameButtonStyle(kind: .outline))
                    .disabled(draft.referenceWeek == today.monday)
                SettingsIconButton(symbol: "chevron.left", label: "Previous week") {
                    draft.moveReference(to: draft.referenceWeek.adding(days: -7))
                }
                SettingsIconButton(symbol: "chevron.right", label: "Next week") {
                    draft.moveReference(to: draft.referenceWeek.adding(days: 7))
                }
            }
            .settingsRow()
            SettingsSegments(selection: $draft.referenceShift, options: Self.shifts)
                .settingsRow()
        }
    }

    private static let shifts: [(SchoolShift, LocalizedStringKey)] = [(.first, "First shift"), (.second, "Second shift")]

    // MARK: The preview

    private var preview: some View {
        SettingsSection(
            title: "Preview",
            footer: Text("Weekends have no lessons. School holidays aren't taken into account.")
        ) {
            ForEach([0, 7], id: \.self) { days in
                SchoolWeekPreview(week: draft.week(containing: draft.referenceWeek.adding(days: days)))
            }
        }
    }

    // MARK: The lessons

    private var lessons: some View {
        SettingsSection(
            title: "Lessons",
            footer: Text("Each shift has its own times, the same on every day. Leave a lesson empty on the days it doesn't take place.")
        ) {
            SettingsSegments(selection: $shift, options: Self.shifts)
                .settingsRow()
            SettingsSegments(selection: $weekday, options: weekdays)
                .settingsRow()
            if draft[shift].isEmpty {
                SettingsNote(text: Text("No lessons yet."))
            }
            ForEach(Array(draft[shift].enumerated()), id: \.element.id) { index, period in
                lesson(period, number: index + 1)
            }
            if draft[shift].count < SchoolTimetable.maxLessons {
                Button {
                    draft.addLesson(to: shift)
                } label: {
                    Label("Add Lesson", systemImage: "plus")
                        .settingsRow()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .confirmationDialog(
            "Remove this lesson from every day of the shift?", isPresented: isPresented($lessonToRemove),
            titleVisibility: .visible, presenting: lessonToRemove
        ) { id in
            Button("Remove", role: .destructive) { removeLesson(id) }
        }
    }

    private var weekdays: [(Int, LocalizedStringKey)] {
        (0..<SchoolTimetable.weekdays).map { ($0, LocalizedStringKey(SchoolText.weekday($0))) }
    }

    private func lesson(_ period: SchoolPeriod, number: Int) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: "\(number)")
                .font(Frame.number(24))
                .frame(width: 26, alignment: .leading)
                .accessibilityHidden(true)
            DatePicker("Lesson \(number) starts", selection: time(\.start, of: period), displayedComponents: .hourAndMinute)
                .labelsHidden()
            Text(verbatim: "–").accessibilityHidden(true)
            DatePicker("Lesson \(number) ends", selection: time(\.end, of: period), displayedComponents: .hourAndMinute)
                .labelsHidden()
            TextField("Lesson \(number)", text: subject(of: period), prompt: Text("No lesson"))
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .focused($focused, equals: period.id)
                .submitLabel(.next)
                .onSubmit { focusLesson(after: period.id) }
                .frameField()
                // A field per day: text still being typed stays on its own.
                .id("\(period.id)-\(weekday)")
            SettingsIconButton(symbol: "minus", label: "Remove lesson \(number)") {
                if period.hasSubject { lessonToRemove = period.id } else { removeLesson(period.id) }
            }
        }
        .settingsRow()
    }

    private func focusLesson(after id: UUID) {
        let ids = draft[shift].map(\.id)
        guard let index = ids.firstIndex(of: id), index + 1 < ids.count else { return }
        // Return ends editing after this handler, as in `PinEntry`.
        DispatchQueue.main.async { focused = ids[index + 1] }
    }

    private func removeLesson(_ id: UUID) {
        focused = nil
        draft[shift].removeAll { $0.id == id }
    }

    /// Bindings go by the lesson's ID: a removed row's field may still read or
    /// write once more.
    private func update(_ id: UUID, in shift: SchoolShift, _ change: (inout SchoolPeriod) -> Void) {
        guard let index = draft[shift].firstIndex(where: { $0.id == id }) else { return }
        change(&draft[shift][index])
    }

    private func time(_ part: WritableKeyPath<SchoolPeriod, TimeOfDay>, of period: SchoolPeriod) -> Binding<Date> {
        let shift = shift
        return Binding {
            SchoolText.date(period[keyPath: part])
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            update(period.id, in: shift) {
                $0[keyPath: part] = TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
            }
        }
    }

    private func subject(of period: SchoolPeriod) -> Binding<String> {
        let shift = shift, weekday = weekday
        return Binding {
            draft[shift].first { $0.id == period.id }?.subjects[weekday] ?? ""
        } set: { text in
            update(period.id, in: shift) {
                $0.subjects[weekday] = String(text.prefix(SchoolTimetable.maxSubjectLength))
            }
        }
    }
}

/// A dated week in the preview: its dates and shift, then each day's times and
/// subjects in order.
private struct SchoolWeekPreview: View {
    let week: SchoolWeek

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(SchoolText.dates(of: week.monday)).font(Frame.serif(20))
                Spacer(minLength: 12)
                Text(week.shift.title).font(Frame.text(17, weight: .heavy))
            }
            .accessibilityElement(children: .combine)
            ForEach(week.days, id: \.day) { day in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(SchoolText.date(day.day).formatted(.appDateTime.weekday(.abbreviated).day()))
                        .frame(width: 74, alignment: .leading)
                    if let start = day.start, let end = day.end {
                        Text(verbatim: "\(SchoolText.time(start))–\(SchoolText.time(end))")
                            .monospacedDigit()
                            .frame(width: 160, alignment: .leading)
                        Text(verbatim: day.lessons.map(\.subject).joined(separator: ", "))
                            .font(Frame.serif(16))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("No lessons")
                            .font(Frame.serif(16))
                            .foregroundColor(Frame.ink.opacity(0.65))
                    }
                }
                .font(Frame.text(15, weight: .semibold))
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 6)
        .settingsRow()
    }
}

/// Dates and times of a timetable as text.
enum SchoolText {
    /// Marks lessons apart from appointments.
    static let symbol = "book.fill"

    /// Monday to Friday, with the year (two across New Year).
    static func dates(of monday: CountdownDay) -> String {
        let friday = monday.adding(days: SchoolTimetable.weekdays - 1)
        return (date(monday)..<date(friday)).formatted(
            Date.IntervalFormatStyle(locale: .app).day().month(.abbreviated).year()
        )
    }

    /// 0 for Monday.
    static func weekday(_ index: Int) -> String {
        let name = date(CountdownDay(year: 2024, month: 1, day: 1 + index)).formatted(.appDateTime.weekday(.wide))
        // Russian writes them small; these are titles.
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Monday, September 14": a day in full, for a card.
    static func heading(_ day: CountdownDay) -> String {
        let text = date(day).formatted(.appDateTime.weekday(.wide).day().month(.wide))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Mon 14", over a column of the week.
    static func column(_ day: CountdownDay) -> String {
        let text = date(day).formatted(.appDateTime.weekday(.abbreviated).day())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func range(_ lesson: SchoolLesson) -> String { "\(time(lesson.start))–\(time(lesson.end))" }

    static func time(_ time: TimeOfDay) -> String {
        ClockText.time(date(time), locale: .app, timeZone: Calendar.current.timeZone)
    }

    /// Noon of the day here.
    static func date(_ day: CountdownDay) -> Date {
        day.date(in: .autoupdatingCurrent) ?? .now
    }

    /// The time on a day no clock change touches, so every time exists.
    static func date(_ time: TimeOfDay) -> Date {
        let day = Date(timeIntervalSinceReferenceDate: 0)
        return Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
    }
}

extension SchoolShift {
    var title: String {
        switch self {
        case .first: String(localized: "First shift", bundle: .app, locale: .app)
        case .second: String(localized: "Second shift", bundle: .app, locale: .app)
        }
    }
}

extension SchoolTimetable.Problem {
    /// The shift to show; nil when no lesson is to blame.
    var shift: SchoolShift? {
        switch self {
        case .noSubject(let shift, _), .endsTooEarly(let shift, _), .startsTooEarly(let shift, _): shift
        case .damaged: nil
        }
    }

    var message: String {
        switch self {
        case .noSubject(let shift, let lesson):
            String(localized: "\(shift.title): lesson \(lesson) has no subject on any day. Type one or remove the lesson.", bundle: .app, locale: .app)
        case .endsTooEarly(let shift, let lesson):
            String(localized: "\(shift.title): lesson \(lesson) must end after it starts.", bundle: .app, locale: .app)
        case .startsTooEarly(let shift, let lesson):
            String(localized: "\(shift.title): lesson \(lesson) can't start before lesson \(lesson - 1) ends.", bundle: .app, locale: .app)
        case .damaged:
            String(localized: "This timetable has a time or a date that doesn't exist.", bundle: .app, locale: .app)
        }
    }
}
