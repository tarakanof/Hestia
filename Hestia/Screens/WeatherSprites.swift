import HestiaKit
import SwiftUI

/// Small pictures that each move on a way of their own (#151): trees in the
/// wind, smoke, leaves and petals. Core Animation moves them; without a motion
/// they stand as they are.

/// One small picture and how it moves.
struct Sprite {
    var tile: HeaderArt.Tile
    var size: CGSize
    /// What `position` and the turns are about, in shares of the picture.
    var anchor = CGPoint(x: 0.5, y: 0.5)
    /// As it stands when nothing moves.
    var position: CGPoint
    var opacity = 1.0
    var transform = CGAffineTransform.identity
    /// All of one length, from and to the same look.
    var motions: [CAKeyframeAnimation] = []
    var round: TimeInterval = 1
    /// Where in its round it is at first, 0 to 1.
    var phase = 0.0

    /// Any animation of a sprite, sampled along its round.
    static func motion(_ key: String, _ values: [Any]) -> CAKeyframeAnimation {
        let motion = CAKeyframeAnimation(keyPath: key)
        motion.values = values
        motion.calculationMode = .linear
        return motion
    }

    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: position.x, y: position.y)
        context.concatenate(transform)
        context.setAlpha(opacity)
        // The page's way up, for a picture drawn from the bottom.
        context.translateBy(x: -anchor.x * size.width, y: (1 - anchor.y) * size.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(tile.image, in: CGRect(origin: .zero, size: size))
    }
}

final class SpritesView: UIView {
    private let belt = CALayer()
    private var key: AnyHashable?
    private var rate: Float = 15
    private(set) var sprites: [Sprite] = []

    var moves = false {
        didSet { if moves != oldValue { applyMotion() } }
    }

    fileprivate(set) var push: SkyPush?

    /// A finger's gust, once each.
    func hurry(_ push: SkyPush?) {
        guard push != self.push else { return }
        self.push = push
        if push?.helps == true { belt.hurry() }
    }

    /// How many layers move now.
    var moving: Int {
        belt.speed == 0 ? 0 : (belt.sublayers ?? []).filter { $0.animation(forKey: Self.name) != nil }.count
    }

    private static let name = "way"

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        layer.addSublayer(belt)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Makes the sprites only for another `key`.
    func show(_ key: AnyHashable, rate: Float, _ make: () -> [Sprite]) {
        guard key != self.key else { return }
        (self.key, self.rate, sprites) = (key, rate, make())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        belt.sublayers?.forEach { $0.removeFromSuperlayer() }
        for sprite in sprites {
            let layer = CALayer()
            layer.contents = sprite.tile.image
            layer.anchorPoint = sprite.anchor
            layer.bounds.size = sprite.size
            layer.position = sprite.position
            layer.opacity = Float(sprite.opacity)
            layer.setAffineTransform(sprite.transform)
            belt.addSublayer(layer)
        }
        CATransaction.commit()
        applyMotion()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyMotion()
    }

    private func applyMotion() {
        guard moves, window != nil else {
            belt.holdStill()
            return
        }
        for (layer, sprite) in zip(belt.sublayers ?? [], sprites) where layer.animation(forKey: Self.name) == nil {
            let group = CAAnimationGroup()
            for motion in sprite.motions { motion.duration = sprite.round }
            group.animations = sprite.motions
            group.duration = sprite.round
            group.timeOffset = sprite.phase * sprite.round
            group.repeatCount = .infinity
            // Kept through the background, where the belt is held still.
            group.isRemovedOnCompletion = false
            group.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate * 2, preferred: rate)
            layer.add(group, forKey: Self.name)
        }
        belt.goOn()
    }
}

/// The sprites of one kind over the whole header.
struct Sprites: View {
    /// What they are made from: another one makes them anew.
    let key: AnyHashable
    var rate: Float = 15
    let moves: Bool
    let isSnapshot: Bool
    let make: () -> [Sprite]

    var body: some View {
        if isSnapshot {
            Canvas { context, _ in
                context.withCGContext { context in make().forEach { $0.draw(in: context) } }
            }
        } else {
            Layers(key: key, rate: rate, moves: moves, make: make)
        }
    }

