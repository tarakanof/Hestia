import HestiaKit
import SwiftUI

// The few pieces the Settings pages share. Everything else is the system's
// own: `Form`, `Section`, `Toggle`, `Picker`, `Slider`, `DatePicker`,
// `LabeledContent`, `TextField` (ADR 0009).

/// A `Form` built a part a frame. The wall iPad needs 0.02-0.05 s for each of
/// the system's controls, so a page of them at once froze it for a quarter of a
/// second and more (#134). `content` gets the step, from 1 to `steps`: it shows
/// the first section at 1 and adds the others, or a few rows, at each next one.
struct SettingsForm<Content: View>: View {
    private struct Goal: Equatable {
        let steps: Int
        let rows: AnyHashable
    }

    private let goal: Goal
    private let from: Int
    private let content: (Int) -> Content
    @State private var built = (step: 1, rows: AnyHashable(0))

    /// When `rows` changes, the parts after step `from` are built again a part
    /// at a time: for a choice that puts other controls in the same rows.
    init(
        steps: Int, rebuilding rows: some Hashable = 0, from: Int = 1,
        @ViewBuilder content: @escaping (Int) -> Content
    ) {
        goal = Goal(steps: steps, rows: AnyHashable(rows))
        self.from = from
        self.content = content
        _built = State(initialValue: (1, AnyHashable(rows)))
    }

    private var step: Int { built.rows == goal.rows ? built.step : min(built.step, from) }

    var body: some View {
        Form { content(step) }
            .task(id: goal) {
                built = (step, goal.rows)
                while built.step < goal.steps {
                    await SettingsStep.next()
                    if Task.isCancelled { return }
                    built.step += 1
                }
            }
    }
}

enum SettingsStep {
    /// Enough for a frame to reach the screen before the next part.
    static let frame: UInt64 = 20_000_000

    static func next() async { try? await Task.sleep(nanoseconds: frame) }
}

extension View {
    /// The page of an item with fields of its own: nothing is kept until Save,
    /// and leaving changes behind asks first. `save` returns false when it was
    /// refused.
    func settingsEditor(
        _ title: Text, isChanged: Bool, canSave: Bool = true, save: @escaping () -> Bool
    ) -> some View {
        modifier(SettingsEditorBar(title: title, isChanged: isChanged, canSave: canSave, save: save))
    }
}

private struct SettingsEditorBar: ViewModifier {
    let title: Text
    let isChanged: Bool
    let canSave: Bool
    let save: () -> Bool
    @State private var asksToDiscard = false
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarBackButtonHidden()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if isChanged { asksToDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if save() { dismiss() } }
                        .disabled(!canSave)
                }
            }
            .alert("Discard the changes?", isPresented: $asksToDiscard) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Cancel", role: .cancel) {}
            }
    }
}

/// Removes the item an editor shows, asking first.
struct SettingsRemoveButton: View {
    let title: LocalizedStringKey
    let question: Text
    let remove: () -> Void
    @State private var asks = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button(title, role: .destructive) { asks = true }
            .alert(question, isPresented: $asks) {
                Button("Remove", role: .destructive) {
                    remove()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
    }
}

/// Something went wrong, said in a row.
struct SettingsProblem: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundColor(.red)
    }
}

/// A list Home Assistant is asked for, as far as it has come.
enum SettingsCatalog {
    case loading, failed
    case loaded([Item])

    struct Item: Identifiable {
        let id: String
        let name: String
    }

    init<Entity>(_ catalog: HACatalog<Entity>, item: (Entity) -> Item) {
        self = switch catalog {
        case .idle, .loading: .loading
        case .failed: .failed
        case .loaded(let all): .loaded(all.map(item))
        }
    }

    /// The names to show, with the ID where two are the same.
    static func labels(_ items: [Item]) -> [(id: String, label: String)] {
        let uses = Dictionary(items.map { ($0.name, 1) }, uniquingKeysWith: +)
        return items.map { ($0.id, uses[$0.name] == 1 ? $0.name : "\($0.name) (\($0.id))") }
    }
}

