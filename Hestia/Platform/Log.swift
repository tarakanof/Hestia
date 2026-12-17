import Foundation
import HestiaKit
import os

/// Hestia's unified-log messages, read from the wall iPad with
/// `scripts/device.sh logs` (see `docs/testing/device-testing.md`).
///
/// Rules: log at `.notice` or above what an agent needs to see on the device
/// (the system keeps those; `.info` and `.debug` are mostly dropped). Mark a value
/// `.public` only when it holds no personal data. Never log secrets, calendar
/// contents, camera images or audio; the presence result (seen / not seen) is
/// allowed (AGENTS.md → Security).
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "io.github.tarakanof.hestia"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let display = Logger(subsystem: subsystem, category: "display")
    /// Access and counts only: never titles or other event data.
    static let calendar = Logger(subsystem: subsystem, category: "calendar")
    /// Sign-in state and error kinds only: never tokens or the server address.
    static let homeAssistant = Logger(subsystem: subsystem, category: "ha")
    /// Source, counts and error kinds only: never the location or city.
    static let weather = Logger(subsystem: subsystem, category: "weather")

    /// Camera access and the presence result (person seen / nobody seen) only:
    /// never images.
    static let presence = Logger(subsystem: subsystem, category: "presence")

    /// The buttons screen and its WebSocket link: condition, counts, domains
    /// and services. Never entity IDs or names, never tokens.
    static let haButtons = Logger(subsystem: subsystem, category: "ha-buttons")
    /// Home Assistant's to-do lists: condition, counts and statuses. Never
    /// item text, list IDs or names.
    static let toDo = Logger(subsystem: subsystem, category: "ha-todo")
    /// Home's People column: condition and how many people are where. Never
    /// names, person IDs or zones.
    static let people = Logger(subsystem: subsystem, category: "ha-people")

    /// Frame timing and launch time (`StallWatch`): seconds, counts, and
    /// screen and display state names only.
    static let performance = Logger(subsystem: subsystem, category: "perf")

    static func haLink(_ event: HAEntityClient.Event) {
        switch event {
        case .connecting: haButtons.notice("link connecting")
        case .connected(let entities): haButtons.notice("link connected, following \(entities, privacy: .public)")
        case .connectedToList: haButtons.notice("link connected, following a to-do list")
        case .offline(let problem): haButtons.error("link offline: \(String(describing: problem), privacy: .public)")
        case .signedOut: haButtons.notice("link signed out")
        case .closed: haButtons.notice("link closed")
        }
    }

    static func launch() {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        app.notice("launch version \(version, privacy: .public) (\(build, privacy: .public)) on \(os, privacy: .public)")
    }

    static func displayChange(_ change: DisplayChange) {
        display.notice("state \(change.from.rawValue, privacy: .public) -> \(change.to.rawValue, privacy: .public) on \(change.cause.logName, privacy: .public)")
    }

    /// The sensor values HA now has. None is personal beyond the presence
    /// result, which the display state already shows (AGENTS.md → Security).
    @Sendable static func sensorsSent(_ readings: PanelReadings) {
        let level = readings.batteryLevel.map(String.init) ?? "unknown"
        let charging = readings.charging.map { $0 ? "yes" : "no" } ?? "unknown"
        homeAssistant.notice("sensors sent: battery \(level, privacy: .public) charging \(charging, privacy: .public) person \(readings.personSeen ? "seen" : "not seen", privacy: .public) display \(readings.display.rawValue, privacy: .public)")
    }

    static func brightness(_ level: Double?) {
        if let level {
            display.notice("brightness \(level, format: .fixed(precision: 2), privacy: .public)")
        } else {
            display.notice("brightness restored")
        }
    }
}

extension DisplayInput {
    /// A short name for the log; presence carries only seen / not seen.
    var logName: String {
        switch self {
        case .touch: "touch"
        case .tick: "tick"
        case .presence(let personSeen): personSeen ? "person seen" : "nobody seen"
        case .wake: "ha wake"
        case .sleep: "ha sleep"
        case .startNight: "ha night"
        case .endNight: "ha day"
        }
    }
}
