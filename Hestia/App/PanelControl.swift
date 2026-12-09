import Foundation
import HestiaKit

/// Applies the commands Home Assistant sends the panel (#21): display state,
/// a brightness that holds until the state next changes, and a banner.
@MainActor
final class PanelControl: ObservableObject {
    struct Banner: Equatable, Identifiable {
        let id = UUID()
        var title: String?
        var message: String
        var until: Date
    }

    /// How long a banner stays.
    static let bannerTime: TimeInterval = 30

    @Published private(set) var banner: Banner?
    /// HA's brightness (0…1), used instead of the state's until it changes.
    @Published private(set) var brightness: Double?

    private let now: () -> Date

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    func apply(_ command: PanelCommand, to display: DisplayModel) {
        Log.homeAssistant.notice("command \(command.logName, privacy: .public)")
        switch command {
        case .wake(let screen):
            display.wake(on: screen.flatMap { PanelScreen(rawValue: $0.rawValue) })
        case .sleep: display.send(.sleep)
        case .night: display.send(.startNight)
        case .day: display.send(.endNight)
        case .brightness(let level): brightness = level
        case .reload:
            // The dashboard web view comes with #10.
            break
        case .banner(let title, let message):
            banner = Banner(title: title, message: message, until: now().addingTimeInterval(Self.bannerTime))
        }
    }

    /// The display state changed: HA's brightness no longer applies.
    func displayChanged() {
        brightness = nil
    }

    /// Takes an expired banner away; called every second.
    func tick() {
        if let banner, now() >= banner.until { self.banner = nil }
    }

    func dismissBanner() {
        banner = nil
    }
}
