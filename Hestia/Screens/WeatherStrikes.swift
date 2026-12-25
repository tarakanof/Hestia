import HestiaKit
import SwiftUI

/// What Core Animation moves on a path of its own (#150): lightning with its
/// flash, and hailstones that bounce. Nothing here runs on a timer.

private struct HeaderStrikesKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Whether the scene may show its bolt and flash.
    var headerStrikes: Bool {
        get { self[HeaderStrikesKey.self] }
        set { self[HeaderStrikesKey.self] = newValue }
    }
}

// MARK: Lightning

/// When the lightning strikes: a long round, so it doesn't feel regular, with
/// ten seconds between strikes on average.
enum Lightning {
    enum Show: Equatable {
        /// Strikes at its times.
        case striking
        /// The bolt stands, without a flash: Reduce Motion and Low Power Mode.
        case standing
        /// Home is covered.
        case hidden
    }

    static let round: TimeInterval = 60
    static let strikes: [TimeInterval] = [2.5, 13, 21.5, 36, 43, 54]
    /// How long a strike takes to die away.
    static let fade: TimeInterval = 0.55
    /// The most of the flash's near white over the sky: a fifth at most.
    static let flash: Float = 0.2

    static func show(_ motion: HeaderMotion, reduceMotion: Bool, savesPower: Bool) -> Show {
        switch motion {
        case .paused: .hidden
        case .snapshot: .standing
        case .live: reduceMotion || savesPower ? .standing : .striking
        }
    }

    /// The opacity through a round: up at once, held for `hold`, then down
    /// once, for every strike in `strikes`.
    static func curve(_ strikes: [TimeInterval], peak: Float, hold: TimeInterval) -> (times: [NSNumber], values: [Float]) {
        var times: [TimeInterval] = [0]
        var values: [Float] = [0]
        for strike in strikes {
            times += [strike - 0.01, strike, strike + hold, strike + fade]
            values += [0, peak, peak, 0]
        }
        times.append(round)
        values.append(0)
        return (times.map { NSNumber(value: $0 / round) }, values)
    }

    /// Where a bolt's picture starts in a header so wide: in the Moon's room,
    /// between the weather text and the people.
    static func left(width: CGFloat, height: CGFloat, inset: CGFloat) -> CGFloat {
        let unit = height / HeaderArt.designHeight
        return width - inset - (HeaderScenery.moonRoom(height: height) + HeaderArt.boltSize.width * unit) / 2
    }
}

/// The flash over the sky and the bolts, two shapes in turn.
final class StrikeView: UIView {
    let flash = CALayer()
    let bolts = [CALayer(), CALayer()]
    private var place = CGPoint.zero
    private var tiles: [HeaderArt.Tile] = []

    var show = Lightning.Show.hidden {
        didSet { if show != oldValue { apply() } }
    }

    var isStriking: Bool { flash.animation(forKey: Self.key) != nil }

    private static let key = "strike"
    /// Above the header lies the safe area, which flashes too.
    private static let above: CGFloat = 120

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for sublayer in [flash] + bolts {
            sublayer.opacity = 0
            layer.addSublayer(sublayer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    func show(_ tiles: [HeaderArt.Tile], at place: CGPoint, color: CGColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flash.backgroundColor = color
        for (bolt, tile) in zip(bolts, tiles) { bolt.contents = tile.image }
        CATransaction.commit()
        (self.tiles, self.place) = (tiles, place)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flash.frame = CGRect(x: 0, y: -Self.above, width: bounds.width, height: bounds.height + Self.above)
        for (bolt, tile) in zip(bolts, tiles) { bolt.frame = CGRect(origin: place, size: tile.size) }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
    }

    private func apply() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        bolts[0].opacity = show == .standing ? 1 : 0
        guard show == .striking, window != nil else {
            for sublayer in [flash] + bolts { sublayer.removeAnimation(forKey: Self.key) }
            return
        }
        guard !isStriking else { return }
        add(Lightning.curve(Lightning.strikes, peak: Lightning.flash, hold: 0), to: flash)
        for (index, bolt) in bolts.enumerated() {
            let own = Lightning.strikes.enumerated().filter { $0.offset % bolts.count == index }.map(\.element)
            add(Lightning.curve(own, peak: 1, hold: 0.2), to: bolt)
        }
    }

    private func add(_ curve: (times: [NSNumber], values: [Float]), to target: CALayer) {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.keyTimes = curve.times
        animation.values = curve.values
        animation.duration = Lightning.round
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 15)
        target.add(animation, forKey: Self.key)
    }
}

