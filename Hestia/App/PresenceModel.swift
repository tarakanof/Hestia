import Foundation
import HestiaKit

/// Whether Hestia may use the front camera.
enum CameraAccess: Equatable {
    case notDetermined, granted, denied
    /// No front camera (the simulator), or a restriction forbids it.
    case unavailable
}

/// iPadOS's camera permission, behind a protocol for tests.
@MainActor
protocol CameraPermission {
    func status() -> CameraAccess
    /// Shows iPadOS's prompt (only while `.notDetermined`).
    func request() async -> Bool
}

/// Presence for the panel: the owner's settings, the camera permission, and the
/// monitor that turns sampled frames into person seen / nobody seen for the
/// display state. Frames are looked at on the iPad and dropped; only the
/// result is logged.
@MainActor
final class PresenceModel: ObservableObject {
    static let enabledKey = "presence.enabled"
    static let atNightKey = "presence.atNight"

    @Published private(set) var access: CameraAccess
    /// Look for people with the camera (on by default).
    @Published private(set) var enabled: Bool
    /// Also at night, so a person seen wakes Night (off by default).
    @Published private(set) var atNight: Bool
    @Published private(set) var personSeen = false
    /// The latest round, for the debug overlay.
    @Published private(set) var lastSample: PresenceSample?

    private(set) var monitor: PresenceMonitor!
    private let permission: CameraPermission
    private let defaults: UserDefaults
    private weak var display: DisplayModel?
    private var summary = PresenceSummary()

    init(camera: any PresenceCamera, permission: CameraPermission, defaults: UserDefaults = .standard) {
        self.permission = permission
        self.defaults = defaults
        access = permission.status()
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        atNight = defaults.object(forKey: Self.atNightKey) as? Bool ?? false
        monitor = PresenceMonitor(
            camera: camera,
            settings: PresenceSettings(enabled: false, atNight: atNight),
            report: { [weak self] in self?.report(personSeen: $0) },
            sampled: { [weak self] in self?.sampled($0) },
            looking: { Log.presence.notice("camera \($0 ? "looking" : "stopped", privacy: .public)") }
        )
    }

    /// The display this model feeds: presence results and whether it has presence.
    func connect(_ display: DisplayModel) {
        self.display = display
        monitor.displayState = display.state
        apply()
    }

    /// Asks for the camera the first time presence is wanted, then applies.
    func start() async {
        access = permission.status()
        if enabled, access == .notDetermined {
            Log.presence.notice("camera access asked")
            _ = await permission.request()
            access = permission.status()
        }
        Log.presence.notice("camera access \(self.access.logName, privacy: .public)")
        apply()
    }

    /// Back in front: camera access may have changed in the iPad's Settings.
    func refreshAccess() {
        let current = permission.status()
        guard current != access else { return }
        access = current
        Log.presence.notice("camera access \(current.logName, privacy: .public)")
        apply()
    }

    func setEnabled(_ on: Bool) async {
        enabled = on
        defaults.set(on, forKey: Self.enabledKey)
        Log.presence.notice("presence \(on ? "on" : "off", privacy: .public)")
        await start()
    }

    func setAtNight(_ on: Bool) async {
        atNight = on
        defaults.set(on, forKey: Self.atNightKey)
        Log.presence.notice("presence at night \(on ? "on" : "off", privacy: .public)")
        apply()
    }

    func displayStateChanged(_ state: DisplayState) {
        monitor.displayState = state
    }

    /// Hestia is in front (`true`) or not; the camera runs only in front.
    func setInFront(_ inFront: Bool) {
        monitor.isPaused = !inFront
    }

    func brightnessChanged() {
        monitor.brightnessChanged()
    }

    /// Runs the camera loop until the task is cancelled.
    func run() async {
        await monitor.run()
    }

    /// What the display state may do with presence now.
    var displayPresence: DisplayPresence {
        guard enabled, access == .granted else { return .off }
        return atNight ? .dayAndNight : .day
    }

    private func apply() {
        let presence = displayPresence
        monitor.settings.enabled = presence != .off
        monitor.settings.atNight = presence == .dayAndNight
        display?.setPresence(presence)
    }

    private func report(personSeen seen: Bool) {
        personSeen = seen
        Log.presence.notice("\(seen ? "person seen" : "nobody seen", privacy: .public)")
        display?.send(.presence(personSeen: seen))
    }

    private func sampled(_ sample: PresenceSample) {
        lastSample = sample
        let ignored = sample.decision == .ignored ? " (ignored)" : ""
        Log.presence.debug("frame \(sample.observation?.logName ?? "failed", privacy: .public)\(ignored, privacy: .public) in \(sample.duration, format: .fixed(precision: 2), privacy: .public) s")
        if let line = summary.add(sample) {
            Log.presence.notice("\(line, privacy: .public)")
        }
    }
}

/// Counts frames and logs a line every ten minutes, so an hour on the wall
/// iPad can be read back from its log: how often frames were taken, how long
/// they took, and Hestia's memory.
struct PresenceSummary {
    static let period: TimeInterval = 10 * 60

    private var since: Date?
    private var frames = 0, people = 0, dark = 0, failed = 0, ignored = 0
    private var totalDuration: TimeInterval = 0

    /// Returns the log line when a period is over.
    mutating func add(_ sample: PresenceSample, memory: () -> String = MemoryFootprint.describe) -> String? {
        let start = since ?? sample.takenAt
        since = start
        frames += 1
        totalDuration += sample.duration
        switch sample.observation {
        case .person: people += 1
        case .tooDark: dark += 1
        case nil: failed += 1
        case .nobody: break
        }
        if sample.decision == .ignored { ignored += 1 }
        guard sample.takenAt.timeIntervalSince(start) >= Self.period else { return nil }
        let average = totalDuration / Double(frames)
        let line = "frames \(frames) (person \(people), dark \(dark), ignored \(ignored), failed \(failed)), "
            + String(format: "%.2f s each", average) + ", memory \(memory())"
        self = PresenceSummary()
        return line
    }
}

extension PresenceObservation {
    var logName: String {
        switch self {
        case .person: "person"
        case .nobody: "nobody"
        case .tooDark: "dark"
        }
    }
}

extension CameraAccess {
    var logName: String {
        switch self {
        case .notDetermined: "not asked"
        case .granted: "granted"
        case .denied: "denied"
        case .unavailable: "unavailable"
        }
    }
}
