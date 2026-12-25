import HestiaKit
import QuartzCore

/// Watches the main thread through the display's frames and logs where the
/// panel stalls (`FrameMeter`), and how long the first frame took after
/// launch. At full rate while Active, so scrolling and animation hitches
/// count; four frames a second otherwise, enough to catch a stall, such as
/// the one waking from Ambient or Night.
@MainActor
final class StallWatch: NSObject {
    /// Settings is open over the screen.
    var settingsOpen = false

    private weak var display: DisplayModel?
    private var link: CADisplayLink?
    private var meter = FrameMeter()
    private var firstFrame = true
    private var active = true

    /// Watches the panel `display` shows; call once.
    func start(_ display: DisplayModel) {
        guard link == nil else { return }
        self.display = display
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        applyRate()
        // Posted on any thread, and nothing here is touched but the log.
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil) { _ in
            Log.performance.notice("thermal state \(ProcessInfo.processInfo.thermalState.name, privacy: .public)")
        }
    }

    /// "71 MB, thermal nominal": what the summary says of the load (#151).
    private static func load() -> String {
        "\(MemoryFootprint.describe()), thermal \(ProcessInfo.processInfo.thermalState.name)"
    }

    /// Full rate while Active, low otherwise.
    func setActive(_ active: Bool) {
        guard active != self.active else { return }
        self.active = active
        applyRate()
    }

    /// Hestia in front (`true`) or not: no frames come in the background.
    func setInFront(_ inFront: Bool) {
        link?.isPaused = !inFront
        meter.pause()
    }

    private func applyRate() {
        let rate: Float = active ? 60 : 4
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        // The next gap is from the old rate.
        meter.pause()
    }

    @objc private func frame(_ link: CADisplayLink) {
        if firstFrame {
            firstFrame = false
            // From the app's start: the process's start time is no wait
            // anyone saw (iPadOS starts it ahead, at install or to prewarm).
            Log.performance.notice("first frame \(Date().timeIntervalSince(LaunchClock.appStarted), format: .fixed(precision: 2), privacy: .public) s after app start")
        }
        let interval = link.targetTimestamp - link.timestamp
        for line in meter.frame(at: link.timestamp, interval: interval, place: { self.place }, memory: Self.load) {
            Log.performance.notice("\(line, privacy: .public)")
        }
    }

    /// The screen and display state a late frame is charged to: names only.
    private var place: String {
        guard let display else { return "unknown" }
        let screen = settingsOpen ? "settings" : display.member != nil ? "member" : display.screen.rawValue
        return "\(screen) \(display.state.rawValue)"
    }
}

private extension ProcessInfo.ThermalState {
    var name: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

/// When `HestiaApp` started, set once from its `init`.
enum LaunchClock {
    static let appStarted = Date()
}