struct Strikes: UIViewRepresentable {
    let tiles: [HeaderArt.Tile]
    let place: CGPoint
    let color: CGColor
    let show: Lightning.Show

    func makeUIView(context: Context) -> StrikeView { StrikeView() }

    func updateUIView(_ view: StrikeView, context: Context) {
        view.show(tiles, at: place, color: color)
        view.show = show
    }
}

// MARK: Hail

/// One hailstone's way down, over and over. With a ground it bounces once.
struct Hailstone: Equatable {
    var start: CGPoint
    /// Where it lands, or leaves the picture.
    var landing: CGPoint
    /// How high it comes up again; zero without a ground.
    var bounce: CGFloat
    /// Where it lands the second time.
    var rest: CGPoint
    var duration: TimeInterval
    /// Where in its way it is at first, 0 to 1.
    var phase: Double
    /// Its size, about 1.
    var size: CGFloat

    /// The shares of its way at which it first lands and at which it is
    /// highest again.
    static let lands = 0.62
    static let peaks = 0.81

    var apex: CGPoint { CGPoint(x: (landing.x + rest.x) / 2, y: landing.y - bounce) }

    /// Where it is, `share` of the way: falling faster, rising slower.
    func place(at share: Double) -> CGPoint {
        func between(_ a: CGPoint, _ b: CGPoint, _ along: Double, _ down: Double) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * along, y: a.y + (b.y - a.y) * down)
        }
        if bounce == 0 { return between(start, landing, share, share) }
        if share < Self.lands {
            let part = share / Self.lands
            return between(start, landing, part, part * part)
        }
        if share < Self.peaks {
            let part = (share - Self.lands) / (Self.peaks - Self.lands)
            return between(landing, apex, part, 1 - (1 - part) * (1 - part))
        }
        let part = (share - Self.peaks) / (1 - Self.peaks)
        return between(apex, rest, part, part * part)
    }

    /// Where a header's words end, in its design points: the weather
    /// screens' reach lower than Home's.
    static func words(showsCity: Bool) -> CGFloat { showsCity ? 126 : 140 }

    /// Faint behind the words, full once under them, gone at the end of its
    /// way. `words` in the stone's own points.
    func opacity(at share: Double, words: CGFloat) -> Float {
        let under = min(max((place(at: share).y - words) / 8, 0), 1)
        let left = min(max((1 - share) / 0.07, 0), 1)
        return Float((0.4 + 0.5 * under) * left)
    }

    static func count(width: CGFloat, unit: CGFloat) -> Int { max(Int(width / (19 * unit)), 1) }

    /// The stones of a sky so large; the same every time. `ground` is the
    /// line they bounce off, nil where there is none.
    static func stones(width: CGFloat, height: CGFloat, unit: CGFloat? = nil, ground: CGFloat?, isWindy: Bool, left: Bool) -> [Hailstone] {
        let unit = unit ?? height / HeaderArt.designHeight
        let count = count(width: width, unit: unit)
        let lean: CGFloat = (left ? -1 : 1) * (isWindy ? 44 : 14) * unit
        return (0..<count).map { index in
            // Spread by the golden ratio: no two neighbours fall together.
            func mix(_ step: Double) -> Double { (Double(index) * step).truncatingRemainder(dividingBy: 1) }
            let (a, b, c) = (mix(0.618_034), mix(0.381_966), mix(0.754_878))
            let x = (CGFloat(index) + CGFloat(a)) / CGFloat(count) * width
            let floor = ground.map { $0 + CGFloat(b - 0.5) * 8 * unit } ?? height + 8 * unit
            let landing = CGPoint(x: x + lean, y: floor)
            let bounce = ground == nil ? 0 : (9 + 16 * CGFloat(c)) * unit
            return Hailstone(
                start: CGPoint(x: x, y: -8 * unit), landing: landing, bounce: bounce,
                rest: ground == nil ? landing : CGPoint(x: landing.x + lean * 0.3 + CGFloat(a - 0.5) * 14 * unit, y: floor),
                duration: 0.95 + 0.4 * b, phase: c, size: 0.8 + 0.35 * CGFloat(a)
            )
        }
    }
}

