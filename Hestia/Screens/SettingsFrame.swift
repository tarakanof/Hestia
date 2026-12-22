import SwiftUI

// The pieces every Settings page is built from (#56): a page under a thick
// rule, sections with caps heads and cards of rows, and Frame's controls.
// A new setting is a row in a `SettingsSection`; a new area is a section of
// its own, listed in `SettingsSheet`.

/// A page of Settings: the title over a thick rule, then its sections.
struct SettingsPage<Trailing: View, Content: View>: View {
    let title: Text
    /// The first page has no way back, only its trailing Done.
    var isRoot = false
    /// For a page with a lot to lose: Cancel in place of Back, asking first.
    var cancel: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    static var width: CGFloat { 760 }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(spacing: 16) {
                    if let cancel {
                        Button("Cancel", action: cancel)
                            .buttonStyle(FrameButtonStyle(kind: .outline))
                    } else if !isRoot {
                        Button { dismiss() } label: {
                            Label("Back", systemImage: "chevron.left")
                        }
                        .buttonStyle(FrameButtonStyle(kind: .outline))
                    }
                    title
                        .font(Frame.serif(36))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    trailing
                }
                .frame(minHeight: 48)
                FrameRule(height: 5)
            }
            .frame(maxWidth: Self.width)
            .padding(.horizontal, 28)
            .padding(.top, 18)

            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    content
                }
                .frame(maxWidth: Self.width, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
        .tint(Frame.ink)
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension SettingsPage where Trailing == EmptyView {
    init(title: Text, isRoot: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title: title, isRoot: isRoot, trailing: { EmptyView() }, content: content)
    }
}

/// A caps head over a rule, a card of rows, and a note under it.
struct SettingsSection<Content: View>: View {
    var title: LocalizedStringKey?
    var footer: Text?
    /// For long lists: rows are made only as they scroll into view.
    var lazy = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .textCase(.uppercase)
                        .font(Frame.caps(15))
                        .tracking(1.1)
                        .accessibilityAddTraits(.isHeader)
                    FrameRule()
                }
            }
            card
            if let footer {
                footer
                    .font(Frame.serif(15))
                    .foregroundColor(Frame.ink.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var card: some View {
        Group {
            if lazy {
                LazyVStack(spacing: 0) { content }
            } else {
                VStack(spacing: 0) { content }
            }
        }
        .frame(maxWidth: .infinity)
        .background(Frame.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Frame.ink, lineWidth: 1.5))
    }
}

extension View {
    /// One row of a section's card, with a hairline under it.
    func settingsRow(background: Color = .clear) -> some View {
        self
            .font(Frame.text(17, weight: .semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(background)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Frame.ink.opacity(0.14)).frame(height: 1)
            }
    }

    /// A text field's box.
    func frameField() -> some View {
        self
            .textFieldStyle(.plain)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(Frame.paper, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Frame.ink, lineWidth: 1.5))
    }
}

/// A note or a problem inside a card.
struct SettingsNote: View {
    let text: Text
    var isProblem = false

    var body: some View {
        text
            .font(Frame.serif(17))
            .foregroundColor(isProblem ? Frame.alert : Frame.ink.opacity(0.65))
            .fixedSize(horizontal: false, vertical: true)
            .settingsRow()
    }
}

/// A spinner with what it waits for.
struct SettingsWait: View {
    var text: LocalizedStringKey?

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            if let text { Text(text).foregroundColor(Frame.ink.opacity(0.65)) }
        }
        .settingsRow()
    }
}

/// A label with its value on the right.
struct SettingsValueRow: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
            Spacer(minLength: 12)
            Text(value)
                .font(Frame.serif(18))
                .foregroundColor(Frame.ink.opacity(0.65))
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .settingsRow()
    }
}

