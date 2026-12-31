import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Reports every touch anywhere in the window, without taking it away from the
/// view under the finger.
struct TouchObserver: UIViewRepresentable {
    /// Where the finger landed, in the window's (SwiftUI's global) coordinates.
    let onTouch: @MainActor (CGPoint) -> Void

    func makeUIView(context: Context) -> WindowRecognizerView<AnyTouchRecognizer> {
        WindowRecognizerView(AnyTouchRecognizer(onTouch: onTouch))
    }

    func updateUIView(_ view: WindowRecognizerView<AnyTouchRecognizer>, context: Context) {
        view.recognizer.onTouch = onTouch
    }
}

/// Invisible view that attaches the recognizer to whatever window it is in.
final class WindowRecognizerView<Recognizer: UIGestureRecognizer>: UIView {
    let recognizer: Recognizer

    init(_ recognizer: Recognizer) {
        self.recognizer = recognizer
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

/// Fails as soon as a touch begins, so it never competes with other gestures.
final class AnyTouchRecognizer: UIGestureRecognizer {
    var onTouch: @MainActor (CGPoint) -> Void

    init(onTouch: @escaping @MainActor (CGPoint) -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch(touches.first?.location(in: view) ?? .zero)
        state = .failed
    }
}