extension Theme {
    /// The line hail bounces off, in the header's design points: Frame's quay
    /// and Paper's ground. Dial has no ground.
    var hailGround: CGFloat? {
        switch self {
        case .frame: HeaderArt.waterline - 2
        case .paper: 152
        case .dial: nil
        }
    }
}

/// The stones as layers of one picture, each on its own way.
final class HailView: UIView {
    private let belt = CALayer()
    private var tile: HeaderArt.Tile?
    private var ground: CGFloat?
    private var words: CGFloat = 0
    private var fixedUnit: CGFloat?
    /// Points for a design point: by the height, unless told.
    private var unit: CGFloat { fixedUnit ?? bounds.height / HeaderArt.designHeight }
    private var isWindy = false
    private var left = false
    private var laid: CGSize = .zero
    private(set) var stones: [Hailstone] = []

    var moves = false {
        didSet { if moves != oldValue { applyMotion() } }
    }

    var isFalling: Bool { belt.sublayers?.first?.animation(forKey: Self.key) != nil && belt.speed != 0 }

    private static let key = "hail"

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        layer.addSublayer(belt)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// `ground` and `words` in the header's design points.
    func show(_ tile: HeaderArt.Tile, unit: CGFloat? = nil, ground: CGFloat?, words: CGFloat, isWindy: Bool, left: Bool) {
        guard self.tile?.image !== tile.image || self.ground != ground || self.words != words || fixedUnit != unit
            || self.isWindy != isWindy || self.left != left
        else { return }
        (self.tile, self.ground, self.words, self.isWindy, self.left) = (tile, ground, words, isWindy, left)
        fixedUnit = unit
        laid = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let tile, bounds.width > 0, bounds.size != laid else { return }
        laid = bounds.size
        let unit = unit
        stones = Hailstone.stones(
            width: bounds.width, height: bounds.height, unit: unit, ground: ground.map { $0 * unit }, isWindy: isWindy, left: left
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        belt.sublayers?.forEach { $0.removeFromSuperlayer() }
        for stone in stones {
            let layer = CALayer()
            layer.contents = tile.image
            layer.bounds.size = CGSize(width: tile.size.width * stone.size, height: tile.size.height * stone.size)
            layer.position = stone.place(at: stone.phase)
            layer.opacity = stone.opacity(at: stone.phase, words: words * unit)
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
        let words = words * unit
        for (layer, stone) in zip(belt.sublayers ?? [], stones) where layer.animation(forKey: Self.key) == nil {
            layer.add(Self.fall(stone, words: words), forKey: Self.key)
        }
        belt.goOn()
    }

    private static func fall(_ stone: Hailstone, words: CGFloat) -> CAAnimationGroup {
        let way = CAKeyframeAnimation(keyPath: "position")
        if stone.bounce == 0 {
            way.values = [stone.start, stone.landing].map { NSValue(cgPoint: $0) }
        } else {
            way.values = [stone.start, stone.landing, stone.apex, stone.rest].map { NSValue(cgPoint: $0) }
            way.keyTimes = [0, Hailstone.lands, Hailstone.peaks, 1].map { NSNumber(value: $0) }
            way.timingFunctions = [.easeIn, .easeOut, .easeIn].map { CAMediaTimingFunction(name: $0) }
        }
        let shade = CAKeyframeAnimation(keyPath: "opacity")
        // By its height, so sampled along the way.
        let shares = (0...40).map { Double($0) / 40 }
        shade.values = shares.map { stone.opacity(at: $0, words: words) }
        shade.keyTimes = shares.map { NSNumber(value: $0) }
        (way.duration, shade.duration) = (stone.duration, stone.duration)
        let group = CAAnimationGroup()
        group.animations = [way, shade]
        group.duration = stone.duration
        group.timeOffset = stone.phase * stone.duration
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
        return group
    }
}

struct Hail: UIViewRepresentable {
    let tile: HeaderArt.Tile
    var unit: CGFloat?
    let ground: CGFloat?
    let words: CGFloat
    let isWindy: Bool
    let left: Bool
    let moves: Bool

    func makeUIView(context: Context) -> HailView { HailView() }

    func updateUIView(_ view: HailView, context: Context) {
        view.show(tile, unit: unit, ground: ground, words: words, isWindy: isWindy, left: left)
        view.moves = moves
    }
}
