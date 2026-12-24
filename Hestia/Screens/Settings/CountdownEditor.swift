import HestiaKit
import SwiftUI

/// One countdown: title, date and an optional emoji.
struct CountdownEditor: View {
    private let panel: PanelSettingsModel
    private let isNew: Bool
    /// State too: a new one's ID must outlive this value, which is made again
    /// on every redraw.
    @State private var original: Countdown
    @State private var draft: Countdown

    init(panel: PanelSettingsModel, id: UUID?) {
        self.panel = panel
        let countdown = panel.settings.countdowns.first { $0.id == id } ?? Self.blank
        isNew = id == nil
        _original = State(initialValue: countdown)
        _draft = State(initialValue: countdown)
    }

    private var title: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SettingsForm(steps: 3) { step in
            Section {
                TextField("Title", text: $draft.title, prompt: Text("Holiday"))
                    .textInputAutocapitalization(.sentences)
                    .tappableField()
                if step > 1 {
                    DatePicker("Date", selection: date, displayedComponents: .date)
                }
                if step > 2 {
                    LabeledContent("Emoji") {
                        TextField("Emoji", text: emoji, prompt: Text("Type an emoji"))
                            .multilineTextAlignment(.trailing)
                            .tappableField()
                    }
                }
            }
            if step > 2, !isNew {
                SettingsRemoveButton(title: "Remove Countdown", question: Text("Remove \(original.title)?")) {
                    panel.settings.countdowns.removeAll { $0.id == original.id }
                }
            }
        }
        .settingsEditor(
            isNew ? Text("New Countdown") : Text(verbatim: original.title),
            isChanged: draft != original, canSave: !title.isEmpty
        ) {
            var saved = draft
            saved.title = title
            var list = panel.settings.countdowns
            if let index = list.firstIndex(where: { $0.id == saved.id }) {
                list[index] = saved
            } else {
                list.append(saved)
            }
            panel.settings.countdowns = Countdowns.validated(list)
            return true
        }
    }

    private var date: Binding<Date> {
        let calendar = Calendar.autoupdatingCurrent
        return Binding {
            draft.day.date(in: calendar) ?? .now
        } set: {
            draft.day = CountdownDay($0, calendar: calendar)
        }
    }

    private var emoji: Binding<String> {
        Binding { draft.emoji ?? "" } set: { draft.emoji = FamilyMember.Picture.typedEmoji($0) }
    }

    /// A new countdown: a month from today.
    private static var blank: Countdown {
        let calendar = Calendar.autoupdatingCurrent
        let date = calendar.date(byAdding: .month, value: 1, to: .now) ?? .now
        return Countdown(title: "", day: CountdownDay(date, calendar: calendar))
    }
}