    private struct Layers: UIViewRepresentable {
        let key: AnyHashable
        let rate: Float
        let moves: Bool
        let make: () -> [Sprite]

        func makeUIView(context: Context) -> SpritesView {
            let view = SpritesView()
            view.push = context.environment.skyPush
            return view
        }

        func updateUIView(_ view: SpritesView, context: Context) {
            view.show(key, rate: rate, make)
            view.moves = moves
            view.hurry(context.environment.skyPush)
        }
    }
}

// MARK: The ways

/// Where the landscape's life stands and how `Landscape` moves it. In the
/// header's design points until `unit` scales them.
enum SeasonWays {
    struct TreeSpot {
        let x: CGFloat
        let height: CGFloat
    }

    /// A theme's city: where its trees and smoke stand, and its tree's picture.
    struct Bank {
        let trees: [TreeSpot]
        let foot: CGFloat
        /// The chimneys' tops.
        let chimneys: [CGPoint]
        let treeSize: CGSize
        /// Where a tree stands in its picture, and how high it is there.
        let treeFoot: CGPoint
        let treeHeight: CGFloat
        /// How strong the smoke is at most; nil goes by the light.
        var smoke: Double?

        static let frame = Bank(
            trees: SeasonWays.trees, foot: SeasonWays.foot, chimneys: SeasonWays.chimneys,
            treeSize: SeasonArt.treeSize, treeFoot: SeasonArt.treeFoot, treeHeight: SeasonArt.treeHeight
        )

        /// Dial's Home has no city.
        static func of(_ theme: Theme) -> Bank { theme == .paper ? PaperHomeArt.bank : .frame }
    }

    /// Along Frame's bank, clear of the waterfront, the bridge and the fortress.
    static let trees: [TreeSpot] = [
        (12, 17), (25, 19), (54, 18), (64, 15), (75, 17), (87, 15), (236, 16), (812, 18), (826, 15),
        (884, 20), (900, 16), (962, 18), (1034, 19), (1050, 15), (1120, 18), (1196, 20), (1212, 16),
    ].map { TreeSpot(x: $0.0, height: $0.1) }
    static let foot: CGFloat = 155
    /// The chimneys' tops, as `HeaderArt` draws them: so far from the waterfront
    /// that a storm's smoke fades before it.
    static let chimneys: [CGPoint] = [CGPoint(x: 40, y: 135), CGPoint(x: 270, y: 131), CGPoint(x: 858, y: 135)]
    static let puffs = 5
    /// The most leaves or petals over a header 1024 points wide.
    static let mostFlyers = 16

    private static func spots(_ bank: Bank, width: CGFloat, unit: CGFloat) -> [TreeSpot] { bank.trees.filter { $0.x * unit < width } }
    private static func stacks(_ bank: Bank, width: CGFloat, unit: CGFloat) -> [CGPoint] { bank.chimneys.filter { $0.x * unit < width } }

    static func treeCount(_ bank: Bank = .frame, width: CGFloat, unit: CGFloat) -> Int { spots(bank, width: width, unit: unit).count }
    static func puffCount(_ bank: Bank = .frame, width: CGFloat, unit: CGFloat) -> Int { stacks(bank, width: width, unit: unit).count * puffs }
    static func flyerCount(_ flight: Flight, width: CGFloat, unit: CGFloat) -> Int {
        max(Int((flight.strength * Double(mostFlyers) * width / (1024 * unit)).rounded()), 3)
    }

    /// A share of 0 to 1 for each index, spread without a pattern.
    private static func mix(_ index: Int, _ step: Double) -> Double { (Double(index) * step + 0.37).truncatingRemainder(dividingBy: 1) }

