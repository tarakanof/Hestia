import HestiaKit
import SwiftUI

/// Settings › Countdowns: the row that opens the list.
struct CountdownsSection: View {
    @ObservedObject var panel: PanelSettingsModel
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsSection(footer: Text("Home shows the nearest countdown still to come; a tap shows the next one.")) {
            SettingsLink("Countdowns", value: "\(panel.settings.countdowns.count)") {
                CountdownsSettings(panel: panel, onActivity: onActivity)
            }
        }
    }
}

/// The countdowns, nearest first, and a way to add one.
struct CountdownsSettings: View {
    @ObservedObject var panel: PanelSettingsModel
    var onActivity: () -> Void = {}

    private var countdowns: [Countdown] { panel.settings.countdowns }

    var body: some View {
        SettingsPage(title: Text("Countdowns")) {
            SettingsSection(
                title: "Countdowns",
                footer: Text("Up to \(Countdown.maxCount). A countdown hides by itself the day after its date.")
            ) {
                if countdowns.isEmpty {
                    SettingsNote(text: Text("No countdowns yet."))
                }
                ForEach(sorted) { countdown in
                    NavigationLink {
                        editor(for: countdown, isNew: false)
                    } label: {
                        HStack(spacing: 12) {
                            Text(verbatim: [countdown.emoji, countdown.title].compactMap { $0 }.joined(separator: " "))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(countdown.day.date(in: .autoupdatingCurrent) ?? .now, format: .appDateTime.day().month().year())
                                .font(Frame.serif(16))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 15, weight: .heavy))
                                .accessibilityHidden(true)
                        }
                        .settingsRow()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if countdowns.count < Countdown.maxCount {
                    SettingsLink {
                        editor(for: Self.blank, isNew: true)
                    } label: {
                        Label("Add Countdown", systemImage: "plus")
                    }
                }
            }
        }
    }

    /// By date, so the list reads like the card: the nearest first.
    private var sorted: [Countdown] {
        countdowns.enumerated()
            .sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
            .map(\.element)
    }

    private func editor(for countdown: Countdown, isNew: Bool) -> some View {
        CountdownEditor(
            countdown: countdown, isNew: isNew, onActivity: onActivity,
            save: { saved in
                var list = panel.settings.countdowns
                if let index = list.firstIndex(where: { $0.id == saved.id }) {
                    list[index] = saved
                } else {
                    list.append(saved)
                }
                panel.settings.countdowns = Countdowns.validated(list)
            },
            remove: isNew ? nil : {
                panel.settings.countdowns = countdowns.filter { $0.id != countdown.id }
            }
        )
    }

    /// A new countdown: a month from today.
    private static var blank: Countdown {
        let calendar = Calendar.autoupdatingCurrent
        let date = calendar.date(byAdding: .month, value: 1, to: .now) ?? .now
        return Countdown(title: "", day: CountdownDay(date, calendar: calendar))
    }
}

/// One countdown: title, date and an optional emoji. Nothing is kept until Save.
struct CountdownEditor: View {
    let isNew: Bool
    var onActivity: () -> Void = {}
    let save: (Countdown) -> Void
    let remove: (() -> Void)?
    @State private var draft: Countdown
    @State private var emoji: String
    @State private var confirmsRemove = false
    @Environment(\.dismiss) private var dismiss

    init(
        countdown: Countdown, isNew: Bool, onActivity: @escaping () -> Void,
        save: @escaping (Countdown) -> Void, remove: (() -> Void)?
    ) {
        self.isNew = isNew
        self.onActivity = onActivity
        self.save = save
        self.remove = remove
        _draft = State(initialValue: countdown)
        _emoji = State(initialValue: countdown.emoji ?? "")
    }

    private var trimmedTitle: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var date: Binding<Date> {
        let calendar = Calendar.autoupdatingCurrent
        return Binding(
            get: { draft.day.date(in: calendar) ?? .now },
            set: { draft.day = CountdownDay($0, calendar: calendar) }
        )
    }

    var body: some View {
        SettingsPage(title: isNew ? Text("New Countdown") : Text(trimmedTitle)) {
            Button("Save") {
                draft.title = trimmedTitle
                save(draft)
                dismiss()
            }
            .buttonStyle(FrameButtonStyle())
            .disabled(trimmedTitle.isEmpty)
        } content: {
            SettingsSection(title: "Title") {
                TextField("Title", text: $draft.title, prompt: Text("Holiday"))
                    .font(Frame.serif(22))
                    .textInputAutocapitalization(.sentences)
                    .onChange(of: draft.title) { _ in onActivity() }
                    .frameField()
                    .settingsRow()
            }
            SettingsSection(title: "Date") {
                DatePicker("Date", selection: date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .onChange(of: draft.day) { _ in onActivity() }
                    .settingsRow()
            }
            SettingsSection(title: "Emoji", footer: Text("Optional. Shown before the title.")) {
                TextField("Emoji", text: $emoji, prompt: Text("Type an emoji"))
                    .onChange(of: emoji) { text in
                        onActivity()
                        draft.emoji = text.first.map(String.init)
                    }
                    .frameField()
                    .settingsRow()
            }
            if let remove {
                Button("Remove Countdown") { confirmsRemove = true }
                    .buttonStyle(FrameButtonStyle(kind: .destructive))
                    .confirmationDialog("Remove \(trimmedTitle)?", isPresented: $confirmsRemove, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) {
                            remove()
                            dismiss()
                        }
                    }
            }
        }
    }
}
