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

        time += 120
        model.send(.tick)
        #expect(model.state == .glance)

        time += 120
        model.send(.tick)
        #expect(model.state == .ambient)
    }

    @Test func reportsEachStateChangeWithItsCause() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var time = Date(timeIntervalSince1970: 1_796_731_200)
        var changes: [DisplayChange] = []
        let model = DisplayModel(calendar: calendar, now: { time }, onChange: { changes.append($0) })

        model.send(.touch)
        model.send(.tick)  // no change: not reported
        time += 120
        model.send(.tick)

        #expect(changes == [
            DisplayChange(from: .ambient, to: .active, cause: .touch),
            DisplayChange(from: .active, to: .glance, cause: .tick),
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
        let view = TouchObserverView(onTouch: {})

        window.addSubview(view)
        #expect(window.gestureRecognizers?.contains(view.recognizer) == true)
        #expect(!view.recognizer.cancelsTouchesInView)

        view.removeFromSuperview()
        #expect(window.gestureRecognizers?.contains(view.recognizer) != true)
    }
}