    static func trees(_ land: Landscape, bank: Bank = .frame, left: Bool, width: CGFloat, unit: CGFloat, tiles: [HeaderArt.Tile]) -> [Sprite] {
        guard !tiles.isEmpty else { return [] }
        return spots(bank, width: width, unit: unit).enumerated().map { index, spot in
            let grow = spot.height / bank.treeHeight * unit
            func bent(_ swing: Double) -> CGAffineTransform {
                let lean = (land.lean + land.sway * swing) * (left ? -1 : 1)
                // Its foot stays: the higher, the further over.
                return CGAffineTransform(a: 1, b: 0, c: -lean, d: 1, tx: 0, ty: 0)
            }
            let swings = (0...12).map { sin(Double($0) / 12 * 2 * .pi) }
            return Sprite(
                tile: tiles[index % tiles.count],
                size: CGSize(width: bank.treeSize.width * grow, height: bank.treeSize.height * grow),
                anchor: CGPoint(x: bank.treeFoot.x / bank.treeSize.width, y: bank.treeFoot.y / bank.treeSize.height),
                position: CGPoint(x: spot.x * unit, y: bank.foot * unit), transform: bent(0),
                motions: [Sprite.motion("transform", swings.map { NSValue(caTransform3D: CATransform3DMakeAffineTransform(bent($0))) })],
                // Quicker in a strong wind, and no two together.
                round: (5 - min(land.wind, 15) * 0.18) * (0.85 + 0.3 * mix(index, 0.618_034)), phase: mix(index, 0.381_966)
            )
        }
    }

    static func smoke(_ land: Landscape, bank: Bank = .frame, left: Bool, onDark: Bool, width: CGFloat, unit: CGFloat, tile: HeaderArt.Tile) -> [Sprite] {
        let angle = land.smokeTilt * .pi / 2
        let side: Double = left ? -1 : 1
        let peak = (bank.smoke ?? (onDark ? 0.42 : 0.5)) * land.smoke
        return stacks(bank, width: width, unit: unit).enumerated().flatMap { stack, top in
            (0..<puffs).map { index -> Sprite in
                let wander = mix(index + stack * puffs, 0.618_034) - 0.5
                /// Up out of the chimney, then over with the wind.
                func place(_ age: Double) -> CGPoint {
                    let far = 40 * age
                    return CGPoint(
                        x: (top.x + side * (sin(angle) * far * (0.55 + 0.45 * age) * 1.5 + wander * 5 * age)) * unit,
                        y: (top.y - 1 - cos(angle) * far - 2.5 * sqrt(age)) * unit
                    )
                }
                func size(_ age: Double) -> Double { 0.24 + age * (0.72 + wander * 0.3) }
                func shade(_ age: Double) -> Double { peak * min(age * 9, 1) * pow(1 - age, 1.2) }
                let ages = (0...10).map { Double($0) / 10 }
                let phase = (Double(index) / Double(puffs) + Double(stack) * 0.37).truncatingRemainder(dividingBy: 1)
                return Sprite(
                    tile: tile, size: CGSize(width: 16 * unit, height: 16 * unit),
                    position: place(phase), opacity: shade(phase), transform: CGAffineTransform(scaleX: size(phase), y: size(phase)),
                    motions: [
                        Sprite.motion("position", ages.map { NSValue(cgPoint: place($0)) }),
                        Sprite.motion("transform.scale", ages.map { NSNumber(value: size($0)) }),
                        Sprite.motion("opacity", ages.map { NSNumber(value: shade($0)) }),
                    ],
                    round: 8 / (1 + land.wind * 0.11), phase: phase
                )
            }
        }
    }

