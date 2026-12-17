import Darwin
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
            if let started = Self.processStart() {
                Log.performance.notice("first frame \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s after launch")
            }
        }
        let interval = link.targetTimestamp - link.timestamp
        for line in meter.frame(at: link.timestamp, interval: interval, place: { self.place }) {
            Log.performance.notice("\(line, privacy: .public)")
        }
    }

    /// The screen and display state a late frame is charged to: names only.
    private var place: String {
        guard let display else { return "unknown" }
        let screen = settingsOpen ? "settings" : display.member != nil ? "member" : display.screen.rawValue
        return "\(screen) \(display.state.rawValue)"
    }

    /// When iPadOS started Hestia's process.
    private static func processStart() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }
}
