import SwiftUI

/// A gust made by a finger across Living sky (#154): streaks go the finger's
/// way, and what the wind already carries that way hurries for a second. Core
/// Animation does it all; no picture is drawn.
struct SkyPush: Equatable {
    /// Which one: each is felt once.
    let count: Int
    let left: Bool
    /// Where the finger went, in the page's points.
    let y: CGFloat
    /// It goes with the wind.
    let helps: Bool
}

private struct SkyPushKey: EnvironmentKey {
    static let defaultValue: SkyPush? = nil
}

extension EnvironmentValues {
    /// The last gust, for everything in the sky below.
    var skyPush: SkyPush? {
        get { self[SkyPushKey.self] }
        set { self[SkyPushKey.self] = newValue }
    }
}

extension CALayer {
    /// Its loops go so much faster from here on, without a jump. A layer that
    /// stands still is left alone.
    func pace(_ factor: Float) {
        guard speed != 0 else { return }
        let now = convertTime(CACurrentMediaTime(), from: nil)
        speed = factor
        timeOffset = now
        beginTime = superlayer?.convertTime(CACurrentMediaTime(), from: nil) ?? CACurrentMediaTime()
    }

    /// Fast, then back to its pace in a few steps, unless cancelled.
    @MainActor func hurry() -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            for (factor, seconds) in [(5, 0.5), (3, 0.4), (1.8, 0.4), (1, 0)] as [(Float, Double)] {
                guard !Task.isCancelled else { return }
                self?.pace(factor)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }
}

/// The streaks: one picture that crosses the page once and is gone.
struct SkyPushStreaks: UIViewRepresentable {
    let tile: HeaderArt.Tile?
    let push: SkyPush?

    func makeUIView(context: Context) -> SkyPushView { SkyPushView() }
    func updateUIView(_ view: SkyPushView, context: Context) { view.show(push, tile: tile) }
}

final class SkyPushView: UIView {
    static let duration: TimeInterval = 1.3
    private var shown: SkyPush?
    /// How many streaks are on their way.
    var crossing: Int { layer.sublayers?.count ?? 0 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    func show(_ push: SkyPush?, tile: HeaderArt.Tile?) {
        guard let push, push != shown, let tile, window != nil else { return }
        shown = push
        let streak = CALayer()
        streak.contents = tile.image
        streak.bounds.size = tile.size
        streak.opacity = 0
        // The picture's lines are at its foot; it is drawn going right.
        let y = push.y - tile.size.height * 0.45
        if push.left { streak.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) }
        let (from, to) = (-tile.size.width / 2, bounds.width + tile.size.width / 2)
        streak.position = CGPoint(x: push.left ? to : from, y: y)
        layer.addSublayer(streak)

        let way = CABasicAnimation(keyPath: "position.x")
        (way.fromValue, way.toValue) = push.left ? (to, from) : (from, to)
        let shade = CAKeyframeAnimation(keyPath: "opacity")
        shade.values = [0, 1, 1, 0]
        shade.keyTimes = [0, 0.2, 0.7, 1]
        let group = CAAnimationGroup()
        group.animations = [way, shade]
        group.duration = Self.duration
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak streak] in streak?.removeFromSuperlayer() }
        streak.add(group, forKey: "gust")
        CATransaction.commit()
    }
}