/// One of Home Assistant's entities, or none. One it no longer has stays
/// chosen until changed.
struct EntityPicker: View {
    let title: LocalizedStringKey
    var none: LocalizedStringKey = "None"
    @Binding var selection: String?
    let catalog: SettingsCatalog

    var body: some View {
        switch catalog {
        case .loading:
            LabeledContent { ProgressView() } label: { Text(title) }
        case .failed:
            LabeledContent { Text("Home Assistant can't be reached right now.") } label: { Text(title) }
        case .loaded(let items):
            Picker(title, selection: $selection) {
                Text(none).tag(String?.none)
                ForEach(SettingsCatalog.labels(items), id: \.id) { Text(verbatim: $0.label).tag(Optional($0.id)) }
                if let selection, !items.contains(where: { $0.id == selection }) {
                    Text(verbatim: selection).tag(Optional(selection))
                }
            }
        }
    }
}

/// A palette colour, or (where it is offered) the automatic one.
struct ColorPickerRow: View {
    let title: LocalizedStringKey
    @Binding var selection: Int?
    var offersAutomatic = false

    var body: some View {
        Picker(title, selection: $selection) {
            if offersAutomatic { Text("Automatic").tag(Int?.none) }
            ForEach(CalendarPalette.swatches.indices, id: \.self) { index in
                Label {
                    Text(verbatim: CalendarPalette.swatches[index].localizedName)
                } icon: {
                    Image(uiImage: CalendarPalette.dots[index])
                }
                .tag(Optional(index))
            }
        }
    }
}

extension CalendarPalette {
    /// A dot per colour. Menus draw a symbol in one colour, but an original
    /// image as it is.
    static let dots: [UIImage] = swatches.map { swatch in
        UIImage(systemName: "circle.fill")!
            .withTintColor(UIColor(swatch.color.color), renderingMode: .alwaysOriginal)
    }
}

extension CalendarPalette.Swatch {
    /// The colour's name; HestiaKit keeps it in English.
    var localizedName: String {
        switch name {
        case "Blue": String(localized: "Blue", bundle: .app, locale: .app)
        case "Pink": String(localized: "Pink", bundle: .app, locale: .app)
        case "Green": String(localized: "Green", bundle: .app, locale: .app)
        case "Violet": String(localized: "Violet", bundle: .app, locale: .app)
        case "Orange": String(localized: "Orange", bundle: .app, locale: .app)
        case "Teal": String(localized: "Teal", bundle: .app, locale: .app)
        case "Brown": String(localized: "Brown", bundle: .app, locale: .app)
        case "Slate": String(localized: "Slate", bundle: .app, locale: .app)
        default: name
        }
    }
}

/// A time of day as today's date at that time, for a `DatePicker`.
extension Binding where Value == TimeOfDay {
    var date: Binding<Date> {
        Binding<Date> {
            SchoolText.date(wrappedValue)
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            wrappedValue = TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
        }
    }
}

extension View {
    /// A text field that a tap anywhere in its row's height starts. On its own
    /// only the line of text does, which is easy to miss on a wall.
    func tappableField() -> some View { modifier(TappableField()) }
}

extension View {
    /// Reorder, at the top of a page whose rows can be moved. Holding a row and
    /// dragging it works too, but nothing on the screen says so.
    func reorderButton(shown: Bool) -> some View { modifier(ReorderButton(shown: shown)) }
}

private struct ReorderButton: ViewModifier {
    let shown: Bool
    @State private var editMode = EditMode.inactive

    func body(content: Content) -> some View {
        content
            .environment(\.editMode, $editMode)
            .toolbar {
                if shown || editMode.isEditing {
                    Button(editMode.isEditing ? "Done" : "Reorder") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                }
            }
    }
}

private struct TappableField: ViewModifier {
    /// What a form keeps above and below a row's content.
    private static let rowPadding: CGFloat = 11
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            // Behind the field: a touch on the text itself stays UIKit's.
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { isFocused = true }
                    .padding(.vertical, -Self.rowPadding)
            )
    }
}
