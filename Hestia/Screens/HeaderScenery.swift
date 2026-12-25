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
    /// The last Moons, apart: one that comes up or a new phase is a small
    /// picture over the same sky, and pushes no sky out (#149).
    private var moons: [Key] = []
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
        let count = max(keeps, 2)
        let sky = keys.filter { !$0.part.isMoon }
        if recent.last != sky { recent = recent.filter { $0 != sky }.suffix(count - 1) + [sky] }
        if let moon = keys.first(where: \.part.isMoon), moons.last != moon {
            moons = moons.filter { $0 != moon }.suffix(count - 1) + [moon]
        }
        let wanted = recent.reduce(into: Set(moons)) { $0.formUnion($1) }
        tiles = tiles.filter { wanted.contains($0.key) }
    }
}

extension HeaderScene {
    /// Every picture this scene is made of.
    var parts: [HeaderArt.Part] {
        skyParts + [cityPart] + bankLife
    }

    var cityPart: HeaderArt.Part { .city(light, isGrey: isGrey, landscape?.season, snow: landscape?.snowLies == true) }

    /// The same without the city and what grows and smokes in it.
    var skyParts: [HeaderArt.Part] {
        [starsPart, sun.map { _ in .sun(light) }, moonPart, cloudPart(isNear: false), cloudPart(isNear: true),
         gustPart].compactMap { $0 } + extraParts(.frame)
    }

    /// Lightning, fog's banks, what falls, the hailstones and what flies.
    func extraParts(_ theme: Theme) -> [HeaderArt.Part] {
        boltParts(theme) + bankParts(theme) + (theme == .frame ? fallParts : sketchFalls(theme)) + [stonePart(theme)].compactMap { $0 }
            + flyerParts(theme) + [driftPart(theme)].compactMap { $0 }
    }

    func boltParts(_ theme: Theme) -> [HeaderArt.Part] {
        guard lightning else { return [] }
        return (0..<2).map {
            theme == .frame ? .bolt(variant: $0, onDark: palette.isDark) : .sketch(.bolt(theme, variant: $0))
        }
    }

    /// The far banks first. Paper's lines are one layer.
    func bankParts(_ theme: Theme) -> [HeaderArt.Part] {
        guard fog else { return [] }
        return switch theme {
        case .frame: [false, true].map { .banks(light, isGrey: isGrey, isNear: $0) }
        case .paper: [.sketch(.banks(.paper, isNear: true))]
        case .dial: [false, true].map { .sketch(.banks(.dial, isNear: $0)) }
        }
    }

    func stonePart(_ theme: Theme) -> HeaderArt.Part? {
        hail ? theme == .frame ? .hailstone : .sketch(.hailstone(theme)) : nil
    }

    var starsPart: HeaderArt.Part? { light == .night && !isGrey ? .stars : nil }
    var moonPart: HeaderArt.Part? {
        moonStep.map { .moon(step: $0) }
    }
    /// One picture lasts about half a day of the phase.
    var moonStep: Int? { moon.map { Int(($0.phase.elongation / HeaderArt.moonStep).rounded()) } }
    var gustPart: HeaderArt.Part? { isWindy ? .gusts(onDark: palette.isDark) : nil }
    var fallParts: [HeaderArt.Part] {
        (fall?.streams ?? []).map { .fall($0, onDark: palette.isDark, isWindy: isWindy) }
    }

    func cloudPart(isNear: Bool) -> HeaderArt.Part? {
        cloudLevel == 0 ? nil : .clouds(light, isGrey: isGrey, level: cloudLevel, isNear: isNear)
    }

