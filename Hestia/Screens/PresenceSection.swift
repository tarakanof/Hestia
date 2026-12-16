import HestiaKit
import SwiftUI

/// The presence switches in Settings: whether the camera looks for people, and
/// whether it does so at night too.
struct PresenceSection: View {
    @ObservedObject var presence: PresenceModel
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsSection(
            title: "Presence",
            footer: Text("Every few seconds Hestia takes one picture with the front camera and checks it for a person, here on the iPad. Pictures are never kept or sent. At night only a touch wakes the panel, unless \u{201C}Also at night\u{201D} is on.")
        ) {
            Toggle("Show the agenda when someone is near", isOn: binding(\.enabled, presence.setEnabled))
                .toggleStyle(FrameToggleStyle())
                .settingsRow()
            Toggle("Also at night", isOn: binding(\.atNight, presence.setAtNight))
                .toggleStyle(FrameToggleStyle())
                .disabled(!presence.enabled)
                .settingsRow()
            if let problem {
                SettingsNote(text: Text(problem))
            }
        }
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
        Binding(
            get: { presence[keyPath: value] },
            set: { on in
                onActivity()
                Task { await set(on) }
            }
        )
    }
}

/// Debug builds with `-presence-overlay`: the latest frame's result and timing.
struct PresenceOverlay: View {
    @ObservedObject var presence: PresenceModel

    var body: some View {
        Text(text)
            .font(.caption.monospacedDigit())
            .foregroundColor(.white.opacity(0.7))
            .padding(8)
            .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            .padding(12)
            .allowsHitTesting(false)
            .accessibilityIdentifier("presence-overlay")
    }

    private var text: String {
        guard let sample = presence.lastSample else {
            return "presence: \(presence.access.logName), no frame yet"
        }
        let seen = presence.personSeen ? "person seen" : "nobody seen"
        let frame = sample.observation?.logName ?? "failed"
        let decision = sample.decision == .ignored ? " (ignored)" : ""
        let time = sample.takenAt.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: .app))
        return "\(seen) · frame \(frame)\(decision) · \(String(format: "%.2f", locale: .app, sample.duration)) s · \(time)"
    }
}
