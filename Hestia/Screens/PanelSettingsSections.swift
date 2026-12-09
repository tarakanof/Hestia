import HestiaKit
import SwiftUI

/// Settings › Brightness, Night hours and Timeouts (#8). Every change applies
/// at once; a brightness slider lights the screen at its level while dragged.
struct PanelDisplaySections: View {
    @ObservedObject var panel: PanelSettingsModel

    var body: some View {
        Section {
            ForEach(Self.brightnessStates, id: \.self) { state in
                BrightnessRow(state: state, panel: panel)
            }
        } header: {
            Text("Brightness")
        } footer: {
            Text("The screen shows a level while you drag its slider.")
        }

        Section {
            DatePicker("Starts", selection: time(\.start), displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: time(\.end), displayedComponents: .hourAndMinute)
        } header: {
            Text("Night hours")
        } footer: {
            Text("At night the clock is very dim and only a touch wakes the panel. The same start and end time turns Night off.")
        }

        Section {
            TimeoutPicker(title: "Active", value: $panel.settings.activeTimeout)
            TimeoutPicker(title: "Glance", value: $panel.settings.glanceTimeout)
        } header: {
            Text("Timeouts")
        } footer: {
            Text("Active lasts this long after the last touch. Glance lasts this long after nobody is seen.")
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
                Text(level.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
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
        Picker(title, selection: $value) {
            ForEach(choices, id: \.self) { seconds in
                Text(Self.label(seconds)).tag(seconds)
            }
        }
    }

    /// The offered durations, plus the saved one if it is not among them.
    private var choices: [TimeInterval] {
        let offered: [TimeInterval] = [30, 60, 120, 300, 600, 1800]
        return offered.contains(value) ? offered : (offered + [value]).sorted()
    }

    static func label(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}

/// Settings › Settings PIN: change it (#8).
struct PinSection: View {
    @ObservedObject var lock: SettingsLock
    var onActivity: () -> Void = {}

    var body: some View {
        Section {
            NavigationLink("Change PIN") {
                PinChangeScreen(change: lock.makePinChange(), onActivity: onActivity)
            }
        } header: {
            Text("Settings PIN")
        } footer: {
            Text("Forgot the PIN? Delete Hestia and install it again from the Mac that set up this iPad. That clears the PIN and Hestia's settings.")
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
        VStack(spacing: 20) {
            Text(title).font(.title2.weight(.semibold))
            if change.stage == .done {
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            } else {
                SecureField("PIN", text: $entry)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .multilineTextAlignment(.center)
                    .font(.title)
                    .frame(maxWidth: 240)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(submit)
                    .onChange(of: entry) { _ in onActivity() }
                Button("Continue", action: submit)
                    .buttonStyle(.borderedProminent)
                    .disabled(entry.isEmpty)
            }
            Text(change.message ?? hint)
                .foregroundColor(change.message == nil ? .secondary : .red)
                .multilineTextAlignment(.center)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Change PIN")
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
        change.stage == .new ? String(localized: "4 to 8 digits.") : " "
    }

    private func submit() {
        guard !entry.isEmpty else { return }
        change.submit(entry)
        entry = ""
        DispatchQueue.main.async { focused = change.stage != .done }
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
