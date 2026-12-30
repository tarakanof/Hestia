import Foundation
import HestiaKit
import Testing
@testable import Hestia

private final class Permission: CameraPermission {
    var current: CameraAccess
    var answer: Bool
    private(set) var requests = 0

    init(_ current: CameraAccess, answer: Bool = true) {
        self.current = current
        self.answer = answer
    }

    func status() -> CameraAccess { current }

    func request() async -> Bool {
        requests += 1
        current = answer ? .granted : .denied
        return answer
    }
}

/// Every frame shows whatever `person` says.
private actor StubCamera: PresenceCamera {
    var person = true
    func takeFrame() async throws -> any PresenceFrame { StubFrame(person: person) }
}

private struct StubFrame: PresenceFrame {
    let person: Bool
    var brightness: Double { 0.5 }
    func containsPerson() async throws -> Bool { person }
}

@MainActor
struct PresenceModelTests {
    private let defaults: UserDefaults = {
        let name = "PresenceModelTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }()
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-12-08 12:00 UTC.
    private let noon = Date(timeIntervalSince1970: 1_796_731_200)

    private func display(at time: Date? = nil) -> DisplayModel {
        let time = time ?? noon
        return DisplayModel(calendar: utc, now: { time }, onChange: { _ in })
    }

    private func presence(_ permission: Permission) -> PresenceModel {
        PresenceModel(camera: StubCamera(), permission: permission, defaults: defaults)
    }

    @Test func asksForTheCameraOnceAndThenWatches() async {
        let permission = Permission(.notDetermined)
        let display = display()
        let presence = presence(permission)
        presence.connect(display)

        await presence.start()
        await presence.start()
        #expect(permission.requests == 1)
        #expect(presence.access == .granted)
        #expect(display.presence == .day)

        _ = await presence.monitor.step()
        #expect(display.state == .glance)
    }

    @Test func cameraDeniedMeansTouchOnly() async {
        let display = display()
        let presence = presence(Permission(.notDetermined, answer: false))
        presence.connect(display)

        await presence.start()
        #expect(presence.access == .denied)
        #expect(display.presence == .off)
    }

    @Test func noCameraMeansTouchOnly() async {
        let permission = Permission(.unavailable)
        let display = display()
        let presence = presence(permission)
        presence.connect(display)

        await presence.start()
        #expect(permission.requests == 0)
        #expect(display.presence == .off)
    }

    @Test func turnedOffItNeverAsksForTheCamera() async {
        defaults.set(false, forKey: PresenceModel.enabledKey)
        let permission = Permission(.notDetermined)
        let display = display()
        let presence = presence(permission)
        presence.connect(display)

        await presence.start()
        #expect(permission.requests == 0)
        #expect(display.presence == .off)

        await presence.setEnabled(true)
        #expect(permission.requests == 1)
        #expect(display.presence == .day)
    }

    @Test func atNightLetsAPersonWakeNight() async {
        let display = display()
        let presence = presence(Permission(.granted))
        presence.connect(display)
        await presence.start()

        await presence.setAtNight(true)
        #expect(display.presence == .dayAndNight)
        #expect(presence.monitor.settings.atNight)
    }

    @Test func turningItOffForgetsThePersonSeen() async {
        var time = noon
        let display = DisplayModel(calendar: utc, now: { time }, onChange: { _ in })
        let presence = presence(Permission(.granted))
        presence.connect(display)
        await presence.start()
        _ = await presence.monitor.step()
        #expect(display.state == .glance)
        // Locked again, the person seen still stands.
        time += 3600
        display.send(.tick)
        #expect(display.state == .ambient && display.personSeen)

        await presence.setEnabled(false)
        #expect(display.presence == .off)
        #expect(!presence.monitor.settings.enabled)
        _ = await presence.monitor.step()

        // On again, before the camera has looked.
        await presence.setEnabled(true)
        #expect(!display.personSeen)
    }

    @Test func settingsOutliveALaunch() async {
        let first = presence(Permission(.granted))
        await first.setEnabled(false)
        await first.setAtNight(true)

        let second = presence(Permission(.granted))
        #expect(!second.enabled)
        #expect(second.atNight)
    }

    @Test func defaultsAreOnByDayOffAtNight() {
        let presence = presence(Permission(.granted))
        #expect(presence.enabled)
        #expect(!presence.atNight)
    }

    @Test func accessChangedInTheIPadsSettingsAppliesOnReturn() async {
        let permission = Permission(.granted)
        let display = display()
        let presence = presence(permission)
        presence.connect(display)
        await presence.start()

        permission.current = .denied
        presence.refreshAccess()
        #expect(display.presence == .off)
    }
}

struct PresenceSummaryTests {
    private let start = Date(timeIntervalSince1970: 1_796_731_200)

    private func sample(_ observation: PresenceObservation?, at offset: TimeInterval, _ decision: PresenceDecision = .unchanged) -> PresenceSample {
        PresenceSample(observation: observation, decision: decision, takenAt: start + offset, duration: 1)
    }

    @Test func logsOneLineEveryTenMinutes() {
        var summary = PresenceSummary()
        #expect(summary.add(sample(.person, at: 0), memory: { "90 MB" }) == nil)
        #expect(summary.add(sample(.tooDark, at: 300), memory: { "90 MB" }) == nil)
        #expect(summary.add(sample(nil, at: 400, .unchanged), memory: { "90 MB" }) == nil)
        let line = summary.add(sample(.nobody, at: 600, .ignored), memory: { "91 MB" })
        #expect(line == "frames 4 (person 1, dark 1, ignored 1, failed 1), 1.00 s each, memory 91 MB")
        // And starts counting again.
        #expect(summary.add(sample(.person, at: 601), memory: { "91 MB" }) == nil)
    }
}
