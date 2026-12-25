import HestiaKit
import SwiftUI

/// Whether the header's clouds, rain and snow move.
enum HeaderMotion: Equatable {
    case live
    /// They stand still where they are: something covers Home, or Hestia
    /// isn't in front.
    case paused
    /// For `ImageRenderer`, which draws no UIKit view and waits for nothing.
    case snapshot
}

private struct HeaderMotionKey: EnvironmentKey {
    static let defaultValue = HeaderMotion.live
}

extension EnvironmentValues {
    var headerMotion: HeaderMotion {
        get { self[HeaderMotionKey.self] }
        set { self[HeaderMotionKey.self] = newValue }
    }
}

/// The drawn parts, kept while a header shows them: Glance and Active's Today
/// share them. Each is drawn once, off the main thread.
@MainActor
final class HeaderArtStore {
    static let shared = HeaderArtStore()

    private struct Key: Hashable {
        let part: HeaderArt.Part
        let height: CGFloat
        let scale: CGFloat
    }

    private var tiles: [Key: HeaderArt.Tile] = [:]
    /// The last scenes' parts: two for the fade from one to the other; older
    /// ones are let go (the wall iPad has 2 GB).
    private var recent: [Set<Key>] = []
    private let keeps: Int
    /// How many pictures were drawn so far: a scene that stays draws none.
    private(set) var drawn = 0

    var count: Int { tiles.count }

    /// `keeps`: how many scenes' pictures stay, at least two.
    init(keeps: Int = 2) { self.keeps = keeps }

    func tile(_ part: HeaderArt.Part, height: CGFloat, scale: CGFloat) -> HeaderArt.Tile? {
        tiles[Key(part: part, height: height, scale: scale)]
    }

    /// Draws what is missing of `parts`, after `settle` seconds in which
    /// nobody asked for other ones; false when cancelled meanwhile.
    func prepare(_ parts: [HeaderArt.Part], height: CGFloat, scale: CGFloat, settle: Double = 0) async -> Bool {
        let missing = parts.filter { tile($0, height: height, scale: scale) == nil }
        if !missing.isEmpty {
            if settle > 0 { try? await Task.sleep(nanoseconds: UInt64(settle * 1e9)) }
            guard !Task.isCancelled else { return false }
            let started = Date()
            let made = await Task.detached(priority: .userInitiated) {
                missing.map { ($0, HeaderArt.draw($0, height: height, scale: scale)) }
            }.value
            guard !Task.isCancelled else { return false }
            for (part, tile) in made { tiles[Key(part: part, height: height, scale: scale)] = tile }
            drawn += made.count
            Log.performance.notice("header drew \(made.count, privacy: .public) pictures in \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s")
        }
        keep(Set(parts.map { Key(part: $0, height: height, scale: scale) }))
        return true
    }

    private func keep(_ keys: Set<Key>) {
        if recent.last != keys { recent = recent.filter { $0 != keys }.suffix(max(keeps, 2) - 1) + [keys] }
        let wanted = recent.reduce(into: Set<Key>()) { $0.formUnion($1) }
        tiles = tiles.filter { wanted.contains($0.key) }
    }
}

extension HeaderScene {
    /// Every picture this scene is made of.
    var parts: [HeaderArt.Part] { skyParts + [.city(light, isGrey: isGrey)] }

    /// The same without the city.
    var skyParts: [HeaderArt.Part] {
        [starsPart, sun.map { _ in .sun(light) }, cloudPart(isNear: false), cloudPart(isNear: true),
         gustPart, fallPart].compactMap { $0 }
    }

    var starsPart: HeaderArt.Part? { light == .night && !isGrey ? .stars : nil }
    var gustPart: HeaderArt.Part? { isWindy ? .gusts(onDark: palette.isDark) : nil }
    var fallPart: HeaderArt.Part? { fall.map { .fall($0, onDark: palette.isDark, isWindy: isWindy) } }

    func cloudPart(isNear: Bool) -> HeaderArt.Part? {
        cloudLevel == 0 ? nil : .clouds(light, isGrey: isGrey, level: cloudLevel, isNear: isNear)
    }

    /// For the log: the light and the sky, no place and no person.
    var summary: String {
        let extra = [fall?.rawValue, fog ? "fog" : nil, isWindy ? "wind" : nil].compactMap { $0 }
        return (["\(light.rawValue)", "clouds \(cloudLevel) of 4"] + extra).joined(separator: ", ")
    }
}

