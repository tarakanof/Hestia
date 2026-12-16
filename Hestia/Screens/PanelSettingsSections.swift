import HestiaKit
import SwiftUI

/// Settings › Brightness, Night hours and Timeouts (#8). Every change applies
/// at once; a brightness slider lights the screen at its level while dragged.
struct PanelDisplaySections: View {
    @ObservedObject var panel: PanelSettingsModel

    var body: some View {
        SettingsSection(title: "Brightness", footer: Text("The screen shows a level while you drag its slider.")) {
            ForEach(Self.brightnessStates, id: \.self) { state in
                BrightnessRow(state: state, panel: panel)
            }
        }

        SettingsSection(
            title: "Night hours",
            footer: Text("At night the clock is very dim and only a touch wakes the panel. The same start and end time turns Night off.")
        ) {
            DatePicker("Starts", selection: time(\.start), displayedComponents: .hourAndMinute)
                .settingsRow()
            DatePicker("Ends", selection: time(\.end), displayedComponents: .hourAndMinute)
                .settingsRow()
        }

        SettingsSection(
            title: "Timeouts",
            footer: Text("Active lasts this long after the last touch. Glance lasts this long after nobody is seen.")
        ) {
            TimeoutPicker(title: "Active", value: $panel.settings.activeTimeout)
            TimeoutPicker(title: "Glance", value: $panel.settings.glanceTimeout)
        }
    }

    static let brightnessStates: [DisplayState] = [.active, .glance, .ambient, .night]

    /// A night-hours time as today's date at that time, for the picker.
    private func time(_ part: WritableKeyPath<NightHours, TimeOfDay>) -> Binding<Date> {
        Binding {
            let time = panel.settings.nightHours[keyPath: part]
            return Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            panel.settings.nightHours[keyPath: part] = TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
        }
    }
}

private struct BrightnessRow: View {
    let state: DisplayState
    @ObservedObject var panel: PanelSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(state.settingsTitle)
                Spacer()
                Text(level.formatted(.percent.precision(.fractionLength(0)).locale(.app)))
                    .font(Frame.number(22))
            }
            Slider(value: value, in: 0...1) {
                Text(state.settingsTitle)
            } minimumValueLabel: {
                Image(systemName: "sun.min")
            } maximumValueLabel: {
                Image(systemName: "sun.max")
            } onEditingChanged: { editing in
                if !editing { panel.commitPreview() }
            }
        }
        .settingsRow()
        .onDisappear { panel.commitPreview() }
    }

    private var level: Double {
        if let preview = panel.preview, preview.state == state { return preview.level }
        return panel.settings.brightness[state]
    }

    private var value: Binding<Double> {
        Binding { level } set: { panel.preview(state, at: $0) }
    }
}

private struct TimeoutPicker: View {
    let title: LocalizedStringKey
    @Binding var value: TimeInterval

    var body: some View {
        SettingsMenu(label: title, value: Self.label(value)) {
            Picker(title, selection: $value) {
                ForEach(choices, id: \.self) { seconds in
                    Text(Self.label(seconds)).tag(seconds)
                }
            }
        }
    }

    /// The offered durations, plus the saved one if it is not among them.
    private var choices: [TimeInterval] {
        let offered: [TimeInterval] = [30, 60, 120, 300, 600, 1800]
        return offered.contains(value) ? offered : (offered + [value]).sorted()
    }

    static func label(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(.app))
    }
}

/// Settings › Settings PIN: change it (#8).
struct PinSection: View {
    @ObservedObject var lock: SettingsLock
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsSection(
            title: "Settings PIN",
            footer: Text("Forgot the PIN? Delete Hestia and install it again from the Mac that set up this iPad. That clears the PIN and Hestia's settings.")
        ) {
            SettingsLink("Change PIN") {
                PinChangeScreen(change: lock.makePinChange(), onActivity: onActivity)
            }
        }
    }
}

private struct PinChangeScreen: View {
    @StateObject var change: PinChange
    var onActivity: () -> Void
    @State private var entry = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingsPage(title: Text("Change PIN")) {
            PinCard(
                title: title, note: change.message ?? hint, isProblem: change.message != nil,
                entry: change.stage == .done ? nil : $entry, focused: $focused, submit: submit,
                done: { dismiss() }
            )
            .onChange(of: entry) { _ in onActivity() }
        }
        .onAppear { focused = true }
    }

    private var title: LocalizedStringKey {
        switch change.stage {
        case .current: "Enter the current PIN"
        case .new: "Choose a new PIN"
        case .confirm: "Enter the new PIN again"
        case .done: "PIN changed"
        }
    }

    private var hint: String {
        change.stage == .new ? String(localized: "4 to 8 digits.", bundle: .app, locale: .app) : " "
    }

    private func submit() {
        guard !entry.isEmpty else { return }
        change.submit(entry)
        entry = ""
        DispatchQueue.main.async { focused = change.stage != .done }
    }
}

/// The card a PIN is typed into: what is asked, the digits, and Continue; with
/// no `entry`, only Done.
struct PinCard: View {
    let title: LocalizedStringKey
    let note: String
    var isProblem = false
    let entry: Binding<String>?
    let focused: FocusState<Bool>.Binding
    let submit: () -> Void
    var done: () -> Void = {}

    var body: some View {
        VStack(spacing: 18) {
            Text(title)
                .font(Frame.serif(30))
                .multilineTextAlignment(.center)
            if let entry {
                SecureField("PIN", text: entry)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .multilineTextAlignment(.center)
                    .font(Frame.number(34))
                    .focused(focused)
                    .onSubmit(submit)
                    .frameField()
                    .frame(maxWidth: 260)
                Button("Continue", action: submit)
                    .buttonStyle(FrameButtonStyle())
                    .disabled(entry.wrappedValue.isEmpty)
            } else {
                Button("Done", action: done)
                    .buttonStyle(FrameButtonStyle())
            }
            Text(note)
                .font(Frame.serif(17))
                .foregroundColor(isProblem ? Frame.alert : Frame.ink.opacity(0.65))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(maxWidth: 520)
        .background(Frame.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Frame.ink, lineWidth: 1.5))
        .frame(maxWidth: .infinity)
    }
}

extension DisplayState {
    /// The state's name in Settings.
    var settingsTitle: LocalizedStringKey {
        switch self {
        case .active: "Active"
        case .glance: "Glance"
        case .ambient: "Ambient"
        case .night: "Night"
        }
    }
}
