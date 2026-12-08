import UIKit

/// Sets the screen brightness while Hestia is in front, and gives the previous
/// level back when it isn't: iPadOS would otherwise keep a dimmed Night level.
@MainActor
final class ScreenBrightness {
    private let read: () -> CGFloat
    private let write: (CGFloat) -> Void
    private var original: CGFloat?

    init(
        read: @escaping () -> CGFloat = { UIScreen.main.brightness },
        write: @escaping (CGFloat) -> Void = { UIScreen.main.brightness = $0 }
    ) {
        self.read = read
        self.write = write
    }

    /// `nil` restores the level from before Hestia changed it.
    func set(_ level: Double?) {
        if let level {
            if original == nil {
                original = read()
            }
            write(CGFloat(level))
        } else if let previous = original {
            write(previous)
            original = nil
        }
    }
}
