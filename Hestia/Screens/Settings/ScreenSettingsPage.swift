import HestiaKit
import SwiftUI

/// Settings › Screen: brightness, night, the screensaver and the camera that
/// ends it, and the theme. A brightness slider lights the screen at its level
/// while dragged.
struct ScreenSettingsPage: View {
    @ObservedObject private var panel: PanelSettingsModel
    @ObservedObject private var presence: PresenceModel

    init(context: SettingsContext) {
        panel = context.panel
        presence = context.presence
    }

    var body: some View {
        SettingsForm(steps: 5) { step in
            Section("Brightness") {
                BrightnessRow(title: "In use", setting: .active, panel: panel)
                BrightnessRow(title: "In use at night", setting: .activeAtNight, panel: panel)
                BrightnessRow(title: "Screensaver", setting: .ambient, panel: panel)
                BrightnessRow(title: "Screensaver at night", setting: .night, panel: panel)
            }
            if step > 1 {
                Section {
                    Picker("Screensaver after", selection: $panel.settings.lockTimeout) {
                        ForEach(timeouts, id: \.self) { seconds in
                            Text(verbatim: Self.label(seconds)).tag(seconds)
                        }
                    }
                    Toggle("Wake when someone is near", isOn: binding(\.enabled, presence.setEnabled))
                    Toggle("Also at night", isOn: binding(\.atNight, presence.setAtNight))
                        .disabled(!presence.enabled)
                    if let problem { SettingsProblem(problem) }
                } header: {
                    Text("Screensaver")
                } footer: {
                    Text("The front camera looks for a person every few seconds, here on the iPad. Pictures are never kept or sent.")
                }
            }
            if step > 2 {
                Section {
                    DatePicker("Starts", selection: $panel.settings.nightHours.start.date, displayedComponents: .hourAndMinute)
                    if step > 3 {
                        DatePicker("Ends", selection: $panel.settings.nightHours.end.date, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Night hours")
                } footer: {
                    Text("The same start and end time turns Night off.")
                }
            }
            if step > 4 {
                Section {
                    Picker("Theme", selection: $panel.settings.theme) {
                        ForEach(Theme.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
        }
    }

    /// The offered durations, plus the saved one if it is not among them.
    private var timeouts: [TimeInterval] {
        let offered: [TimeInterval] = [30, 60, 300, 600, 900, 1800]
        let saved = panel.settings.lockTimeout
        return offered.contains(saved) ? offered : (offered + [saved]).sorted()
    }

    private static func label(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(.app))
    }

    private var problem: String? {
        guard presence.enabled else { return nil }
        switch presence.access {
        case .denied:
            return String(localized: "Hestia isn't allowed to use the camera. Turn on Camera for Hestia in the iPad's Settings \u{203A} Privacy & Security \u{203A} Camera.", bundle: .app, locale: .app)
        case .unavailable:
            return String(localized: "This iPad's front camera isn't available to Hestia.", bundle: .app, locale: .app)
        case .granted, .notDetermined:
            return nil
        }
    }

    private func binding(_ value: KeyPath<PresenceModel, Bool>, _ set: @escaping (Bool) async -> Void) -> Binding<Bool> {
        Binding { presence[keyPath: value] } set: { on in Task { await set(on) } }
    }
}

private struct BrightnessRow: View {
    let title: LocalizedStringKey
    let setting: BrightnessLevel
    let panel: PanelSettingsModel
    /// While it is dragged; the panel model keeps the level it is let go at.
    @State private var dragged: Double?

    var body: some View {
        HStack(spacing: 16) {
            Text(title).frame(width: 180, alignment: .leading)
            Slider(value: value, in: 0...1) { editing in
                if !editing { release() }
            }
            Text(level.formatted(.percent.precision(.fractionLength(0)).locale(.app)))
                .monospacedDigit()
                .foregroundColor(.secondary)
                .frame(width: 56, alignment: .trailing)
        }
        .onDisappear(perform: release)
    }

    private var level: Double { dragged ?? panel.settings.brightness[setting] }

    private var value: Binding<Double> {
        Binding { level } set: { new in
            dragged = new
            panel.preview(setting, at: new)
        }
    }

    private func release() {
        panel.commitPreview()
        dragged = nil
    }
}

extension Theme {
    var title: LocalizedStringKey {
        switch self {
        case .frame: "Frame"
        case .paper: "Paper"
        case .dial: "Dial"
        }
    }
}