/// A row that opens another page.
struct SettingsLink<Label: View, Destination: View>: View {
    var value: String?
    @ViewBuilder var destination: Destination
    @ViewBuilder var label: Label

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack(spacing: 12) {
                label
                Spacer(minLength: 12)
                if let value {
                    Text(value).font(Frame.number(24))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .heavy))
                    .accessibilityHidden(true)
            }
            .settingsRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension SettingsLink where Label == Text {
    init(_ title: LocalizedStringKey, value: String? = nil, @ViewBuilder destination: () -> Destination) {
        self.init(value: value, destination: destination) { Text(title) }
    }
}

/// Frame's button: an ink block, or a ruled one; red text for removing.
struct FrameButtonStyle: ButtonStyle {
    enum Kind { case filled, outline, destructive }
    var kind = Kind.filled

    func makeBody(configuration: Configuration) -> some View {
        FrameButtonBody(kind: kind, configuration: configuration)
    }

    private struct FrameButtonBody: View {
        let kind: Kind
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let filled = kind == .filled
            let edge = kind == .destructive ? Frame.alert : Frame.ink
            configuration.label
                .textCase(.uppercase)
                .font(Frame.caps(14))
                .tracking(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .foregroundColor(filled ? Frame.paper : edge)
                .background(filled ? Frame.ink : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(edge, lineWidth: 2))
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.6 : 1)
        }
    }
}

/// Frame's switch: an ink track when on, a ruled empty one when off.
struct FrameToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        FrameSwitch(configuration: configuration)
    }

    private struct FrameSwitch: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: 16) {
                    configuration.label
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 12)
                    Capsule()
                        .fill(configuration.isOn ? Frame.ink : Frame.fill)
                        .overlay(Capsule().stroke(Frame.ink, lineWidth: 2))
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                            Circle()
                                .fill(configuration.isOn ? Frame.paper : Frame.ink)
                                .frame(width: 22, height: 22)
                                .padding(.horizontal, 5)
                        }
                        .frame(width: 60, height: 32)
                        .animation(.easeOut(duration: 0.15), value: configuration.isOn)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.35)
            // VoiceOver hears a switch, not a button.
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        }
    }
}

/// A few choices side by side; the chosen one is an ink block.
struct SettingsSegments<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, LocalizedStringKey)]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let selected = value == selection
                Button {
                    selection = value
                } label: {
                    Text(title)
                        .font(Frame.text(15, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundColor(selected ? Frame.paper : Frame.ink)
                        .background(selected ? Frame.ink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Frame.ink, lineWidth: 2))
    }
}

/// A label with a ruled button that opens a menu of choices: `picker` is the
/// `Picker` listing them, `value` the name of the chosen one.
struct SettingsMenu<Choices: View>: View {
    let label: LocalizedStringKey
    let value: String
    @ViewBuilder var picker: Choices

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
            Spacer(minLength: 12)
            Menu {
                picker
            } label: {
                HStack(spacing: 8) {
                    Text(value).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .heavy))
                }
                .font(Frame.text(16, weight: .heavy))
                .padding(.horizontal, 14)
                .frame(minHeight: 42)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Frame.ink, lineWidth: 2))
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(value))
        }
        .settingsRow()
    }
}

/// A small square button with only a symbol, for moving and removing rows.
struct SettingsIconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .heavy))
                .frame(width: 44, height: 44)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Frame.ink, lineWidth: 1.5))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.25)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// Up and down for one row of an ordered list. `move` takes the arguments of
/// `Array.move(fromOffsets:toOffset:)`.
struct SettingsOrderButtons: View {
    let index: Int
    let count: Int
    let move: (IndexSet, Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            SettingsIconButton(symbol: "chevron.up", label: "Move up") {
                move([index], index - 1)
            }
            .disabled(index <= 0)
            SettingsIconButton(symbol: "chevron.down", label: "Move down") {
                // The offset is before the removal, so one past the next row.
                move([index], index + 2)
            }
            .disabled(index >= count - 1)
        }
    }
}