    /// For the log: the light and the sky, no place and no person.
    var summary: String {
        let extra = [
            moon == nil ? nil : "moon", fall?.rawValue, hail ? "hail" : nil, lightning ? "lightning" : nil,
            fog ? "fog" : nil, isWindy ? "wind" : nil, landscape?.season.rawValue, landscape?.snowLies == true ? "snow lies" : nil,
            puffPart == nil ? nil : "smoke", landscape?.flight.map { $0.kind == .driftingSnow ? "drifting snow" : $0.kind.rawValue }, blowsLeft ? "to the left" : nil,
        ].compactMap { $0 }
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
    @Environment(\.headerStrikes) private var strikes
    @Environment(\.headerEffects) private var effects
    @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The scene whose pictures are drawn; the sky's colours don't wait.
    @State private var drawn: HeaderScene?
    /// The scene of now, for a drawing that ends after it has moved on.
    @State private var latest: HeaderScene?
    let scene: HeaderScene
    let height: CGFloat
    /// The weather screen has the sky alone (#146).
    var showsCity = true
    /// How far the Moon's room keeps from the right edge, in points: what lies
    /// there is the page's (#149). Lightning strikes in the same room.
    var moonInset: CGFloat = 0
    /// Paper's and Dial's weather screens have their own drawing (#147); Paper's
    /// Home has the city too (#152).
    var theme = Theme.frame
    /// It runs out into the look's card instead of its page (#148).
    var isOnCard = false
    /// Dial's Home has its own light and no ground (`DialHomeSky`, #153).
    var isDialHome = false
    var store = HeaderArtStore.shared
    /// What the log calls it.
    var name = "header"
    /// A finger may ask for looks faster than they can be drawn: only one it
    /// stays on for this long is.
    var settle: Double = 0

    /// Whether anything may move, whatever is on screen.
    static func moves(_ motion: HeaderMotion, reduceMotion: Bool, savesPower: Bool, effects: WeatherEffects = .all) -> Bool {
        motion == .live && !reduceMotion && !savesPower && effects != .still
    }

    private var isSnapshot: Bool { motion == .snapshot }
    private var moves: Bool { Self.moves(motion, reduceMotion: reduceMotion, savesPower: savesPower, effects: effects) }

    /// Where the Moon's middle is in a header so wide: in a room of its own by
    /// the right edge, up from its left and down on its right.
    static func moonPlace(_ moon: HeaderScene.Moon, width: CGFloat, height: CGFloat, inset: CGFloat) -> CGPoint {
        let unit = height / HeaderArt.designHeight
        // Overhead is near enough from 68 degrees on.
        let up = min(moon.height * 90 / 68, 1)
        return CGPoint(
            x: width - inset - (HeaderArt.moonRadius + (1 - moon.across) * moonTravel) * unit, y: (108 - 64 * up) * unit
        )
    }

    /// How far it goes across in a night, at `designHeight`.
    private static let moonTravel: CGFloat = 44
    /// The room it needs in a header so high.
    static func moonRoom(height: CGFloat) -> CGFloat {
        (2 * HeaderArt.moonRadius + moonTravel) * height / HeaderArt.designHeight
    }

    private func parts(of scene: HeaderScene) -> [HeaderArt.Part] {
        if isDialHome { return scene.dialHomeParts }
        return isPaperHome ? scene.paperHomeParts : theme != .frame ? scene.sketchParts(theme) : showsCity ? scene.parts : scene.skyParts
    }

    /// Paper's city, which stands on its own ground. The header's words bring
    /// their own clear paper.
    private var isPaperHome: Bool { theme == .paper && showsCity }
    /// In design points: where the words end and what hail bounces off.
    private var words: CGFloat { isDialHome ? DialHomeSky.words : isPaperHome ? PaperHomeArt.words : Hailstone.words(showsCity: showsCity) }
    private var hailGround: CGFloat? { isPaperHome ? PaperHomeArt.ground - 2 : theme.hailGround }

    private func forHome(_ part: HeaderArt.Part?) -> HeaderArt.Part? { isPaperHome ? part?.sharp : part }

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

    /// What fades from one look to another.
    private struct Shown: Equatable {
        let parts: [HeaderArt.Part]
        let blowsLeft: Bool
        let landscape: Landscape?
    }

    private func shown(_ scene: HeaderScene) -> Shown {
        Shown(parts: parts(of: scene), blowsLeft: scene.blowsLeft, landscape: scene.landscape)
    }

    var body: some View {
        let scene = scene.shown(with: effects)
        // The sky also fills what lies above the header's safe area.
        LinearGradient(stops: sky, startPoint: .top, endPoint: .bottom)
        .overlay {
            // Its own width: the clouds' strips are far wider than it is.
            GeometryReader { sky in
                ZStack(alignment: .topLeading) {
                    if let shown = isSnapshot ? scene : drawn { pictures(shown, width: sky.size.width) }
                    // Paper's lines and clouds stay faint behind the words, and so
                    // does Dial's downpour where the words stand close to its light.
                    if (theme == .paper && !isPaperHome) || (theme == .dial && isOnCard) {
                        LinearGradient(
                            stops: [.init(color: page.opacity(theme == .paper ? 0.72 : 0.4), location: 0.5), .init(color: page.opacity(0), location: 0.72)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    if !isPaperHome { LinearGradient(stops: fade, startPoint: .top, endPoint: .bottom) }
                }
                .frame(width: sky.size.width, height: height, alignment: .topLeading)
                .frame(height: sky.size.height, alignment: .bottom)
                .onChange(of: movers(scene, width: sky.size.width)) { log($0) }
                .onAppear { log(movers(scene, width: sky.size.width)) }
            }
        }
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: shown(scene))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: Look(parts: parts(of: scene), height: height, scale: scale)) {
            guard !isSnapshot, await store.prepare(
                parts(of: scene), height: height, scale: scale, settle: drawn == nil ? 0 : settle
            ) else { return }
            // The same pictures, but where the Moon and the wind are by now.
            let now = latest.flatMap { parts(of: $0) == parts(of: scene) ? $0 : nil } ?? scene
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { drawn = now }
        }
        .onChange(of: scene) { new in
            latest = new
            // The sun's and the Moon's place and the wind need no new picture.
            guard let old = drawn, parts(of: old) == parts(of: new) else { return }
            withAnimation((old.blowsLeft == new.blowsLeft && old.landscape == new.landscape) || reduceMotion ? nil : .easeInOut(duration: 0.6)) { drawn = new }
        }
        .onChange(of: "\(scene.summary), \(moves ? "moving" : "still")") { log($0) }
        .onAppear { log("\(scene.summary), \(moves ? "moving" : "still")") }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)
        ) { _ in savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
    }

    /// "moves 34 layers: clouds 2, trees 17, …" for the log.
    private func movers(_ scene: HeaderScene, width: CGFloat) -> String {
        let kinds = moves ? scene.movers(theme, showsCity: showsCity, strikes: strikes, width: width, height: height) : []
        let list = kinds.map { "\($0.kind) \($0.layers)" }.joined(separator: ", ")
        return "moves \(kinds.reduce(0) { $0 + $1.layers }) layers\(list.isEmpty ? "" : ": \(list)"), effects \(effects.rawValue)"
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

    @ViewBuilder private func pictures(_ shown: HeaderScene, width: CGFloat) -> some View {
        let unit = height / HeaderArt.designHeight
        if theme != .frame {
            sketch(shown, width: width, unit: unit).transition(.opacity)
        } else {
            drawing(shown, width: width, unit: unit)
        }
    }

    /// Paper's and Dial's sky, in the same places and at the same paces.
    @ViewBuilder private func sketch(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        Group {
            if theme == .paper {
                // One picture repeated: it stands.
                stream(shown.sketchLines, left: false, step: (1, 0), speed: 0, rate: 10)
                    .opacity(shown.sketchLinesOpacity)
                if shown.light == .night, !shown.isGrey {
                    // Home's header is lower, so one picture of them is too short.
                    if isPaperHome { stream(.sketch(.stars), left: false, step: (1, 0), speed: 0, rate: 10) } else { still(.sketch(.stars)) }
                }
            } else if isDialHome {
                stretched(.sketch(.homeGlow(shown.light, level: shown.cloudLevel, fall: shown.fall)), width: width)
                // Repeated: a low header's stars don't reach across.
                stream(shown.starsPart, left: false, step: (1, 0), speed: 0, rate: 10)
            } else {
                still(.sketch(.glow(shown.light, level: shown.cloudLevel, fall: shown.fall)))
                if let part = shown.starsPart { still(part) }
            }
            // Lower than Frame's: Paper's rays reach the top at noon.
            if let sun = shown.sun { placed(.sketch(.sun(theme)), sun: sun, width: width, unit: unit).offset(y: 10 * unit) }
            if let moon = shown.moon, let part = shown.sketchMoon(theme) { placed(part, moon: moon, width: width, unit: unit) }
            stream(forHome(shown.sketchCloud(theme, isNear: false)), left: shown.blowsLeft, step: (1, 0), speed: (1.5 + shown.drift * 0.6) * unit, rate: 10)
            stream(forHome(shown.sketchCloud(theme, isNear: true)), left: shown.blowsLeft, step: (1, 0), speed: (2.5 + shown.drift * 1.2) * unit, rate: 12)
            if isPaperHome {
                still(shown.paperCity).offset(y: PaperHomeArt.cityTop * unit)
                smoke(shown, width: width, unit: unit)
                trees(shown, width: width, unit: unit)
            }
            strike(shown, width: width)
            if shown.fog, isPaperHome {
                // The city fades into the paper; the lines of the banks lie over it.
                LinearGradient(
                    stops: [.init(color: page.opacity(0), location: 0.3), .init(color: page.opacity(0.68), location: 0.8), .init(color: page.opacity(0.5), location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            } else if shown.fog {
                LinearGradient(
                    stops: [
                        .init(color: WeatherLook(theme).mute.opacity(0), location: 0),
                        .init(color: WeatherLook(theme).mute.opacity(theme == .paper ? 0.16 : 0.12), location: 0.75),
                        .init(color: WeatherLook(theme).mute.opacity(0.05), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            banks(shown, unit: unit)
            stream(shown.isWindy ? theme == .paper ? .sketch(.gusts) : .gusts(onDark: true) : nil, left: shown.blowsLeft, step: (1, 0), speed: 95 * unit, rate: 24)
                // Dial's Home: between its lines of words, not through the clock.
                .offset(y: isDialHome ? DialHomeSky.gustDrop : 0)
            falls(shown.sketchFalls(theme), of: shown, unit: unit)
                .opacity(isDialHome ? DialHomeSky.fallStrength : 1)
            hail(shown, width: width, unit: unit)
            flying(shown, width: width, unit: unit)
        }
    }

    /// Low at its ends and high at noon; mid-sky when nobody knows.
    private func placed(_ part: HeaderArt.Part, sun: HeaderScene.Sun, width: CGFloat, unit: CGFloat) -> some View {
        let along = sun.progress ?? 0.5
        // Paper's Home has it where its Moon goes; the others in a fixed place.
        let x = isPaperHome
            ? (width - moonInset - Self.moonRoom(height: height) / 2) / unit + PaperHomeArt.sunTravel * (along - 0.5)
            : 560 + 150 * along
        return still(part)
            .opacity(0.35 + 0.65 * sun.strength)
            .offset(
                x: (x - HeaderArt.sunSize.width / 2) * unit,
                y: (124 - 88 * sin(along * .pi) - HeaderArt.sunSize.height / 2) * unit
            )
    }

    /// It comes up and goes down softly, and a thin cover dims it.
    private func placed(_ part: HeaderArt.Part, moon: HeaderScene.Moon, width: CGFloat, unit: CGFloat) -> some View {
        let place = Self.moonPlace(moon, width: width, height: height, inset: moonInset)
        return still(part)
            .opacity((0.35 + 0.65 * moon.strength) * min(0.25 + moon.height * 15, 1))
            .offset(x: place.x - HeaderArt.sunSize.width / 2 * unit, y: place.y - HeaderArt.sunSize.height / 2 * unit)
    }

    @ViewBuilder private func drawing(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        Group {
            if let part = shown.starsPart { still(part) }
            if let sun = shown.sun { placed(.sun(shown.light), sun: sun, width: width, unit: unit) }
            if let moon = shown.moon, let part = shown.moonPart { placed(part, moon: moon, width: width, unit: unit) }
            stream(shown.cloudPart(isNear: false), left: shown.blowsLeft, step: (1, 0), speed: (1.5 + shown.drift * 0.6) * unit, rate: 10)
            stream(shown.cloudPart(isNear: true), left: shown.blowsLeft, step: (1, 0), speed: (2.5 + shown.drift * 1.2) * unit, rate: 12)
            if showsCity {
                still(shown.cityPart)
                smoke(shown, width: width, unit: unit)
                trees(shown, width: width, unit: unit)
            }
            strike(shown, width: width)
            if shown.fog {
                let mist = shown.palette.mist.color
                LinearGradient(
                    stops: [
                        .init(color: mist.opacity(0.08), location: 0), .init(color: mist.opacity(0.34), location: 0.5),
                        .init(color: mist.opacity(0.62), location: 0.72), .init(color: mist.opacity(0.4), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            banks(shown, unit: unit)
            stream(shown.gustPart, left: shown.blowsLeft, step: (1, 0), speed: 95 * unit, rate: 24)
            falls(shown.fallParts, of: shown, unit: unit)
            hail(shown, width: width, unit: unit)
            flying(shown, width: width, unit: unit)
        }
        .transition(.opacity)
    }

    /// Sleet is two streams: its rain and its snow, each at its own pace.
    @ViewBuilder private func falls(_ parts: [HeaderArt.Part], of shown: HeaderScene, unit: CGFloat) -> some View {
        let kinds = shown.fall?.streams ?? []
        let lean = HeaderArt.lean(isWindy: shown.isWindy)
        ForEach(Array(zip(parts, kinds)), id: \.0) { part, kind in
            stream(part, left: shown.blowsLeft, step: lean, speed: kind.speed * unit, rate: kind == .snow ? 20 : 30)
        }
    }

    /// Fog's banks drift slowly with the wind, the near ones faster.
    @ViewBuilder private func banks(_ shown: HeaderScene, unit: CGFloat) -> some View {
        ForEach(shown.bankParts(theme), id: \.self) { part in
            let pace = part == shown.bankParts(theme).last ? 1.6 : 1
            stream(forHome(part), left: shown.blowsLeft, step: (1, 0), speed: (3 + shown.drift * 1.4) * pace * unit, rate: 10)
        }
    }

    /// What a picture of the landscape is made from, besides its size.
    private struct Life: Hashable {
        let parts: [HeaderArt.Part]
        let landscape: Landscape
        let left: Bool
        let width: CGFloat
        let height: CGFloat
    }

    /// `mirrors`: drawn for a westerly and turned round for the other wind.
    private func sprites(_ life: Life, rate: Float = 15, mirrors: Bool = false, _ make: @escaping () -> [Sprite]) -> some View {
        Sprites(key: life, rate: rate, moves: moves, isSnapshot: isSnapshot, make: make)
            .frame(width: life.width, height: height)
            // Inside the identity, or a turning wind would squash them.
            .scaleEffect(x: mirrors && life.left ? -1 : 1)
            // Another wind fades over: its sprites start elsewhere.
            .id(life)
            .transition(.opacity)
    }

    @ViewBuilder private func trees(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        let parts = isPaperHome ? shown.paperTrees : shown.treeParts
        let tiles = parts.compactMap { tile($0) }
        if let land = shown.landscape, !tiles.isEmpty {
            sprites(Life(parts: parts, landscape: land, left: shown.blowsLeft, width: width, height: height)) {
                SeasonWays.trees(land, bank: .of(theme), left: shown.blowsLeft, width: width, unit: unit, tiles: tiles)
            }
        }
    }

    @ViewBuilder private func smoke(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        if let land = shown.landscape, let part = isPaperHome ? shown.paperCurl : shown.puffPart, let tile = tile(part) {
            sprites(Life(parts: [part], landscape: land, left: shown.blowsLeft, width: width, height: height)) {
                SeasonWays.smoke(land, bank: .of(theme), left: shown.blowsLeft, onDark: shown.palette.isDark, width: width, unit: unit, tile: tile)
            }
        }
    }

    /// Leaves and petals across the sky, or lying snow drifting low.
    @ViewBuilder private func flying(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        let parts = shown.flyerParts(theme)
        let tiles = parts.compactMap { tile($0) }
        if let land = shown.landscape, let flight = land.flight {
            if !tiles.isEmpty {
                sprites(Life(parts: parts, landscape: land, left: shown.blowsLeft, width: width, height: height), rate: 20, mirrors: true) {
                    SeasonWays.flyers(
                        land, flight: flight, words: words, width: width, unit: unit, tiles: tiles
                    )
                }
            }
            stream(shown.driftPart(theme), left: shown.blowsLeft, step: (1, 0), speed: (30 + land.wind * 13) * unit, rate: 24)
                .frame(height: SeasonArt.size(of: .drift(theme, onDark: true)).height * unit, alignment: .top)
                .opacity(0.35 + 0.65 * flight.strength)
                .offset(y: (isPaperHome ? PaperHomeArt.ground - SeasonArt.size(of: .drift(theme, onDark: true)).height : SeasonArt.driftTop) * unit)
        }
    }

    @ViewBuilder private func hail(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        if let part = shown.stonePart(theme), let tile = tile(part) {
            Group {
                if isSnapshot {
                    let ground = hailGround.map { $0 * unit }
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(Hailstone.stones(
                            width: width, height: height, ground: ground, isWindy: shown.isWindy, left: shown.blowsLeft
                        ).enumerated()), id: \.offset) { _, stone in
                            let (place, size) = (stone.place(at: stone.phase), tile.size.width * stone.size)
                            Image(decorative: tile.image, scale: 1)
                                .resizable()
                                .frame(width: size, height: size)
                                .opacity(Double(stone.opacity(at: stone.phase, words: words * unit)))
                                .offset(x: place.x - size / 2, y: place.y - size / 2)
                        }
                    }
                    .frame(width: width, height: height, alignment: .topLeading)
                } else {
                    Hail(
                        tile: tile, ground: hailGround, words: words,
                        isWindy: shown.isWindy, left: shown.blowsLeft, moves: moves
                    )
                }
            }
            .id(part)
            .transition(.opacity)
        }
    }

    @ViewBuilder private func strike(_ shown: HeaderScene, width: CGFloat) -> some View {
        let parts = strikes ? shown.boltParts(theme) : []
        let tiles = parts.compactMap { tile($0) }
        if let first = tiles.first {
            let left = Lightning.left(width: width, height: height, inset: moonInset)
            Group {
                if isSnapshot {
                    Image(decorative: first.image, scale: CGFloat(first.image.width) / first.size.width)
                        .offset(x: left)
                        .frame(width: width, height: height, alignment: .topLeading)
                } else {
                    Strikes(
                        tiles: tiles, left: left, color: (theme == .dial ? HeaderColor(0xC8D7FF) : HeaderColor(0xFFFAE1)).cg(),
                        show: Lightning.show(motion, reduceMotion: reduceMotion || effects == .still, savesPower: savesPower)
                    )
                }
            }
            .id(parts)
            .transition(.opacity)
        }
    }

    /// A soft picture over the whole width.
    @ViewBuilder private func stretched(_ part: HeaderArt.Part, width: CGFloat) -> some View {
        if let tile = tile(part) {
            Image(decorative: tile.image, scale: 1)
                .resizable()
                .frame(width: width, height: height)
                .id(part)
                .transition(.opacity)
        }
    }

    @ViewBuilder private func still(_ part: HeaderArt.Part) -> some View {
        if let tile = tile(part) {
            Image(decorative: tile.image, scale: CGFloat(tile.image.width) / tile.size.width)
                .id(part)
                .transition(.opacity)
        }
    }

    /// Everything is drawn and moves to the right; `left` turns it round, the
    /// lean of the rain and the curl of a gust too.
    @ViewBuilder private func stream(
        _ part: HeaderArt.Part?, left: Bool, step: (across: Int, down: Int), speed: CGFloat, rate: Float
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
                    // As wide as the header, like the moving one: what lies over it keeps its place.
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                } else {
                    TileStream(tile: tile, step: step, speed: speed, rate: rate, moves: moves)
                }
            }
            .scaleEffect(x: left ? -1 : 1)
            .id(Stream(part: part, left: left))
            .transition(.opacity)
        }
    }

    private struct Stream: Hashable {
        let part: HeaderArt.Part
        let left: Bool
    }
}

extension HeaderScene.Fall {
    /// What is drawn and moved for it.
    var streams: [HeaderScene.Fall] { self == .sleet ? [.rain, .snow] : [self] }

    /// Points a second.
    var speed: CGFloat {
        switch self {
        case .drizzle: 240
        case .rain: 400
        case .downpour: 560
        case .snow: 26
        case .sleet: 400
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
            belt.holdStill()
            // Stopped partway through a round: it stands there at the new pace too.
            if phase > 0, belt.animation(forKey: Self.key) == nil { glide(from: phase) }
            return
        }
        if belt.animation(forKey: Self.key) == nil { glide(from: phase) }
        belt.goOn()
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

/// What Core Animation loops stops where it is and goes on from there.
extension CALayer {
    func holdStill() {
        guard speed != 0 else { return }
        let now = convertTime(CACurrentMediaTime(), from: nil)
        speed = 0
        timeOffset = now
    }

    func goOn() {
        guard speed == 0 else { return }
        let stoodAt = timeOffset
        speed = 1
        timeOffset = 0
        beginTime = 0
        beginTime = convertTime(CACurrentMediaTime(), from: nil) - stoodAt
    }
}
