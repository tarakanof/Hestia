import HestiaKit
import SwiftUI

/// The windsock beside the wind's figure (#149): `Windsock` in HestiaKit says
/// how its stripes hang, this draws it. An instrument that belongs to the
/// number, never to the landscape. Its colours are the page's.
///
/// One round of it is drawn once per wind, off the main thread, as one picture
/// of many frames; Core Animation goes through them and redraws nothing.
struct WindsockView: View {
    @Environment(\.headerMotion) private var motion
    @Environment(\.headerEffects) private var effects
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    let wind: WeatherWind
    /// Every other stripe; the ones between show what is behind.
    let stripe: Color
    /// The pole and the outlines.
    let line: Color
    var height: CGFloat = 28
    /// Thinner lines, for a page of hairlines.
    var isFine = false

    var body: some View {
        if let sock = Windsock(wind) {
            Group {
                if motion == .snapshot {
                    Canvas { context, _ in
                        context.withCGContext { WindsockArt.draw(sock, at: 0.12, ink: ink, height: height, in: $0) }
                    }
                } else {
                    WindsockFrames(
                        sock: sock, ink: ink, height: height, scale: scale,
                        moves: HeaderScenery.moves(motion, reduceMotion: reduceMotion, savesPower: savesPower, effects: effects)
                    )
                }
            }
            .frame(width: WindsockArt.width(height), height: height)
            // Drawn pointing right; to the left with a wind from the right.
            .scaleEffect(x: wind.blowsLeft == true ? -1 : 1)
            .accessibilityHidden(true)
            .onReceive(
                NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)
            ) { _ in savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }

    private var ink: WindsockArt.Ink { .init(stripe: UIColor(stripe), line: UIColor(line), isFine: isFine) }
}

/// Hestia's own drawing of it, in a box it fits both level and hanging.
enum WindsockArt {
    struct Ink: Equatable, Sendable {
        let stripe: UIColor
        let line: UIColor
        let isFine: Bool
    }

    /// Every frame of a round side by side, `columns` to a row.
    struct Sheet: @unchecked Sendable {
        let image: CGImage
    }

    static let design = CGSize(width: 40, height: 39)
    static let columns = 9
    static let rows = 8
    static var frames: Int { columns * rows }

    static func width(_ height: CGFloat) -> CGFloat { (height * design.width / design.height).rounded() }

    /// The part of the sheet a frame is in, as a layer's `contentsRect`.
    static func place(of frame: Int) -> CGRect {
        let (width, height) = (1 / CGFloat(columns), 1 / CGFloat(rows))
        return CGRect(x: CGFloat(frame % columns) * width, y: CGFloat(frame / columns) * height, width: width, height: height)
    }

    /// Safe on any thread.
    static func sheet(_ sock: Windsock, ink: Ink, height: CGFloat, scale: CGFloat) -> Sheet? {
        // Whole pixels, so no frame shows its neighbour.
        let (wide, high) = (Int((width(height) * scale).rounded()), Int((height * scale).rounded()))
        guard wide > 0, high > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: wide * columns, height: high * rows, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(high * rows))
        context.scaleBy(x: scale, y: -scale)
        for frame in 0..<frames {
            context.saveGState()
            context.translateBy(x: CGFloat(frame % columns * wide) / scale, y: CGFloat(frame / columns * high) / scale)
            context.clip(to: CGRect(x: 0, y: 0, width: CGFloat(wide) / scale, height: CGFloat(high) / scale))
            draw(sock, at: Double(frame) / Double(frames), ink: ink, height: height, in: context)
            context.restoreGState()
        }
        return context.makeImage().map(Sheet.init)
    }

    /// Points right, the pole on the left.
    static func draw(_ sock: Windsock, at moment: Double, ink: Ink, height: CGFloat, in context: CGContext) {
        let unit = height / design.height
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: unit, y: unit)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(ink.line.cgColor)
        context.setLineWidth(ink.isFine ? 1.7 : 2.4)
        context.strokeLineSegments(between: [CGPoint(x: 4, y: 2.5), CGPoint(x: 4, y: 36.5)])

