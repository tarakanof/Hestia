import Foundation
import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()
private let noon = utc.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!

/// Frame's rail on the right (#106), as the display runs.
@MainActor
struct MenuSessionTests {
    private final class Clock { var now = noon }

    private let member = UUID()

    private func model(_ clock: Clock) -> DisplayModel {
        DisplayModel(calendar: utc, now: { clock.now }, onChange: { _ in })
    }

    @Test func startsShutAndOneTapOpensAndShutsIt() {
        let model = model(Clock())
        model.send(.touch)
        #expect(!model.menuOpen)
        model.openMenu()
        #expect(model.menuOpen)
        model.closeMenu()
        #expect(!model.menuOpen)
    }

    /// From Glance the touch wakes the panel and opens it.
    @Test func openingWakesThePanel() {
        let model = model(Clock())
        model.openMenu()
        #expect(model.state == .active)
        #expect(model.menuOpen)
    }

    @Test func openingAndShuttingKeepWhatIsOnScreen() {
        let clock = Clock(), model = model(clock)
        model.send(.touch)
        model.reading.tap(member, in: Family())
        model.reading.step(2, now: clock.now, calendar: utc)
        model.openMember(member)
        let reading = model.reading

        model.openMenu()
        #expect(model.reading == reading)
        #expect(model.member == member)
        model.closeMenu()
        #expect(model.reading == reading)
        #expect(model.member == member)

        model.show(.calendar)
        model.openMenu()
        model.closeMenu()
        #expect(model.screen == .calendar)
        #expect(model.reading == reading)
    }

    @Test func goingPlacesLeavesItOpen() {
        let model = model(Clock())
        model.openMenu()
        for screen in [PanelScreen.calendar, .dashboard, .today] {
            model.show(screen)
            #expect(model.screen == screen)
            #expect(model.menuOpen)
        }
    }

    @Test func itShutsWhenActiveEnds() {
        let clock = Clock(), model = model(clock)
        model.openMenu()
        clock.now += 3600
        model.send(.tick)
        #expect(model.state != .active)
        #expect(!model.menuOpen)
    }

    /// The app was away while Active ran out, so no tick saw it end.
    @Test func aTouchLongAfterActiveRanOutFindsItShut() {
        let clock = Clock(), model = model(clock)
        model.openMenu()
        clock.now += 3600
        model.send(.touch)
        #expect(model.state == .active)
        #expect(!model.menuOpen)
    }

    @Test func theMenuButtonIsOneOfGlancesTargets() {
        let button = CGRect(x: 954, y: 700, width: 48, height: 48)
        let at = { (x: CGFloat) in
            GlanceTarget.at(CGPoint(x: x, y: 720), messages: [:], members: [:], days: [:], menu: button)
        }
        #expect(at(970) == .menu)
        #expect(at(900) == nil)
    }

    /// The header's moon opens its phases with the waking touch too (#117).
    @Test func theMoonIsOneOfGlancesTargets() {
        let moon = CGRect(x: 200, y: 70, width: 44, height: 44)
        let at = { (x: CGFloat) in
            GlanceTarget.at(CGPoint(x: x, y: 90), messages: [:], members: [:], days: [:], moon: moon)
        }
        #expect(at(220) == .moon)
        #expect(at(300) == nil)
    }
}

/// The rail and the screen beside it, hosted as `RootView` lays them out.
@MainActor
@Suite(.serialized)
struct RailLayoutTests {
    private static let size = CGSize(width: 1024, height: 768)

    private final class Panel: ObservableObject {
        @Published var menuOpen = false
    }

    private struct Screen: View {
        @ObservedObject var panel: Panel
        var actions: [RailAction] = []

        var body: some View {
            RailLayout(
                rail: PanelRail(selected: .today, show: { _ in }, openSettings: {}, actions: actions),
                menuOpen: panel.menuOpen
            ) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(0..<60, id: \.self) { Text(verbatim: "Row \($0)").frame(height: 40) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .ignoresSafeArea()
        }
    }

    private func host<Root: View>(_ screen: Root) throws -> (UIWindow, UIView) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.size)
        let controller = UIHostingController(rootView: screen)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        return (window, controller.view)
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap(scrollView).first
    }

    @Test func theScreenGetsTheWidthBackAndKeepsItsPlace() async throws {
        let panel = Panel()
        let (window, root) = try host(Screen(panel: panel))
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 200_000_000)
        let scroll = try #require(scrollView(in: root))
        #expect(scroll.bounds.width == Self.size.width)
        scroll.setContentOffset(CGPoint(x: 0, y: 500), animated: false)

        panel.menuOpen = true
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(scrollView(in: root) === scroll)
        #expect(abs(scroll.bounds.width - (Self.size.width - RailMetrics.width(screen: Self.size.width))) < 1)
        #expect(scroll.contentOffset.y == 500)

        panel.menuOpen = false
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(scroll.bounds.width == Self.size.width)
        #expect(scroll.contentOffset.y == 500)
    }

    /// The Weather window keeps its corner: the button is under it, and the
    /// screen behind doesn't move.
    @Test func noButtonOverTheWeatherWindow() async throws {
        for (screen, shows) in [(PanelScreen.today, true), (.weather, false)] {
            var frame = CGRect.zero
            let layout = RailLayout(
                rail: PanelRail(selected: screen, show: { _ in }, openSettings: {})
            ) { Color.clear }
                .onPreferenceChange(MenuButtonFrame.self) { frame = $0 }
            let (window, _) = try host(layout)
            try await Task.sleep(nanoseconds: 200_000_000)
            window.isHidden = true
            #expect((frame != .zero) == shows, "\(screen.rawValue)")
        }
    }

    /// Time scale and school week come later, each only when there is one.
    @Test func noActionsUntilSomeoneAddsOne() {
        #expect(PanelRail(selected: .today, show: { _ in }, openSettings: {}).actions.isEmpty)
    }
}

/// The window's recognizer: only the rail's swipes, and only one thing each.
@MainActor
struct RailSwipeObserverTests {
    @Test func watchesTheWindowItIsInAndCancelsOnlyWhatItTakes() {
        let window = UIWindow()
        let view = RailSwipeView(swipe: { _, _ in nil }, swiped: { _ in })

        window.addSubview(view)
        #expect(window.gestureRecognizers?.contains(view.recognizer) == true)
        // A swipe it takes must not also press what is under the finger.
        #expect(view.recognizer.cancelsTouchesInView)
        // A scroll under the finger must not take the swipe from it.
        #expect(!view.recognizer.canBePrevented(by: UIPanGestureRecognizer()))

        view.removeFromSuperview()
        #expect(window.gestureRecognizers?.contains(view.recognizer) != true)
    }
}