/// Belgrade behind Frame's header (#115): the sky in the real light, clouds
/// that go with the wind, the city over the river, and rain or snow, fading
/// into the page. Decoration only. The pictures are drawn once per look and
/// Core Animation moves them, so a moving sky redraws nothing.
struct HeaderScenery: View {
    @Environment(\.headerMotion) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The scene whose pictures are drawn; the sky's colours don't wait.
    @State private var drawn: HeaderScene?
    let scene: HeaderScene
    let height: CGFloat
    /// The weather screen has the sky alone (#146).
    var showsCity = true
    /// Paper's and Dial's weather screens have their own drawing (#147).
    var theme = Theme.frame
    /// It runs out into the look's card instead of its page (#148).
    var isOnCard = false
    var store = HeaderArtStore.shared
    /// What the log calls it.
    var name = "header"
    /// A finger may ask for looks faster than they can be drawn: only one it
    /// stays on for this long is.
    var settle: Double = 0

    /// Whether anything may move, whatever is on screen.
    static func moves(_ motion: HeaderMotion, reduceMotion: Bool, savesPower: Bool) -> Bool {
        motion == .live && !reduceMotion && !savesPower
    }

    private var isSnapshot: Bool { motion == .snapshot }
    private var moves: Bool { Self.moves(motion, reduceMotion: reduceMotion, savesPower: savesPower) }

    private func parts(of scene: HeaderScene) -> [HeaderArt.Part] {
        theme != .frame ? scene.sketchParts(theme) : showsCity ? scene.parts : scene.skyParts
    }

    private var page: Color { isOnCard ? WeatherLook(theme).card : WeatherLook(theme).page }

    /// Frame's sky has colours of its own; the others draw on their page.
    private var sky: [Gradient.Stop] {
        guard theme == .frame else { return [.init(color: page, location: 0)] }
        return zip(scene.palette.sky, [0, 0.42, 0.78]).map { Gradient.Stop(color: $0.color, location: $1) }
    }

    /// Where the picture runs out into the page: under Frame's river, and
    /// gently everywhere else.
    private var fade: [Gradient.Stop] {
        guard theme == .frame else { return [.init(color: page.opacity(0), location: 0.62), .init(color: page, location: 0.97)] }
        return [
            .init(color: page.opacity(0), location: 0.83),
            .init(color: page.opacity(0.82), location: 0.9),
            .init(color: page, location: 0.94),
        ]
    }

    /// What to draw next: a new look, not a new minute.
    private struct Look: Equatable {
        let parts: [HeaderArt.Part]
        let height: CGFloat
        let scale: CGFloat
    }

