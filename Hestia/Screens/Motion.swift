import HestiaKit
import SwiftUI

/// How things move (design note "Motion"), light enough for the 2 GB wall
/// iPad: only a change in what is shown starts an animation. One thing loops,
/// the sky over Frame's Home (`HeaderScenery`), and Core Animation runs it.
/// Reduce Motion turns slides into fades and switches the live details off.
enum Motion {
    /// Calendar pages and Active's screens.
    static let tab: Double = 0.25

    /// The cross-fade into a display state; Night comes on slower.
    static func screen(to state: DisplayState) -> Double { state == .night ? 1.5 : 0.6 }

    /// The header's sky moves only while Home is there to see: in front, in
    /// Glance or Active's Today, with nothing over it.
    static func header(
        _ state: DisplayState, screen: PanelScreen, memberOpen: Bool, settingsOpen: Bool, inFront: Bool
    ) -> HeaderMotion {
        guard inFront, !settingsOpen else { return .paused }
        return switch state {
        case .glance: .live
        case .active: screen == .today && !memberOpen ? .live : .paused
        case .ambient, .night: .paused
        }
    }

    /// Which side a new Calendar page comes from: 1 right, -1 left, 0 it
    /// fades (another view, or Reduce Motion).
    static func side(of change: CalendarPage.Change, reduceMotion: Bool) -> CGFloat {
        if reduceMotion { return 0 }
        return switch change {
        case .forward: 1
        case .backward: -1
        case .crossfade: 0
        }
    }

    /// What lies behind a screen: its own background colour, so a cross-fade
    /// doesn't dip to black halfway through.
    static func backdrop(_ state: DisplayState, screen: PanelScreen, theme: Theme) -> Color {
        if state == .night { return .black }
        if state == .active, screen == .dashboard { return Frame.paper }
        return switch theme {
        case .frame: Frame.paper
        case .paper: Paper.paper
        case .dial: DialPalette.day.background
        }
    }

    /// A Calendar page slides the way the dates run; another view fades.
    @MainActor static func page(
        _ page: CalendarPage, _ direction: PageDirection, reduceMotion: Bool
    ) -> AnyTransition {
        func move(_ away: CGFloat, leaving: Bool) -> PageMove {
            PageMove(away: away, page: page, leaving: leaving, direction: direction, reduceMotion: reduceMotion)
        }
        return .asymmetric(
            insertion: .modifier(active: move(1, leaving: false), identity: move(0, leaving: false)),
            removal: .modifier(active: move(1, leaving: true), identity: move(0, leaving: true))
        )
    }
}

/// The last few turns of the Calendar page. A reference, read while the pages
/// move: SwiftUI keeps the transition a page was drawn with, so a value would
/// still send it the way of the turn before. Each page looks up its own turn,
/// so turning back doesn't flip one that is still sliding away.
final class PageDirection {
    private var turns: [(from: CalendarPage, to: CalendarPage)] = []

    func turn(from current: CalendarPage, to next: CalendarPage) {
        // Far more than can be on their way within one slide.
        turns = turns.suffix(7) + [(current, next)]
    }

    /// The latest turn that took `page` off the screen, or brought it on.
    func change(of page: CalendarPage, leaving: Bool) -> CalendarPage.Change {
        guard let turn = turns.last(where: { (leaving ? $0.from : $0.to) == page }) else { return .crossfade }
        return turn.from.change(to: turn.to)
    }
}

private struct PageMove: ViewModifier, Animatable {
    /// 0 in place, 1 gone.
    var away: CGFloat
    let page: CalendarPage
    let leaving: Bool
    let direction: PageDirection
    let reduceMotion: Bool

    nonisolated var animatableData: CGFloat {
        get { away }
        set { away = newValue }
    }

    func body(content: Content) -> some View {
        let side = Motion.side(of: direction.change(of: page, leaving: leaving), reduceMotion: reduceMotion)
        content
            .modifier(PageOffset(widths: (leaving ? -side : side) * away))
            .opacity(side == 0 ? 1 - away : 1)
    }
}

/// Moves a view sideways by so many of its own widths.
private struct PageOffset: GeometryEffect {
    var widths: CGFloat

    var animatableData: CGFloat {
        get { widths }
        set { widths = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: widths * size.width, y: 0))
    }
}

extension View {
    /// A clock's digits roll over to `time`.
    func rollingDigits(_ time: String) -> some View {
        modifier(RollingDigits(time: time))
    }

    /// Animates what a change of `value` alters in a live detail: the line for
    /// now glides, new events fade in.
    func liveAnimation<Value: Equatable>(_ value: Value) -> some View {
        modifier(LiveAnimation(value: value))
    }
}

private struct RollingDigits: ViewModifier {
    let time: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: time)
    }
}

private struct LiveAnimation<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: value)
    }
}
