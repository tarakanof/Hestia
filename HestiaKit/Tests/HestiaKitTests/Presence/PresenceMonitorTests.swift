import Foundation
import Testing
@testable import HestiaKit

/// Serves the frames a test lines up, and counts what the monitor asked for.
private actor FakeCamera: PresenceCamera {
    enum Shot { case person, nobody, dark, failure }

    private var shots: [Shot]
    private(set) var framesTaken = 0
    private(set) var detections = 0

    init(_ shots: [Shot]) { self.shots = shots }

    func takeFrame() async throws -> any PresenceFrame {
        framesTaken += 1
        let shot = shots.isEmpty ? .nobody : shots.removeFirst()
        switch shot {
        case .failure: throw CameraFailure()
        case .dark: return FakeFrame(brightness: 0.01, person: false, camera: self)
        case .person: return FakeFrame(brightness: 0.5, person: true, camera: self)
        case .nobody: return FakeFrame(brightness: 0.5, person: false, camera: self)
        }
    }

    func detected() { detections += 1 }

    struct CameraFailure: Error {}
}

private struct FakeFrame: PresenceFrame {
    let brightness: Double
    let person: Bool
    let camera: FakeCamera

    func containsPerson() async throws -> Bool {
        await camera.detected()
        return person
    }
}

@MainActor
private final class Harness {
    var time = at(12)
    var reports: [Bool] = []
    var samples: [PresenceSample] = []
    let camera: FakeCamera
    var monitor: PresenceMonitor!

    init(_ shots: [FakeCamera.Shot], settings: PresenceSettings = .init()) {
        camera = FakeCamera(shots)
        monitor = PresenceMonitor(
            camera: camera,
            settings: settings,
            now: { [unowned self] in self.time },
            report: { [unowned self] in self.reports.append($0) },
            sampled: { [unowned self] in self.samples.append($0) }
        )
    }

    /// Runs one step, then lets the delay it asked for pass.
    @discardableResult
    func step() async -> TimeInterval {
        let delay = await monitor.step()
        time += delay
        return delay
    }
}

@MainActor
struct PresenceMonitorTests {
    @Test func reportsAPersonSeenAndAsksForTheNextFrameSoon() async {
        let h = Harness([.person])
        #expect(await h.step() == 3)
        #expect(h.reports == [true])
        #expect(h.samples.map(\.observation) == [.person])
    }

    @Test func reportsNobodyAfterTwoMisses() async {
        let h = Harness([.person, .nobody, .nobody])
        for _ in 0..<3 { await h.step() }
        #expect(h.reports == [true, false])
    }

    @Test func aDarkFrameSkipsDetection() async {
        let h = Harness([.dark, .person])
        #expect(await h.step() == 10)
        #expect(await h.camera.detections == 0)
        #expect(h.samples.map(\.observation) == [.tooDark])
        await h.step()
        #expect(await h.camera.detections == 1)
    }

    @Test func takesNoFrameAtNightByDefault() async {
        let h = Harness([.person])
        h.monitor.displayState = .night
        await h.step()
        #expect(await h.camera.framesTaken == 0)
        #expect(h.reports.isEmpty)
    }

    @Test func takesFramesAtNightWhenAllowed() async {
        let h = Harness([.person], settings: .init(atNight: true))
        h.monitor.displayState = .night
        await h.step()
        #expect(h.reports == [true])
    }

    @Test func stoppingTheCameraReportsNobody() async {
        let h = Harness([.person])
        await h.step()
        h.monitor.displayState = .night
        await h.step()
        #expect(h.reports == [true, false])
        #expect(await h.camera.framesTaken == 1)
    }

    @Test func pausingForgetsThePersonAtOnce() async {
        let h = Harness([.person])
        await h.step()
        h.monitor.isPaused = true
        #expect(h.reports == [true, false])
        h.monitor.isPaused = false
        #expect(h.reports == [true, false])
    }

    @Test func takesNoFrameWhilePaused() async {
        let h = Harness([.person])
        h.monitor.isPaused = true
        await h.step()
        #expect(await h.camera.framesTaken == 0)
    }

    @Test func ignoresAFrameTakenRightAfterABrightnessChange() async {
        let h = Harness([.person, .person])
        h.monitor.brightnessChanged()
        h.time += 1
        await h.step()
        #expect(h.reports.isEmpty)
        #expect(h.samples.map(\.decision) == [.ignored])
        await h.step()
        #expect(h.reports == [true])
    }

    @Test func aCameraFailureCountsForNothing() async {
        let h = Harness([.person, .failure, .failure])
        for _ in 0..<3 { await h.step() }
        #expect(h.reports == [true])
        #expect(h.samples.map(\.observation) == [.person, nil, nil])
    }

    @Test func takesNoFrameWhileUnlockedAndSaysNothingOfTheRoom() async {
        let h = Harness([.person, .person])
        await h.step()
        h.monitor.displayState = .glance
        #expect(await h.step() == 1)
        h.monitor.displayState = .active
        await h.step()
        #expect(await h.camera.framesTaken == 1)
        #expect(h.reports == [true])
        // Locked again, what it sees then is news.
        h.monitor.displayState = .ambient
        await h.step()
        #expect(h.reports == [true, true])
    }

    @Test func anUnlockAndLockBetweenTwoRoundsStillForgets() async {
        let h = Harness([.person, .person])
        await h.step()
        h.monitor.displayState = .active
        h.monitor.displayState = .ambient
        await h.step()
        #expect(h.reports == [true, true])
    }

    @Test func checksAgainSoonWhileTheCameraIsOff() async {
        let h = Harness([], settings: .init(enabled: false))
        #expect(await h.step() == 1)
    }
}