        let angles = sock.angles(at: moment).map { $0 * .pi / 180 }
        let length = 5.6
        // The middle of each ring and the way the cloth goes on from there.
        var rings = [(x: 7.5, y: 8.0, angle: angles[0])]
        for (index, angle) in angles.enumerated() {
            let last = rings[index]
            rings.append((last.x + cos(angle) * length, last.y + sin(angle) * length, angles[min(index + 1, angles.count - 1)]))
        }
        func edge(_ ring: Int, _ side: Double) -> CGPoint {
            let (x, y, angle) = rings[ring]
            let half = (4.6 - Double(ring) * 0.52) * side
            return CGPoint(x: x - sin(angle) * half, y: y + cos(angle) * half)
        }
        context.setLineWidth(ink.isFine ? 0.9 : 1.3)
        for index in angles.indices {
            context.addLines(between: [edge(index, 1), edge(index + 1, 1), edge(index + 1, -1), edge(index, -1)])
            context.closePath()
            context.setFillColor(index.isMultiple(of: 2) ? ink.stripe.cgColor : UIColor.clear.cgColor)
            context.drawPath(using: .fillStroke)
        }
    }
}

private struct WindsockFrames: UIViewRepresentable {
    let sock: Windsock
    let ink: WindsockArt.Ink
    let height: CGFloat
    let scale: CGFloat
    let moves: Bool

    func makeUIView(context: Context) -> WindsockLayerView { WindsockLayerView() }

    func updateUIView(_ view: WindsockLayerView, context: Context) {
        view.show(sock, ink: ink, height: height, scale: scale)
        view.moves = moves
    }

    static func dismantleUIView(_ view: WindsockLayerView, coordinator: ()) { view.stop() }
}

final class WindsockLayerView: UIView {
    private struct Look: Equatable {
        let sock: Windsock
        let ink: WindsockArt.Ink
        let height: CGFloat
        let scale: CGFloat
    }

    private let flag = CALayer()
    private var look: Look?
    private var drawing: Task<Void, Never>?
    /// How many times it was drawn, for tests.
    private(set) var drawn = 0

    var moves = false {
        didSet { if moves != oldValue { applyMotion() } }
    }

    var isMoving: Bool { flag.animation(forKey: Self.key) != nil && flag.speed != 0 }

    private static let key = "blow"

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.addSublayer(flag)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    func show(_ sock: Windsock, ink: WindsockArt.Ink, height: CGFloat, scale: CGFloat) {
        let new = Look(sock: sock, ink: ink, height: height, scale: scale)
        guard new != look else { return }
        // A finger on the weather screen passes many winds: only one it stays
        // on is drawn.
        let settles = look != nil
        look = new
        drawing?.cancel()
        drawing = Task { [weak self] in
            if settles { try? await Task.sleep(nanoseconds: 120_000_000) }
            guard !Task.isCancelled else { return }
            let started = Date()
            let sheet = await Task.detached(priority: .userInitiated) {
                WindsockArt.sheet(sock, ink: ink, height: height, scale: scale)
            }.value
            guard !Task.isCancelled, let self, let sheet else { return }
            self.drawn += 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.flag.contents = sheet.image
            self.flag.contentsRect = WindsockArt.place(of: 0)
            CATransaction.commit()
            self.applyMotion()
            Log.performance.notice("windsock drew in \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s")
        }
    }

    func stop() {
        drawing?.cancel()
        flag.removeAllAnimations()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flag.frame = bounds
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyMotion()
    }

    private func applyMotion() {
        guard moves, window != nil, flag.contents != nil else { return flag.holdStill() }
        if flag.animation(forKey: Self.key) == nil {
            let animation = CAKeyframeAnimation(keyPath: "contentsRect")
            animation.values = (0..<WindsockArt.frames).map { NSValue(cgRect: WindsockArt.place(of: $0)) }
            animation.calculationMode = .discrete
            animation.duration = Windsock.round
            animation.repeatCount = .infinity
            // Kept through the background, where the layer is held still.
            animation.isRemovedOnCompletion = false
            let rate = Float(WindsockArt.frames) / Float(Windsock.round)
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate * 2, preferred: rate)
            flag.add(animation, forKey: Self.key)
        }
        flag.goOn()
    }
}