    var body: some View {
        // The sky also fills what lies above the header's safe area.
        LinearGradient(stops: sky, startPoint: .top, endPoint: .bottom)
        .overlay(alignment: .bottomLeading) {
            ZStack(alignment: .topLeading) {
                if let shown = isSnapshot ? scene : drawn { pictures(shown) }
                // Paper's lines and clouds stay faint behind the words, and so
                // does Dial's downpour where the words stand close to its light.
                if theme == .paper || (theme == .dial && isOnCard) {
                    LinearGradient(
                        stops: [.init(color: page.opacity(theme == .paper ? 0.72 : 0.4), location: 0.5), .init(color: page.opacity(0), location: 0.72)],
                        startPoint: .leading, endPoint: .trailing
                    )
                }
                LinearGradient(stops: fade, startPoint: .top, endPoint: .bottom)
            }
            .frame(height: height)
        }
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: parts(of: scene))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: Look(parts: parts(of: scene), height: height, scale: scale)) {
            guard !isSnapshot, await store.prepare(
                parts(of: scene), height: height, scale: scale, settle: drawn == nil ? 0 : settle
            ) else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { drawn = scene }
        }
        .onChange(of: scene) { new in
            // The sun's place and the wind's speed need no new picture.
            if let shown = drawn, parts(of: shown) == parts(of: new) { drawn = new }
        }
        .onChange(of: "\(scene.summary), \(moves ? "moving" : "still")") { log($0) }
        .onAppear { log("\(scene.summary), \(moves ? "moving" : "still")") }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)
        ) { _ in savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
    }

    private func log(_ line: String) {
        Log.display.notice("\(name, privacy: .public) \(line, privacy: .public)")
    }

    private func tile(_ part: HeaderArt.Part?) -> HeaderArt.Tile? {
        guard let part else { return nil }
        return isSnapshot
            ? HeaderArt.draw(part, height: height, scale: scale)
            : store.tile(part, height: height, scale: scale)
    }

    @ViewBuilder private func pictures(_ shown: HeaderScene) -> some View {
        let unit = height / HeaderArt.designHeight
        if theme != .frame {
            sketch(shown, unit: unit).transition(.opacity)
        } else {
            drawing(shown, unit: unit)
        }
    }

    /// Paper's and Dial's sky, in the same places and at the same paces.
    @ViewBuilder private func sketch(_ shown: HeaderScene, unit: CGFloat) -> some View {
        Group {
            if theme == .paper {
                // One picture repeated: it stands.
                stream(shown.sketchLines, step: (1, 0), speed: 0, rate: 10)
                    .opacity(shown.sketchLinesOpacity)
                if shown.light == .night, !shown.isGrey { still(.sketch(.stars)) }
            } else {
                still(.sketch(.glow(shown.light, level: shown.cloudLevel, fall: shown.fall)))
                if let part = shown.starsPart { still(part) }
            }
            // Lower than Frame's: Paper's rays reach the top at noon.
            if let sun = shown.sun { placed(.sketch(.sun(theme)), sun: sun, unit: unit).offset(y: 10 * unit) }
            stream(shown.sketchCloud(theme, isNear: false), step: (1, 0), speed: (1.5 + shown.drift * 0.6) * unit, rate: 10)
            stream(shown.sketchCloud(theme, isNear: true), step: (1, 0), speed: (2.5 + shown.drift * 1.2) * unit, rate: 12)
            if shown.fog {
                LinearGradient(
                    stops: [
                        .init(color: WeatherLook(theme).mute.opacity(0), location: 0),
                        .init(color: WeatherLook(theme).mute.opacity(theme == .paper ? 0.16 : 0.12), location: 0.75),
                        .init(color: WeatherLook(theme).mute.opacity(0.05), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            stream(shown.isWindy ? theme == .paper ? .sketch(.gusts) : .gusts(onDark: true) : nil, step: (1, 0), speed: 95 * unit, rate: 24)
            let lean = HeaderArt.lean(isWindy: shown.isWindy)
            stream(shown.sketchFall(theme), step: lean, speed: (shown.fall?.speed ?? 0) * unit, rate: shown.fall == .snow ? 20 : 30)
        }
    }

    /// Low at its ends and high at noon; mid-sky when nobody knows.
    private func placed(_ part: HeaderArt.Part, sun: HeaderScene.Sun, unit: CGFloat) -> some View {
        let along = sun.progress ?? 0.5
        return still(part)
            .opacity(0.35 + 0.65 * sun.strength)
            .offset(
                x: (560 + 150 * along - HeaderArt.sunSize.width / 2) * unit,
                y: (124 - 88 * sin(along * .pi) - HeaderArt.sunSize.height / 2) * unit
            )
    }

    @ViewBuilder private func drawing(_ shown: HeaderScene, unit: CGFloat) -> some View {
        Group {
            if let part = shown.starsPart { still(part) }
            if let sun = shown.sun { placed(.sun(shown.light), sun: sun, unit: unit) }
            stream(shown.cloudPart(isNear: false), step: (1, 0), speed: (1.5 + shown.drift * 0.6) * unit, rate: 10)
            stream(shown.cloudPart(isNear: true), step: (1, 0), speed: (2.5 + shown.drift * 1.2) * unit, rate: 12)
            if showsCity { still(.city(shown.light, isGrey: shown.isGrey)) }
            if shown.fog {
                let mist = shown.palette.mist.color
                LinearGradient(
                    stops: [
                        .init(color: mist.opacity(0.1), location: 0), .init(color: mist.opacity(0.45), location: 0.5),
                        .init(color: mist.opacity(0.78), location: 0.72), .init(color: mist.opacity(0.5), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            stream(shown.gustPart, step: (1, 0), speed: 95 * unit, rate: 24)
            let lean = HeaderArt.lean(isWindy: shown.isWindy)
            stream(shown.fallPart, step: lean, speed: (shown.fall?.speed ?? 0) * unit, rate: shown.fall == .snow ? 20 : 30)
        }
        .transition(.opacity)
    }

    @ViewBuilder private func still(_ part: HeaderArt.Part) -> some View {
        if let tile = tile(part) {
            Image(decorative: tile.image, scale: CGFloat(tile.image.width) / tile.size.width)
                .id(part)
                .transition(.opacity)
        }
    }

    @ViewBuilder private func stream(
        _ part: HeaderArt.Part?, step: (across: Int, down: Int), speed: CGFloat, rate: Float
    ) -> some View {
        if let part, let tile = tile(part) {
            Group {
                if isSnapshot {
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { _ in
                            Image(decorative: tile.image, scale: CGFloat(tile.image.width) / tile.size.width)
                        }
                    }
                    .fixedSize()
                } else {
                    TileStream(tile: tile, step: step, speed: speed, rate: rate, moves: moves)
                }
            }
            .id(part)
            .transition(.opacity)
        }
    }
}

private extension HeaderScene.Fall {
    /// Points a second.
    var speed: CGFloat {
        switch self {
        case .drizzle: 240
        case .rain: 400
        case .downpour: 560
        case .snow: 26
        }
    }
}

/// A picture repeated side by side that glides by whole tiles without end.
private struct TileStream: UIViewRepresentable {
    let tile: HeaderArt.Tile
    let step: (across: Int, down: Int)
    let speed: CGFloat
    let rate: Float
    let moves: Bool

    func makeUIView(context: Context) -> TileStreamView { TileStreamView() }

    func updateUIView(_ view: TileStreamView, context: Context) {
        view.show(tile, step: step, speed: speed, rate: rate)
        view.moves = moves
    }
}

/// Core Animation moves the tiles in its own process, at a low frame rate: no
/// work for the main thread. Off screen, or told not to, they stand still.
final class TileStreamView: UIView {
    private let belt = CALayer()
    private var tile: HeaderArt.Tile?
    private var step = (across: 1, down: 0)
    private var speed: CGFloat = 0
    private var rate: Float = 10
    private var cells: (columns: Int, rows: Int) = (0, 0)

    var moves = false {
        didSet { if moves != oldValue { applyMotion() } }
    }

    /// Whether the tiles are gliding now.
    var isGliding: Bool { belt.animation(forKey: Self.key) != nil && belt.speed != 0 }
    /// How far down the picture reaches, in points.
    var reach: CGFloat { belt.sublayers?.map(\.frame.maxY).max() ?? 0 }
    /// The time one round takes.
    private(set) var round: TimeInterval = 0

    private static let key = "glide"

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        belt.anchorPoint = .zero
        layer.addSublayer(belt)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    func show(_ tile: HeaderArt.Tile, step: (across: Int, down: Int), speed: CGFloat, rate: Float) {
        let isNewTile = self.tile?.image !== tile.image || self.step != step
        guard isNewTile || speed != self.speed || rate != self.rate else { return }
        let phase = isNewTile ? 0 : self.phase
        (self.tile, self.step, self.speed, self.rate) = (tile, step, speed, rate)
        if isNewTile {
            cells = (0, 0)
            setNeedsLayout()
        }
        belt.removeAnimation(forKey: Self.key)
        applyMotion(from: phase)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let tile, bounds.width > 0 else { return }
        // Enough tiles for the start of a round and its end.
        let columns = Int((bounds.width / tile.size.width).rounded(.up)) + step.across
        // Clouds and gusts keep to the sky: one row, unless it moves down.
        let rows = step.down == 0 ? 1 : Int((bounds.height / tile.size.height).rounded(.up)) + step.down
        guard cells != (columns, rows) else { return }
        cells = (columns, rows)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        belt.sublayers?.forEach { $0.removeFromSuperlayer() }
        for column in 0..<columns {
            for row in 0..<rows {
                let cell = CALayer()
                cell.contents = tile.image
                cell.frame = CGRect(
                    x: CGFloat(column - step.across) * tile.size.width, y: CGFloat(row - step.down) * tile.size.height,
                    width: tile.size.width, height: tile.size.height
                )
                belt.addSublayer(cell)
            }
        }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyMotion()
    }

    /// How far into the round it is, 0 to 1.
    var phase: Double {
        guard let tile, belt.animation(forKey: Self.key) != nil, let shown = belt.presentation() else { return 0 }
        let distance = CGFloat(step.across) * tile.size.width
        return distance > 0 ? Double(shown.transform.m41 / distance) : 0
    }

    private func applyMotion(from phase: Double = 0) {
        guard moves, window != nil else {
            pause()
            // Stopped partway through a round: it stands there at the new pace too.
            if phase > 0, belt.animation(forKey: Self.key) == nil { glide(from: phase) }
            return
        }
        if belt.animation(forKey: Self.key) == nil { glide(from: phase) }
        guard belt.speed == 0 else { return }
        // Goes on from where it stood.
        let stoodAt = belt.timeOffset
        belt.speed = 1
        belt.timeOffset = 0
        belt.beginTime = 0
        belt.beginTime = belt.convertTime(CACurrentMediaTime(), from: nil) - stoodAt
    }

    private func pause() {
        guard belt.speed != 0 else { return }
        let now = belt.convertTime(CACurrentMediaTime(), from: nil)
        belt.speed = 0
        belt.timeOffset = now
    }

    private func glide(from phase: Double) {
        guard let tile, speed > 0 else { return }
        let (across, down) = (CGFloat(step.across) * tile.size.width, CGFloat(step.down) * tile.size.height)
        round = Double(hypot(across, down) / speed)
        let animation = CABasicAnimation(keyPath: "transform.translation")
        animation.fromValue = CGSize.zero
        animation.toValue = CGSize(width: across, height: down)
        animation.duration = round
        animation.timeOffset = phase * round
        animation.repeatCount = .infinity
        // Kept through the background, where the belt is paused.
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate * 2, preferred: rate)
        belt.add(animation, forKey: Self.key)
    }
}
