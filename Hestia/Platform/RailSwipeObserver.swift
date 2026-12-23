import HestiaKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Watches the window for the swipes that open and close Frame's rail (#106).
/// It leaves every other touch to the view under the finger; one it takes is
/// cancelled there, so a swipe never also presses a button.
struct RailSwipeObserver: UIViewRepresentable {
    /// What a finger landing at a point of so wide a window may do; nil for a
    /// touch that is the page's.
    let swipe: @MainActor (CGPoint, CGFloat) -> RailSwipe?
    let swiped: @MainActor (RailSwipe.Verdict) -> Void

    func makeUIView(context: Context) -> RailSwipeView {
        RailSwipeView(swipe: swipe, swiped: swiped)
    }

    func updateUIView(_ view: RailSwipeView, context: Context) {
        view.recognizer.swipe = swipe
        view.recognizer.swiped = swiped
    }
}

/// Invisible view that attaches the recognizer to whatever window it is in.
final class RailSwipeView: UIView {
    let recognizer: RailSwipeRecognizer

    init(
        swipe: @escaping @MainActor (CGPoint, CGFloat) -> RailSwipe?,
        swiped: @escaping @MainActor (RailSwipe.Verdict) -> Void
    ) {
        recognizer = RailSwipeRecognizer(swipe: swipe, swiped: swiped)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        recognizer.view?.removeGestureRecognizer(recognizer)
        window?.addGestureRecognizer(recognizer)
    }
}

/// Follows the first finger of a touch; the judging is `RailSwipe`'s.
final class RailSwipeRecognizer: UIGestureRecognizer {
    var swipe: @MainActor (CGPoint, CGFloat) -> RailSwipe?
    var swiped: @MainActor (RailSwipe.Verdict) -> Void
    private var finger: UITouch?
    private var followed: RailSwipe?

    init(
        swipe: @escaping @MainActor (CGPoint, CGFloat) -> RailSwipe?,
        swiped: @escaping @MainActor (RailSwipe.Verdict) -> Void
    ) {
        self.swipe = swipe
        self.swiped = swiped
        super.init(target: nil, action: nil)
        delaysTouchesEnded = false
    }

    /// A scroll view under the finger starts sooner than a swipe is sure.
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, let touch = touches.first, let view else { return }
        finger = touch
        followed = swipe(touch.location(in: view), view.bounds.width)
        if followed == nil { state = .failed }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let finger, touches.contains(finger) else { return }
        let point = finger.location(in: view)
        switch followed?.move(to: RailPoint(x: point.x, y: point.y)) {
        case .open: take(.open)
        case .close: take(.close)
        case .failed, nil: state = .failed
        case .undecided: break
        }
    }

    private func take(_ verdict: RailSwipe.Verdict) {
        state = .began
        swiped(verdict)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        finger = nil
        followed = nil
    }
}
