import Foundation

/// The front camera, one frame at a time. The app's adapter starts a capture
/// session, waits for exposure to settle, keeps one frame and stops the session
/// before returning, so the camera is never held between frames.
public protocol PresenceCamera: Sendable {
    func takeFrame() async throws -> any PresenceFrame
}

/// One camera frame. It lives only until the monitor has looked at it: frames
/// are never stored or sent.
public protocol PresenceFrame: Sendable {
    /// Mean brightness, 0 (black) ... 1 (white).
    var brightness: Double { get }
    /// Runs person detection on the frame.
    func containsPerson() async throws -> Bool
}

/// What one round of the monitor did, for the log and the debug overlay.
public struct PresenceSample: Equatable, Sendable {
    /// `nil` when the camera failed to give a frame.
    public var observation: PresenceObservation?
    public var decision: PresenceDecision
    public var takenAt: Date
    /// From asking for the frame to the detection result.
    public var duration: TimeInterval

    public init(observation: PresenceObservation?, decision: PresenceDecision, takenAt: Date, duration: TimeInterval) {
        self.observation = observation
        self.decision = decision
        self.takenAt = takenAt
        self.duration = duration
    }
}

/// Takes a frame when the policy says so, runs detection unless it's too dark,
/// and reports each change of the presence result.
@MainActor
public final class PresenceMonitor {
    /// The panel's display state: the camera is off while it is unlocked.
    public var displayState: DisplayState = .ambient {
        didSet {
            // Here, not at the next round: it may lock again before that.
            if displayState.isUnlocked {
                interruptions += 1
                policy.suspend()
                setLooking(false)
            }
        }
    }
    /// Hestia isn't in front: the camera is off, and a person seen is
    /// forgotten at once, not at the next round, which may come only after
    /// Hestia is back in front.
    public var isPaused = false {
        didSet {
            if isPaused {
                interruptions += 1
                turnOff()
            }
        }
    }
    public var settings: PresenceSettings {
        get { policy.settings }
        set { policy.settings = newValue }
    }

    /// How soon to look again while the camera is off.
    static let idleCheck: TimeInterval = 1

    private var policy: PresencePolicy
    private let camera: any PresenceCamera
    private let now: () -> Date
    private let report: (Bool) -> Void
    private let sampled: (PresenceSample) -> Void
    private let looking: (Bool) -> Void
    private var isLooking = false
    /// Unlocks and pauses so far: a frame asked for before the latest one
    /// shows the room as it was, and counts for nothing.
    private var interruptions = 0

    public init(
        camera: any PresenceCamera,
        settings: PresenceSettings = .init(),
        now: @escaping () -> Date = { Date() },
        report: @escaping (_ personSeen: Bool) -> Void,
        sampled: @escaping (PresenceSample) -> Void = { _ in },
        looking: @escaping (Bool) -> Void = { _ in }
    ) {
        self.camera = camera
        policy = PresencePolicy(settings: settings)
        self.now = now
        self.report = report
        self.sampled = sampled
        self.looking = looking
    }

    /// Hestia changed the screen brightness just now.
    public func brightnessChanged() {
        policy.brightnessChanged(at: now())
    }

    /// Runs until the task is cancelled.
    public func run(sleep: (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) async {
        while !Task.isCancelled {
            let delay = await step()
            do { try await sleep(delay) } catch { return }
        }
    }

    /// Takes one frame if the camera should be on, and returns the seconds to
    /// wait before the next step.
    public func step() async -> TimeInterval {
        guard !isPaused, let interval = policy.interval(in: displayState) else {
            turnOff()
            return Self.idleCheck
        }
        setLooking(true)
        let started = now()
        let before = interruptions
        let observation = await observe()
        let takenAt = now()
        // The display state or settings may have changed while the camera ran.
        guard !isPaused, policy.interval(in: displayState) != nil else {
            turnOff()
            return Self.idleCheck
        }
        // Locked or in front again already: look afresh.
        guard interruptions == before else { return Self.idleCheck }
        let decision = observation.map { policy.record($0, from: started, to: takenAt) } ?? .unchanged
        sampled(PresenceSample(
            observation: observation, decision: decision,
            takenAt: takenAt, duration: takenAt.timeIntervalSince(started)
        ))
        apply(decision)
        return policy.interval(in: displayState) ?? interval
    }

    /// Unlocked, the camera's being off says nothing about the room; off for
    /// any other reason, nobody is seen until it runs again.
    private func turnOff() {
        setLooking(false)
        guard displayState.isUnlocked else { return apply(policy.stop()) }
        // Whatever else turns it off meanwhile, it stays suspended: the next
        // lock hears of the room. A person it had said is taken back when
        // the camera may not be used.
        let said = policy.personSeen
        policy.suspend()
        if said, isPaused || !policy.settings.enabled { report(false) }
    }

    private func setLooking(_ on: Bool) {
        guard on != isLooking else { return }
        isLooking = on
        looking(on)
    }

    private func observe() async -> PresenceObservation? {
        do {
            let frame = try await camera.takeFrame()
            if policy.isTooDark(brightness: frame.brightness) { return .tooDark }
            return try await frame.containsPerson() ? .person : .nobody
        } catch {
            return nil
        }
    }

    private func apply(_ decision: PresenceDecision) {
        if case .changed(let personSeen) = decision {
            report(personSeen)
        }
    }
}
