import Foundation
import HestiaKit

/// Applies the commands Home Assistant sends the panel (#21): display state,
/// a brightness that holds until the state next changes, a banner, and the
/// messages Home keeps until Done (#90).
@MainActor
final class PanelControl: ObservableObject {
    struct Banner: Equatable, Identifiable {
        let id = UUID()
        var title: String?
        var message: String
        var tag: String?
        var until: Date
    }

    /// How long a banner stays.
    static let bannerTime: TimeInterval = 30

    @Published private(set) var banner: Banner?
    /// HA's messages, newest first, until Done.
    @Published private(set) var messages = PanelMessages()
    /// HA's brightness (0…1), used instead of the state's until it changes.
    @Published private(set) var brightness: Double?

    private let now: () -> Date

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    /// - Parameter reload: reloads the dashboard, when it is open.
    func apply(_ command: PanelCommand, to display: DisplayModel, reload: () -> Void = {}) {
        Log.homeAssistant.notice("command \(command.logName, privacy: .public)")
        switch command {
        case .wake(let screen):
            display.wake(on: screen.flatMap { PanelScreen(rawValue: $0.rawValue) })
        case .sleep: display.send(.sleep)
        case .night: display.send(.startNight)
        case .day: display.send(.endNight)
        case .brightness(let level): brightness = level
        case .reload: reload()
        case .banner(let title, let message, let tag):
            banner = Banner(title: title, message: message, tag: tag, until: now().addingTimeInterval(Self.bannerTime))
            let added = messages.receive(title: title, message: message, tag: tag, at: now())
            // Counts only: the text is the family's.
            Log.homeAssistant.notice("message \(added ? "added" : "replaced", privacy: .public), \(self.messages.all.count, privacy: .public) on Home")
        case .clear(let tag):
            messages.clear(tag: tag)
            if banner?.tag == tag { banner = nil }
            Log.homeAssistant.notice("message cleared, \(self.messages.all.count, privacy: .public) on Home")
        }
    }

    /// Signed out, or in again, maybe elsewhere: the old HA's messages go, so
    /// its family text doesn't stay on Home and its tags can't be reused.
    func signInChanged() {
        banner = nil
        if !messages.all.isEmpty {
            messages = PanelMessages()
            Log.homeAssistant.notice("messages cleared: sign-in changed")
        }
    }

    /// The display state changed: HA's brightness no longer applies.
    func displayChanged() {
        brightness = nil
    }

    /// A brightness saved in Settings replaces HA's; other settings don't.
    func settingsChanged(from old: PanelSettings, to new: PanelSettings) {
        if old.brightness != new.brightness { displayChanged() }
    }

    /// Takes an expired banner away; called every second.
    func tick() {
        if let banner, now() >= banner.until { self.banner = nil }
    }

    func dismissBanner() {
        banner = nil
    }

    /// Done on a message's card.
    func dismissMessage(_ id: UUID) {
        messages.dismiss(id)
        Log.homeAssistant.notice("message done, \(self.messages.all.count, privacy: .public) on Home")
    }
}
