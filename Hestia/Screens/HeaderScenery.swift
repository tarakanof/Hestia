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

    private typealias Key = HeaderArt.Picture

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
    /// What they take, for the log.
    var bytes: Int { tiles.values.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height } }

    /// `keeps`: how many scenes' pictures stay, at least two.
    init(keeps: Int = 2) { self.keeps = keeps }

    func tile(_ picture: HeaderArt.Picture) -> HeaderArt.Tile? { tiles[picture] }

    func prepare(_ parts: [HeaderArt.Part], height: CGFloat, scale: CGFloat, settle: Double = 0) async -> Bool {
        await prepare(parts.map { HeaderArt.picture($0, height: height, scale: scale) }, settle: settle)
    }

    /// Draws what is missing of `pictures`, after `settle` seconds in which
    /// nobody asked for other ones; false when cancelled meanwhile.
    func prepare(_ pictures: [HeaderArt.Picture], settle: Double = 0) async -> Bool {
        let missing = pictures.filter { tiles[$0] == nil }
        if !missing.isEmpty {
            if settle > 0 { try? await Task.sleep(nanoseconds: UInt64(settle * 1e9)) }
            guard !Task.isCancelled else { return false }
            let started = Date()
            let made = await Task.detached(priority: .userInitiated) {
                missing.map { ($0, HeaderArt.draw($0)) }
            }.value
            guard !Task.isCancelled else { return false }
            for (picture, tile) in made { tiles[picture] = tile }
            drawn += made.count
            Log.performance.notice("header drew \(made.count, privacy: .public) pictures in \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s, \(Double(self.bytes) / 1e6, format: .fixed(precision: 1), privacy: .public) MB kept")
        }
        keep(Set(pictures))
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
    @State private var drawn: Drawn?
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
    /// Dial's Home has its own light and its city after dark (`DialHomeSky`, #153).
    var isDialHome = false
    /// Paper's city against the rest of the header: smaller where the words
    /// reach lower than on Home.
    var cityScale: CGFloat = 1
    /// How much of the river shows under Paper's city, in points.
    var riverHeight = PaperHomeArt.river
    /// Over a whole screen, `height` high, instead of a header (#154).
    var stage: LivingStage?
    var store = HeaderArtStore.shared
    /// What the log calls it.
    var name = "header"
    /// A finger may ask for looks faster than they can be drawn: only one it
    /// stays on for this long is.
    var settle: Double = 0
    /// Drawn between the sky and the city, in the stage's points: Living sky's
    /// sun and Moon (#171). It moves on its own, so no fade is its own.
    var behindCity: AnyView?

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

    /// Where the sun's middle is on Paper's Home: in the Moon's room, all its
    /// rays clear of what is on the right.
    static func paperSun(along: Double, width: CGFloat, height: CGFloat, inset: CGFloat) -> CGFloat {
        let unit = height / HeaderArt.designHeight
        return width - inset - (PaperHomeArt.sunRadius + PaperHomeArt.sunTravel * (1 - along)) * unit
    }

    /// How far it goes across in a night, at `designHeight`.
    private static let moonTravel: CGFloat = 44
    /// The room it needs in a header so high.
    static func moonRoom(height: CGFloat) -> CGFloat {
        (2 * HeaderArt.moonRadius + moonTravel) * height / HeaderArt.designHeight
    }

    private func parts(of scene: HeaderScene) -> [HeaderArt.Part] {
        if stage != nil { return scene.livingParts(theme) }
        if isDialHome { return scene.dialHomeParts }
        return isPaperHome ? scene.paperHomeParts : theme != .frame ? scene.sketchParts(theme) : showsCity ? scene.parts : scene.skyParts
    }

    /// Paper's city, which stands on its own ground. The header's words are
    /// read straight over the drawing, so its lines stay pale.
    private var isPaperHome: Bool { theme == .paper && showsCity }
    /// In design points: where the words end and what hail bounces off.
    private var words: CGFloat { if let stage { return stage.words / stage.air }
        return isDialHome ? DialHomeSky.words : isPaperHome ? PaperHomeArt.words : Hailstone.words(showsCity: showsCity) }
    private var hailGround: CGFloat? { if let stage { return stage.hailGround.map { $0 / stage.air } }
        return isDialHome ? Theme.frame.hailGround : isPaperHome ? PaperHomeArt.ground - 2 : theme.hailGround }

    private func forHome(_ part: HeaderArt.Part?) -> HeaderArt.Part? { isPaperHome && stage == nil ? part?.sharp : part }

    private func picture(_ part: HeaderArt.Part) -> HeaderArt.Picture {
        stage?.picture(part, scale: scale) ?? HeaderArt.picture(part, height: height * share(part), scale: scale)
    }
    private func pictures(of scene: HeaderScene) -> [HeaderArt.Picture] { parts(of: scene).map(picture) }
    /// Points for one of the part's design points, and how far down it is.
    private func unit(_ part: HeaderArt.Part?) -> CGFloat {
        guard let part, let stage else { return height * share(part) / HeaderArt.designHeight }
        return stage.unit(part)
    }
    private func drop(_ part: HeaderArt.Part?) -> CGFloat {
        guard let part else { return 0 }
        if let stage { return stage.offset(part) }
        // The river hangs from the bank, the rest stands on it.
        if case .paperHome(.water) = part { return 0 }
        return height * (1 - share(part))
    }
    /// `cityScale` for the city and what belongs to it.
    private func share(_ part: HeaderArt.Part?) -> CGFloat {
        switch part {
        case .paperHome(.sharp): 1
        case .paperHome: cityScale
        default: 1
        }
    }
    /// How much of the city lies off the page's left edge, in points.
    private var cityShift: CGFloat { stage.map { $0.cityStart * $0.city } ?? 0 }

    private var page: Color { isOnCard ? WeatherLook(theme).card : WeatherLook(theme).page }

    /// Frame's sky has colours of its own; the others draw on their page.
    private var sky: [Gradient.Stop] {
        guard theme == .frame else { return [.init(color: page, location: 0)] }
        return zip(scene.palette.sky, [0, 0.42, 0.78]).map { Gradient.Stop(color: $0.color, location: $1) }
    }

    /// Where the picture runs out into the page: under Frame's river, and
    /// gently everywhere else.
    private var fade: [Gradient.Stop] {
        guard theme == .frame || isDialHome else { return [.init(color: page.opacity(0), location: 0.62), .init(color: page, location: 0.97)] }
        return [
            .init(color: page.opacity(0), location: 0.83),
            .init(color: page.opacity(0.82), location: 0.9),
            .init(color: page, location: 0.94),
        ]
    }

    /// A scene and its pictures: another theme draws the same scene, and only
    /// its pictures tell SwiftUI to show them.
    private struct Drawn: Equatable {
        var scene: HeaderScene
        let pictures: [HeaderArt.Picture]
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
                    if let shown = isSnapshot ? scene : drawn?.scene { pictures(shown, width: sky.size.width) }
                    // Dial's downpour stays faint where the words stand close to its
                    // light. Paper's sky is as strong behind the words as beside
                    // them: a paler patch there looks like a hole.
                    if theme == .dial, isOnCard {
                        LinearGradient(
                            stops: [.init(color: page.opacity(0.4), location: 0.5), .init(color: page.opacity(0), location: 0.72)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    if !isPaperHome, stage == nil { LinearGradient(stops: fade, startPoint: .top, endPoint: .bottom) }
                }
                .frame(width: sky.size.width, height: height, alignment: .topLeading)
                .offset(y: stage?.top ?? 0)
                .frame(height: sky.size.height, alignment: stage == nil ? .bottom : .top)
                .onChange(of: movers(scene, width: sky.size.width)) { log($0) }
                .onAppear { log(movers(scene, width: sky.size.width)) }
            }
        }
        .clipped()
        .overlay(alignment: .bottomLeading) {
            if isPaperHome, stage == nil, let shown = isSnapshot ? scene : drawn?.scene { river(shown) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: shown(scene))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // What to draw next: a new look, not a new minute.
        .task(id: pictures(of: scene)) {
            let pictures = pictures(of: scene)
            guard !isSnapshot, await store.prepare(pictures, settle: drawn == nil ? 0 : settle) else { return }
            // The same pictures, but where the Moon and the wind are by now.
            let now = latest.flatMap { parts(of: $0) == parts(of: scene) ? $0 : nil } ?? scene
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { drawn = Drawn(scene: now, pictures: pictures) }
        }
        .onChange(of: scene) { new in
            latest = new
            // The sun's and the Moon's place and the wind need no new picture.
            guard let old = drawn?.scene, parts(of: old) == parts(of: new) else { return }
            withAnimation((old.blowsLeft == new.blowsLeft && old.landscape == new.landscape) || reduceMotion ? nil : .easeInOut(duration: 0.6)) { drawn?.scene = new }
        }
        .onChange(of: "\(scene.summary), \(moves ? "moving" : "still")") { log($0) }
        .onAppear { log("\(scene.summary), \(moves ? "moving" : "still")") }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)
        ) { _ in savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
    }

    /// "moves 34 layers: clouds 2, trees 17, …" for the log.
    private func movers(_ scene: HeaderScene, width: CGFloat) -> String {
        let kinds = moves ? scene.movers(theme, showsCity: showsCity, strikes: strikes, width: width, height: height, stage: stage) : []
        let list = kinds.map { "\($0.kind) \($0.layers)" }.joined(separator: ", ")
        return "moves \(kinds.reduce(0) { $0 + $1.layers }) layers\(list.isEmpty ? "" : ": \(list)"), effects \(effects.rawValue)"
    }

    private func log(_ line: String) {
        Log.display.notice("\(name, privacy: .public) \(line, privacy: .public)")
    }

    private func tile(_ part: HeaderArt.Part?) -> HeaderArt.Tile? {
        guard let part else { return nil }
        return isSnapshot ? HeaderArt.draw(picture(part)) : store.tile(picture(part))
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
            if let stage {
                if theme == .paper {
                    stream(.sketch(.skyLines(dark: shown.sketchDark)), left: false, step: (0, 1), speed: 0, rate: 10)
                        .opacity(shown.sketchLinesOpacity)
                    if shown.light == .night, !shown.isGrey { stars(.sketch(.stars), stage) }
                } else {
                    stretched(.sketch(.skyGlow(shown.light, level: shown.cloudLevel, fall: shown.fall)), width: width)
                    if let part = shown.starsPart { stars(part, stage) }
                }
            } else if theme == .paper {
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
            if stage == nil, let sun = shown.sun { placed(.sketch(.sun(theme)), sun: sun, width: width, unit: unit).offset(y: 10 * unit) }
            if stage == nil, let moon = shown.moon, let part = shown.sketchMoon(theme) { placed(part, moon: moon, width: width, unit: unit) }
            stream(forHome(shown.sketchCloud(theme, isNear: false)), left: shown.blowsLeft, step: (1, 0), speed: 1.5 + shown.drift * 0.6, rate: 10)
            stream(forHome(shown.sketchCloud(theme, isNear: true)), left: shown.blowsLeft, step: (1, 0), speed: 2.5 + shown.drift * 1.2, rate: 12)
            if isPaperHome {
                between(width: width)
                still(shown.paperCity).offset(y: stage == nil ? PaperHomeArt.cityTop * self.unit(shown.paperCity) : 0)
                smoke(shown, width: width, unit: unit)
                trees(shown, width: width, unit: unit)
            } else if isDialHome {
                still(shown.dialCity)
                smoke(shown, width: width, unit: unit)
                trees(shown, width: width, unit: unit)
            }
            strike(shown, width: width)
            if shown.fog, isPaperHome {
                // The city fades into the paper; the lines of the banks lie over it.
                LinearGradient(
                    stops: [.init(color: page.opacity(0), location: 0.3), .init(color: page.opacity(0.68), location: 0.8), .init(color: page.opacity(0.5), location: 1)],
                    startPoint: .top, endPoint: UnitPoint(x: 0.5, y: (stage?.ground ?? height) / height)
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
            banks(shown)
            stream(shown.isWindy ? theme == .paper ? .sketch(.gusts) : .gusts(onDark: true) : nil, left: shown.blowsLeft, step: (1, 0), speed: 95, rate: 24)
                // Dial's Home: between its lines of words, not through the clock.
                .offset(y: isDialHome ? DialHomeSky.gustDrop : 0)
            falls(shown.sketchFalls(theme), of: shown)
                .opacity(isDialHome || (stage != nil && theme == .dial) ? DialHomeSky.fallStrength : 1)
            hail(shown, width: width, unit: unit)
            flying(shown, width: width, unit: unit)
            // Paper's days and hours stand on clear paper under the city, past the river.
            if let stage, theme == .paper {
                page.frame(height: max(height - stage.ground, 0)).offset(y: stage.ground)
                still(shown.paperWater)
            }
        }
    }

    /// Under Paper's bank, gone before what comes below: on Home the date.
    private func river(_ shown: HeaderScene) -> some View {
        Color.clear
            .overlay(alignment: .topLeading) { still(shown.paperWater) }
            .overlay { LinearGradient(colors: [page.opacity(0), page], startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom) }
            .frame(height: riverHeight)
            .clipped()
            .offset(y: riverHeight)
    }

    @ViewBuilder private func between(width: CGFloat) -> some View {
        if let behindCity {
            behindCity
                .frame(width: width, height: height, alignment: .topLeading)
                .transaction { $0.animation = nil }
        }
    }

    /// Two bands of one picture: a header's stars are too few for a whole sky.
    private func stars(_ part: HeaderArt.Part, _ stage: LivingStage) -> some View {
        ForEach(Array(stage.starBands.enumerated()), id: \.offset) { index, band in
            still(part).scaleEffect(x: index % 2 == 0 ? 1 : -1).offset(y: band)
        }
    }

    /// Low at its ends and high at noon; mid-sky when nobody knows.
    private func placed(_ part: HeaderArt.Part, sun: HeaderScene.Sun, width: CGFloat, unit: CGFloat) -> some View {
        let along = sun.progress ?? 0.5
        // Paper's Home has it where its Moon goes; the others in a fixed place.
        let x = isPaperHome
            ? Self.paperSun(along: along, width: width, height: height, inset: moonInset) / unit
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
            if let part = shown.starsPart { if let stage { stars(part, stage) } else { still(part) } }
            if stage == nil, let sun = shown.sun { placed(.sun(shown.light), sun: sun, width: width, unit: unit) }
            if stage == nil, let moon = shown.moon, let part = shown.moonPart { placed(part, moon: moon, width: width, unit: unit) }
            stream(shown.cloudPart(isNear: false), left: shown.blowsLeft, step: (1, 0), speed: 1.5 + shown.drift * 0.6, rate: 10)
            stream(shown.cloudPart(isNear: true), left: shown.blowsLeft, step: (1, 0), speed: 2.5 + shown.drift * 1.2, rate: 12)
            if showsCity {
                if let stage {
                    // The river goes on to the foot of the screen.
                    shown.palette.deep.color
                        .frame(height: max(height - stage.ground, 0))
                        .offset(y: stage.ground + 1)
                }
                between(width: width)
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
            banks(shown)
            stream(shown.gustPart, left: shown.blowsLeft, step: (1, 0), speed: 95, rate: 24)
            falls(shown.fallParts, of: shown)
            hail(shown, width: width, unit: unit)
            flying(shown, width: width, unit: unit)
        }
        .transition(.opacity)
    }

    /// Sleet is two streams: its rain and its snow, each at its own pace.
    @ViewBuilder private func falls(_ parts: [HeaderArt.Part], of shown: HeaderScene) -> some View {
        let kinds = shown.fall?.streams ?? []
        let lean = HeaderArt.lean(isWindy: shown.isWindy)
        ForEach(Array(zip(parts, kinds)), id: \.0) { part, kind in
            stream(part, left: shown.blowsLeft, step: lean, speed: kind.speed, rate: kind == .snow ? 20 : 30)
        }
    }

    /// Fog's banks drift slowly with the wind, the near ones faster.
    @ViewBuilder private func banks(_ shown: HeaderScene) -> some View {
        ForEach(shown.bankParts(theme), id: \.self) { part in
            let pace = part == shown.bankParts(theme).last ? 1.6 : 1
            stream(forHome(part), left: shown.blowsLeft, step: (1, 0), speed: (3 + shown.drift * 1.4) * pace, rate: 10)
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
        let parts = isPaperHome ? shown.paperTrees : isDialHome ? shown.dialTrees : shown.treeParts
        let tiles = parts.compactMap { tile($0) }
        if let land = shown.landscape, !tiles.isEmpty {
            let (unit, width) = (self.unit(parts.first), width + cityShift)
            sprites(Life(parts: parts, landscape: land, left: shown.blowsLeft, width: width, height: height)) {
                SeasonWays.trees(land, bank: .of(theme), left: shown.blowsLeft, width: width, unit: unit, tiles: tiles)
            }
            .offset(x: -cityShift, y: drop(parts.first))
        }
    }

    @ViewBuilder private func smoke(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        if let land = shown.landscape, let part = isPaperHome ? shown.paperCurl : isDialHome ? shown.dialPuff : shown.puffPart, let tile = tile(part) {
            let (unit, width) = (self.unit(part), width + cityShift)
            sprites(Life(parts: [part], landscape: land, left: shown.blowsLeft, width: width, height: height)) {
                SeasonWays.smoke(land, bank: .of(theme), left: shown.blowsLeft, onDark: isDialHome || shown.palette.isDark, width: width, unit: unit, tile: tile)
            }
            .offset(x: -cityShift, y: drop(part))
        }
    }

    /// Leaves and petals across the sky, or lying snow drifting low.
    @ViewBuilder private func flying(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        let parts = shown.flyerParts(theme)
        let tiles = parts.compactMap { tile($0) }
        if let land = shown.landscape, let flight = land.flight {
            if !tiles.isEmpty {
                let unit = self.unit(parts.first)
                sprites(Life(parts: parts, landscape: land, left: shown.blowsLeft, width: width, height: height), rate: 20, mirrors: true) {
                    SeasonWays.flyers(
                        land, flight: flight, words: words, low: stage.map { max($0.ground / $0.air - words - 30, 14) } ?? 14, width: width, unit: unit, tiles: tiles
                    )
                }
            }
            stream(shown.driftPart(theme), left: shown.blowsLeft, step: (1, 0), speed: 30 + land.wind * 13, rate: 24)
                .frame(height: SeasonArt.size(of: .drift(theme, onDark: true)).height * self.unit(shown.driftPart(theme)), alignment: .top)
                .opacity(0.35 + 0.65 * flight.strength)
                .offset(y: stage != nil ? 0 : (isPaperHome ? PaperHomeArt.ground - SeasonArt.size(of: .drift(theme, onDark: true)).height : SeasonArt.driftTop) * unit)
        }
    }

    @ViewBuilder private func hail(_ shown: HeaderScene, width: CGFloat, unit: CGFloat) -> some View {
        if let part = shown.stonePart(theme), let tile = tile(part) {
            let unit = self.unit(part)
            Group {
                if isSnapshot {
                    let ground = hailGround.map { $0 * unit }
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(Hailstone.stones(
                            width: width, height: height, unit: unit, ground: ground, isWindy: shown.isWindy, left: shown.blowsLeft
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
                        tile: tile, unit: stage?.air, ground: hailGround, words: words,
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
            let place = CGPoint(x: stage?.boltLeft ?? Lightning.left(width: width, height: height, inset: moonInset), y: drop(parts.first))
            Group {
                if isSnapshot {
                    Image(decorative: first.image, scale: CGFloat(first.image.width) / first.size.width)
                        .offset(x: place.x, y: place.y)
                        .frame(width: width, height: height, alignment: .topLeading)
                } else {
                    Strikes(
                        tiles: tiles, place: place, color: (theme == .dial ? HeaderColor(0xC8D7FF) : HeaderColor(0xFFFAE1)).cg(),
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
                .offset(y: drop(part))
                .id(part)
                .transition(.opacity)
        }
    }

    /// Everything is drawn and moves to the right; `left` turns it round, the
    /// lean of the rain and the curl of a gust too. `speed` in design points a
    /// second.
    @ViewBuilder private func stream(
        _ part: HeaderArt.Part?, left: Bool, step: (across: Int, down: Int), speed: CGFloat, rate: Float
    ) -> some View {
        if let part, let tile = tile(part) {
            Group {
                if isSnapshot {
                    VStack(spacing: 0) {
                        ForEach(0..<(step.down == 0 ? 1 : Int((height / tile.size.height).rounded(.up))), id: \.self) { _ in
                            HStack(spacing: 0) {
                                ForEach(0..<8, id: \.self) { _ in
                                    Image(decorative: tile.image, scale: CGFloat(tile.image.width) / tile.size.width)
                                }
                            }
                        }
                    }
                    .fixedSize()
                    // As large as the header, like the moving one: what lies over it keeps its place.
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .frame(maxHeight: stage == nil ? nil : height, alignment: .top)
                } else {
                    TileStream(tile: tile, step: step, speed: speed * unit(part), rate: rate, moves: moves)
                }
            }
            .offset(y: drop(part))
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

    func makeUIView(context: Context) -> TileStreamView {
        let view = TileStreamView()
        // A gust from before it was there isn't felt.
        view.push = context.environment.skyPush
        return view
    }

    func updateUIView(_ view: TileStreamView, context: Context) {
        view.show(tile, step: step, speed: speed, rate: rate)
        view.moves = moves
        // Rain falls as it did: only what the wind carries hurries.
        if step.down == 0 { view.hurry(context.environment.skyPush) }
    }
}

/// Pictures on one `belt`, which Core Animation moves in its own process: no
/// work for the main thread. Off screen, or told not to, they stand still.
class BeltView: UIView {
    let belt = CALayer()

    var moves = false {
        didSet { if moves != oldValue { applyMotion() } }
    }

    var push: SkyPush?
    private var gust: Task<Void, Never>?

    /// A finger's gust, once each; a new one takes the last one's place.
    func hurry(_ push: SkyPush?) {
        guard push != self.push else { return }
        self.push = push
        guard push?.helps == true else { return }
        gust?.cancel()
        gust = belt.hurry()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        layer.addSublayer(belt)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyMotion()
    }

    /// Starts or stops what moves, by `moves` and the window.
    func applyMotion() {}
}

/// Tiles that glide round and round at a low frame rate.
final class TileStreamView: BeltView {
    private var tile: HeaderArt.Tile?
    private var step = (across: 1, down: 0)
    private var speed: CGFloat = 0
    private var rate: Float = 10
    private var cells: (columns: Int, rows: Int) = (0, 0)

    /// Whether the tiles are gliding now.
    var isGliding: Bool { belt.animation(forKey: Self.key) != nil && belt.speed != 0 }
    /// How far down the picture reaches, in points.
    var reach: CGFloat { belt.sublayers?.map(\.frame.maxY).max() ?? 0 }
    /// The time one round takes.
    private(set) var round: TimeInterval = 0

    private static let key = "glide"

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

    /// How far into the round it is, 0 to 1.
    var phase: Double {
        guard let tile, belt.animation(forKey: Self.key) != nil, let shown = belt.presentation() else { return 0 }
        let distance = CGFloat(step.across) * tile.size.width
        return distance > 0 ? Double(shown.transform.m41 / distance) : 0
    }

    override func applyMotion() { applyMotion(from: 0) }

    private func applyMotion(from phase: Double) {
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
