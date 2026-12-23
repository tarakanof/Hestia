import Foundation
import HestiaKit
import Testing
import UIKit
@testable import Hestia

@MainActor
struct DisplayModelTests {
    @Test func publishesTheStateForEachInputAtTheInjectedTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        // 2026-12-08 12:00 UTC.
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        let model = DisplayModel(calendar: calendar, now: { time })
        #expect(model.state == .ambient)

        model.send(.touch)
        #expect(model.state == .active)

        time += 900
        model.send(.tick)
        #expect(model.state == .ambient)
    }

    @Test func publishesTheLatestPresenceResult() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        let model = DisplayModel(calendar: calendar, now: { time })
        #expect(!model.personSeen)
        model.send(.presence(personSeen: true))
        #expect(model.personSeen)
        #expect(model.state == .glance)
        // The panel is unlocked and the camera off: a look that was still
        // running doesn't empty the room.
        model.send(.presence(personSeen: false))
        #expect(model.personSeen)
        // Locked, it stands until the camera says otherwise.
        time += 900
        model.send(.tick)
        #expect(model.state == .ambient)
        #expect(model.personSeen)
        model.send(.presence(personSeen: false))
        #expect(!model.personSeen)
    }

    @Test func aTouchIsSomeoneThereUnlessPresenceIsOff() {
        let model = DisplayModel()
        model.send(.touch)
        #expect(model.personSeen)
        model.setPresence(.off)
        #expect(!model.personSeen)
    }

    @Test func opensAScreenFromTheButtonsAndReturnsToTodayWhenActiveEnds() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        let model = DisplayModel(calendar: calendar, now: { time })
        #expect(model.screen == .today)

        model.send(.touch)
        model.show(.calendar)
        #expect(model.screen == .calendar)
        #expect(model.state == .active)

        // Choosing a screen counts as a touch: the panel stays unlocked a
        // quarter of an hour from it.
        time += 800
        model.show(.weather)
        time += 800
        model.send(.tick)
        #expect(model.state == .active)
        #expect(model.screen == .weather)

        time += 100
        model.send(.tick)
        #expect(model.state == .ambient)
        #expect(model.screen == .today)
    }

    /// One tap on a member's button on Home opens their page over Home (#78),
    /// from Glance too; it closes with its ✕, with any rail tap, and when
    /// Active ends, so the panel never sits on a child's page.
    @Test func oneTapOnAMemberOpensTheirPageUntilActiveEnds() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        let model = DisplayModel(calendar: calendar, now: { time })
        let dasha = UUID()
        model.send(.presence(personSeen: true))
        #expect(model.state == .glance)

        model.openMember(dasha)
        #expect(model.state == .active)
        #expect(model.screen == .today)
        #expect(model.member == dasha)

        model.closeMember()
        #expect(model.member == nil)

        model.openMember(dasha)
        model.show(.today)
        #expect(model.member == nil)

        model.show(.calendar)
        model.openMember(dasha)
        #expect(model.screen == .today)
        #expect(model.member == dasha)

        model.send(.presence(personSeen: false))
        time += 900
        model.send(.tick)
        #expect(model.state != .active)
        #expect(model.member == nil)
    }

    @Test func homeAssistantWakingOnAScreenClosesAMembersPage() {
        let model = DisplayModel()
        model.openMember(UUID())
        model.wake(on: .calendar)
        #expect(model.member == nil)
        #expect(model.screen == .calendar)
    }

    @Test func openingSettingsClosesTheWeatherWindowOnly() {
        let model = DisplayModel()
        model.send(.touch)
        model.show(.calendar)
        model.leaveForSettings()
        #expect(model.screen == .calendar)

        model.show(.weather)
        model.leaveForSettings()
        #expect(model.screen == .today)
    }

    /// The Moon's phases (#117) are a window like the Weather one: they close
    /// when Active ends, and Settings closes them.
    @Test func theMoonWindowClosesWithActiveAndForSettings() {
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        let model = DisplayModel(now: { time })
        model.send(.presence(personSeen: true))
        model.show(.moon)
        #expect(model.state == .active && model.screen == .moon)

        model.leaveForSettings()
        #expect(model.screen == .today)

        model.show(.moon)
        model.send(.presence(personSeen: false))
        time += 900
        model.send(.tick)
        #expect(model.state != .active && model.screen == .today)
    }

    /// SETUP is a rail item too: a member's page doesn't wait under Settings (#78).
    @Test func openingSettingsClosesAMembersPage() {
        let model = DisplayModel()
        model.openMember(UUID())
        model.leaveForSettings()
        #expect(model.member == nil)
        #expect(model.screen == .today)
    }

    @Test(arguments: zip(PanelScreen.allCases, [PanelScreen.today, .calendar, .today, .today, .dashboard]))
    func theRailMarksWeatherAsPartOfHome(screen: PanelScreen, item: PanelScreen) {
        #expect(screen.railItem == item)
    }

    @Test func reportsEachStateChangeWithItsCause() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        var changes: [DisplayChange] = []
        let model = DisplayModel(calendar: calendar, now: { time }, onChange: { changes.append($0) })

        model.send(.touch)
        model.send(.tick)  // no change: not reported
        time += 900
        model.send(.tick)

        #expect(changes == [
            DisplayChange(from: .ambient, to: .active, cause: .touch),
            DisplayChange(from: .active, to: .ambient, cause: .tick),
        ])
    }
}

@MainActor
struct ScreenBrightnessTests {
    @Test func restoresTheLevelFromBeforeHestiaChangedIt() {
        var level: CGFloat = 0.6
        let brightness = ScreenBrightness(read: { level }, write: { level = $0 })

        brightness.set(0.25)
        brightness.set(0.01)
        #expect(level == 0.01)

        brightness.set(nil)
        #expect(level == 0.6)

        // Nothing to restore twice: a level changed meanwhile is left alone, and
        // nothing is reported as written.
        level = 0.4
        #expect(brightness.set(nil) == false)
        #expect(level == 0.4)
    }
}

@MainActor
struct TouchObserverTests {
    @Test func watchesTheWindowItIsInWithoutCancellingTouches() {
        let window = UIWindow()
        let view = TouchObserverView(onTouch: { _ in })

        window.addSubview(view)
        #expect(window.gestureRecognizers?.contains(view.recognizer) == true)
        #expect(!view.recognizer.cancelsTouchesInView)

        view.removeFromSuperview()
        #expect(window.gestureRecognizers?.contains(view.recognizer) != true)
    }
}

/// On Glance the waking touch opens the member under the finger (#78).
struct MemberFramesTests {
    @Test func findsTheMemberUnderTheFinger() {
        let mum = UUID(), dasha = UUID()
        let frames = [
            mum: CGRect(x: 28, y: 660, width: 270, height: 96),
            dasha: CGRect(x: 312, y: 660, width: 270, height: 96),
        ]
        #expect(MemberFrames.member(at: CGPoint(x: 400, y: 700), in: frames) == dasha)
        #expect(MemberFrames.member(at: CGPoint(x: 100, y: 700), in: frames) == mum)
        // Between buttons, or elsewhere on Home: nobody.
        #expect(MemberFrames.member(at: CGPoint(x: 305, y: 700), in: frames) == nil)
        #expect(MemberFrames.member(at: CGPoint(x: 400, y: 200), in: frames) == nil)
    }
}
