import HestiaKit
import SwiftUI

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