    /// Leaves and petals, all going right; every other one low, under the
    /// words, which end at `words`; behind them they are faint. `low`: how far
    /// down the lower ones spread.
    static func flyers(_ land: Landscape, flight: Flight, words: CGFloat, low: CGFloat = 14, width: CGFloat, unit: CGFloat, tiles: [HeaderArt.Tile]) -> [Sprite] {
        guard !tiles.isEmpty else { return [] }
        return (0..<flyerCount(flight, width: width, unit: unit)).map { index in
            let (a, b, c) = (mix(index, 0.618_034), mix(index, 0.754_878), mix(index, 0.569_840))
            let size = 0.5 + 0.3 * a
            let lane = index.isMultiple(of: 2) ? words + 6 + low * b : 12 + (words - 24) * b
            let swing = index.isMultiple(of: 2) ? 5.0 : 11
            func place(_ share: Double) -> CGPoint {
                let bob = sin(share * 2 * .pi * 3 + a * 6) + 0.4 * sin(share * 2 * .pi * 7 + b * 6)
                return CGPoint(x: -14 * unit + (width + 28 * unit) * share, y: (lane + bob * swing / 1.4) * unit)
            }
            func shade(_ share: Double) -> Double {
                0.42 + 0.53 * min(max((place(share).y / unit - words) / 6 + 0.5, 0), 1)
            }
            let turns = (2 + (c * 4).rounded()) * (index % 3 == 0 ? -1 : 1)
            func turn(_ share: Double) -> Double { (share * turns + b) * 2 * .pi }
            // Seen on its edge now and then, as it tumbles.
            func flat(_ share: Double) -> Double { 0.38 + 0.62 * abs(cos(share * .pi * 9 + a * 3)) }
            let shares = (0...48).map { Double($0) / 48 }
            let phase = c
            return Sprite(
                // Every colour both high and low.
                tile: tiles[(index + index / 2) % tiles.count], size: CGSize(width: 18 * size * unit, height: 18 * size * unit),
                position: place(phase), opacity: shade(phase),
                transform: CGAffineTransform(rotationAngle: turn(phase)).scaledBy(x: 1, y: flat(phase)),
                motions: [
                    Sprite.motion("position", shares.map { NSValue(cgPoint: place($0)) }),
                    Sprite.motion("transform.rotation.z", [turn(0), turn(1)].map { NSNumber(value: $0) }),
                    Sprite.motion("transform.scale.y", shares.map { NSNumber(value: flat($0)) }),
                    Sprite.motion("opacity", shares.map { NSNumber(value: shade($0)) }),
                ],
                round: Double(width / unit + 28) / ((18 + land.wind * 11) * (0.75 + 0.5 * a)), phase: phase
            )
        }
    }
}

// MARK: The Effects setting

private struct HeaderEffectsKey: EnvironmentKey {
    static let defaultValue = WeatherEffects.all
}

extension EnvironmentValues {
    /// Settings › Weather › Effects, for every sky and windsock below.
    var headerEffects: WeatherEffects {
        get { self[HeaderEffectsKey.self] }
        set { self[HeaderEffectsKey.self] = newValue }
    }
}

extension View {
    /// Calm has no bolt and no flash either.
    func weatherEffects(_ effects: WeatherEffects) -> some View {
        environment(\.headerEffects, effects).environment(\.headerStrikes, effects != .calm)
    }
}

extension HeaderScene {
    /// The layers Core Animation moves for this scene, by kind, for the log:
    /// what each picture costs all day (#151).
    func movers(
        _ theme: Theme, showsCity: Bool, strikes: Bool, width: CGFloat, height: CGFloat, stage: LivingStage? = nil
    ) -> [(kind: String, layers: Int)] {
        let unit = stage?.air ?? height / HeaderArt.designHeight
        let city = stage?.city ?? unit
        let cityWidth = width + (stage?.cityStart ?? 0) * city
        let flight = landscape?.flight
        return [
            ("clouds", cloudLevel == 0 ? 0 : 2),
            ("lightning", lightning && strikes ? 3 : 0),
            ("fog", bankParts(theme).count),
            ("gusts", isWindy ? 1 : 0),
            ("falling", fall?.streams.count ?? 0),
            ("hail", hail ? Hailstone.count(width: width, unit: unit) : 0),
            ("trees", showsCity && landscape != nil ? SeasonWays.treeCount(.of(theme), width: cityWidth, unit: city) : 0),
            ("smoke", showsCity && puffPart != nil ? SeasonWays.puffCount(.of(theme), width: cityWidth, unit: city) : 0),
            (flight?.kind == .petals ? "petals" : "leaves", flyerParts(theme).isEmpty ? 0 : flight.map { SeasonWays.flyerCount($0, width: width, unit: unit) } ?? 0),
            ("drifting snow", driftPart(theme) == nil ? 0 : 1),
        ].filter { $0.1 > 0 }
    }
}
