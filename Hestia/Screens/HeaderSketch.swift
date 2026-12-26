import CoreGraphics
import HestiaKit
import SwiftUI

/// Paper's and Dial's skies for the weather screen (#147): Paper engraves the
/// night and the cloud in fine lines, Dial shows them as soft light. Drawn like
/// Frame's: once per look, off the main thread, and moved by Core Animation.
enum HeaderSketch {
    enum Part: Hashable, Sendable {
        /// Paper: the engraver's lines, denser in the dark. `dark` 0 (day) to 2
        /// (night). Cut at full strength; the view fades them under less cloud.
        case lines(dark: Int)
        /// Paper's crosses.
        case stars
        /// Paper's ringed sun; Dial's warm light.
        case sun(Theme)
        /// Paper's is hatched on its dark side; Dial's is light alone (#149).
        case moon(Theme, step: Int)
        /// `level` 1 (a few) to 4 (overcast).
        case clouds(Theme, level: Int, isNear: Bool)
        case fall(Theme, HeaderScene.Fall, isWindy: Bool)
        /// Paper's wind.
        case gusts
        /// Lightning, hailstones and fog's banks (#150).
        case bolt(Theme, variant: Int)
        case hailstone(Theme)
        case banks(Theme, isNear: Bool)
        /// Dial: the light of the hour and of what falls.
        case glow(HeaderScene.Light, level: Int, fall: HeaderScene.Fall?)
        /// The same behind Dial's Home (#153), stretched across it.
        case homeGlow(HeaderScene.Light, level: Int, fall: HeaderScene.Fall?)
        /// Over a whole screen (#154): Paper's lines repeat downwards, and
        /// Dial's light is stretched over the page.
        case skyLines(dark: Int)
        case skyGlow(HeaderScene.Light, level: Int, fall: HeaderScene.Fall?)
    }

    /// The engraved lines' wave; the tile is one of them long.
    private static let wave: CGFloat = 564

    static func size(of part: Part) -> CGSize {
        switch part {
        case .lines: CGSize(width: wave, height: HeaderArt.designHeight)
        case .skyLines: CGSize(width: wave, height: 120)
        case .skyGlow: CGSize(width: 256, height: HeaderArt.designHeight)
        case .homeGlow: CGSize(width: 1024, height: HeaderArt.designHeight)
        case .stars, .glow: CGSize(width: HeaderArt.designWidth, height: HeaderArt.designHeight)
        case .sun, .moon: HeaderArt.sunSize
        case .clouds(_, _, let isNear): CGSize(width: isNear ? 940 : 780, height: 140)
        case .fall: CGSize(width: 192, height: HeaderArt.designHeight)
        case .gusts: CGSize(width: 700, height: 140)
        case .bolt: HeaderArt.boltSize
        case .hailstone: HeaderArt.stoneSize
        case .banks(let theme, let isNear): CGSize(width: theme == .paper ? 480 : isNear ? 940 : 780, height: HeaderArt.designHeight)
        }
    }

    /// Soft and faint pictures need only one pixel a point, a quarter of the
    /// memory: both themes' clouds are.
    static func isSoft(_ part: Part) -> Bool {
        switch part {
        case .glow, .homeGlow, .skyGlow, .sun(.dial), .clouds, .banks: true
        default: false
        }
    }

    /// Draws into a context in the header's points. Safe on any thread.
    static func draw(_ part: Part, in context: CGContext) {
        switch part {
        case .lines(let dark): lines(dark: dark, in: context)
        case .skyLines(let dark): skyLines(dark: dark, in: context)
        case .stars: stars(in: context)
        case .sun(let theme): sun(theme, in: context)
        case .moon(let theme, let step): moon(theme, MoonPhase(elongation: Double(step) * HeaderArt.moonStep), in: context)
        case .clouds(let theme, let level, let isNear):
            clouds(theme, level: level, isNear: isNear, width: size(of: part).width, in: context)
        case .fall(let theme, let kind, let isWindy): fall(theme, kind, isWindy: isWindy, tile: size(of: part), in: context)
        case .gusts: gusts(in: context)
        case .bolt(let theme, let variant):
            // Paper's is a line of ink with the page round it; Dial's is light.
            HeaderArt.bolt(variant, strokes: theme == .paper
                ? [(7, page.cg()), (2.2, ink.cg(0.92))]
                : [(12, HeaderColor(0x96B9FF).cg(0.18)), (6, HeaderColor(0x96B9FF).cg(0.36)), (2.4, HeaderColor(0xFFFDF0).cg())],
                in: context)
        case .hailstone(let theme):
            HeaderArt.stone(
                fill: theme == .paper ? page.cg() : HeaderColor(0xF6FAFF).cg(),
                line: theme == .paper ? ink.cg(0.85) : HeaderColor(0x6FA8FF).cg(0.7), in: context
            )
        case .banks(let theme, let isNear):
            if theme == .paper {
                banks(width: size(of: part).width, in: context)
            } else {
                HeaderArt.banks(HeaderColor(0x96A0AE), alpha: 0.2, isNear: isNear, width: size(of: part).width, in: context)
            }
        case .glow(let light, let level, let falls): glow(light, level: level, fall: falls, in: context)
        case .homeGlow(let light, let level, let falls): DialHomeSky.glow(light, level: level, fall: falls, dawn: 0.2, in: context)
        case .skyGlow(let light, let level, let falls):
            // About the ring's middle.
            DialHomeSky.glow(light, level: level, fall: falls, center: CGPoint(x: 0.35 * 256, y: 0.46 * 192), radius: 172, squeeze: 1, in: context)
        }
    }

    private static let ink = HeaderColor(0x1D1B18)
    private static let page = HeaderColor(0xF3EFE7)
    private static let warm = HeaderColor(0xC0693F)

    /// How strong the lines are under `level` of cloud.
    fileprivate static func strength(dark: Int, level: Int) -> Double { 0.06 + Double(dark) * 0.06 + Double(level) * 0.015 }

    private static func lines(dark: Int, in context: CGContext) {
        let strength = strength(dark: dark, level: 4)
        context.setLineWidth(1)
        for (index, y) in stride(from: CGFloat(5), to: HeaderArt.designHeight, by: 5).enumerated() {
            // By day every other line is left out.
            let isSecond = index % 2 == 1
            let alpha = strength * (1.15 - 0.75 * Double(y / HeaderArt.designHeight)) * (isSecond ? Double(dark) / 2 : 1)
            guard alpha >= 0.012 else { continue }
            context.setStrokeColor(ink.cg(alpha))
            // On the wave from its first point, or copies meet in a seam.
            context.move(to: CGPoint(x: 0, y: y + sin(y / 23) * 1.4))
            for x in stride(from: CGFloat(12), through: wave, by: 12) {
                context.addLine(to: CGPoint(x: x, y: y + sin(x / wave * 2 * .pi + y / 23) * 1.4))
            }
            context.strokePath()
        }
    }

    /// The same all the way down: the view fades them towards the ground.
    private static func skyLines(dark: Int, in context: CGContext) {
        let high = size(of: .skyLines(dark: dark)).height
        context.setLineWidth(1)
        for (index, y) in stride(from: CGFloat(2.5), to: high, by: 5).enumerated() {
            let alpha = strength(dark: dark, level: 4) * 1.15 * (index % 2 == 1 ? Double(dark) / 2 : 1)
            guard alpha >= 0.012 else { continue }
            context.setStrokeColor(ink.cg(alpha))
            let turn = y / high * 2 * .pi
            context.move(to: CGPoint(x: 0, y: y + sin(turn) * 1.4))
            for x in stride(from: CGFloat(12), through: wave, by: 12) {
                context.addLine(to: CGPoint(x: x, y: y + sin(x / wave * 2 * .pi + turn) * 1.4))
            }
            context.strokePath()
        }
    }

    private static func stars(in context: CGContext) {
        var random = SketchSeeded(41)
        context.setLineWidth(0.8)
        for _ in 0..<60 {
            let radius = 1.4 + random.next() * 1.6
            let at = CGPoint(x: random.next() * HeaderArt.designWidth, y: 4 + random.next() * 118)
            context.setFillColor(page.cg())
            context.fillEllipse(in: circle(at.x, at.y, radius + 2))
            context.setStrokeColor(ink.cg(0.55))
            context.strokeLineSegments(between: [
                CGPoint(x: at.x - radius, y: at.y), CGPoint(x: at.x + radius, y: at.y),
                CGPoint(x: at.x, y: at.y - radius), CGPoint(x: at.x, y: at.y + radius),
            ])
        }
    }

    private static func sun(_ theme: Theme, in context: CGContext) {
        let center = CGPoint(x: HeaderArt.sunSize.width / 2, y: HeaderArt.sunSize.height / 2)
        guard theme == .paper else {
            let light = HeaderColor(0xFFB35C)
            radial([light.cg(0.34), light.cg(0.12), light.cg(0)], at: center, radius: 65, in: context)
            return
        }
        context.setFillColor(page.cg())
        context.fillEllipse(in: circle(center.x, center.y, 34))
        context.setStrokeColor(warm.cg(0.85))
        context.setLineWidth(1)
        context.strokeEllipse(in: circle(center.x, center.y, 19))
        for ray in 0..<28 {
            let angle = CGFloat(ray) * .pi / 14
            let length: CGFloat = ray % 2 == 1 ? 16 : 9
            let (x, y) = (cos(angle), sin(angle))
            context.strokeLineSegments(between: [
                CGPoint(x: center.x + x * 24, y: center.y + y * 24),
                CGPoint(x: center.x + x * (24 + length), y: center.y + y * (24 + length)),
            ])
        }
    }

    private static func moon(_ theme: Theme, _ phase: MoonPhase, in context: CGContext) {
        let center = CGPoint(x: HeaderArt.sunSize.width / 2, y: HeaderArt.sunSize.height / 2)
        let disc = circle(center.x, center.y, HeaderArt.moonRadius)
        let lit = MoonLit(elongation: phase.elongation).path(in: disc).cgPath
        guard theme == .paper else {
            let light = HeaderColor(0xF1E9CF)
            radial([light.cg(0.26 * phase.illumination), light.cg(0.08 * phase.illumination), light.cg(0)], at: center, radius: 62, in: context)
            context.setFillColor(HeaderColor(0x2A2E34).cg())
            context.fillEllipse(in: disc)
            context.addPath(lit)
            context.setFillColor(light.cg(0.92))
            context.fillPath()
            return
        }
        // The lines of the night stop short of it.
        context.setFillColor(page.cg())
        context.fillEllipse(in: disc.insetBy(dx: -3, dy: -3))
        context.saveGState()
        context.addEllipse(in: disc)
        context.clip()
        context.setStrokeColor(ink.cg(0.7))
        context.setLineWidth(1)
        for y in stride(from: disc.minY + 1, through: disc.maxY, by: 2.2) {
            context.strokeLineSegments(between: [CGPoint(x: disc.minX, y: y), CGPoint(x: disc.maxX, y: y)])
        }
        context.addPath(lit)
        context.setFillColor(page.cg())
        context.fillPath()
        context.restoreGState()
        context.setStrokeColor(ink.cg(0.75))
        context.setLineWidth(1)
        context.strokeEllipse(in: disc)
    }

    /// Paper's clouds are outlined and hatched; Dial's are patches of light.
    /// What crosses the tile's edge is drawn again on the other side.
    private static func clouds(_ theme: Theme, level: Int, isNear: Bool, width: CGFloat, in context: CGContext) {
        var random = SketchSeeded(isNear ? 1207 : 577)
        let count = [0, 2, 3, 5, 7][min(max(level, 0), 4)]
        let grow = 0.8 + CGFloat(level) * 0.1
        for index in 0..<count {
            let x = (CGFloat(index) + 0.15 + random.next() * 0.7) / CGFloat(count) * width
            let base = isNear ? 62 + random.next() * 40 : 36 + random.next() * 34
            let half = (isNear ? 44 + random.next() * 30 : 32 + random.next() * 24) * grow
            for shift in [-width, 0, width] {
                context.saveGState()
                context.translateBy(x: x + shift, y: base)
                if theme == .paper {
                    paperCloud(half: half, in: context)
                } else {
                    let light = HeaderColor(0xCDD6E2)
                    context.scaleBy(x: 1, y: 0.55)
                    radial([light.cg(0.11), light.cg(0)], at: .zero, radius: half * 1.7, in: context)
                }
                context.restoreGState()
            }
        }
    }

    /// A flat-bottomed heap with its bottom at the origin.
    private static func paperCloud(half: CGFloat, in context: CGContext) {
        let rise = half * 0.62
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -half, y: 0))
        path.addCurve(to: CGPoint(x: -half * 0.5, y: -rise * 0.55), control1: CGPoint(x: -half * 1.14, y: -rise * 0.4), control2: CGPoint(x: -half * 0.8, y: -rise * 0.72))
        path.addCurve(to: CGPoint(x: half * 0.3, y: -rise * 0.72), control1: CGPoint(x: -half * 0.42, y: -rise * 1.18), control2: CGPoint(x: half * 0.18, y: -rise * 1.22))
        path.addCurve(to: CGPoint(x: half, y: 0), control1: CGPoint(x: half * 0.82, y: -rise * 0.95), control2: CGPoint(x: half * 1.16, y: -rise * 0.26))
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(page.cg())
        context.fillPath()
        context.addPath(path)
        context.setStrokeColor(ink.cg(0.42))
        context.setLineWidth(1)
        context.strokePath()
        context.setStrokeColor(ink.cg(0.2))
        context.setLineWidth(0.8)
        for step in 0..<3 {
            let y = -CGFloat(step + 1) * rise * 0.15
            context.strokeLineSegments(between: [
                CGPoint(x: -half * (0.3 - CGFloat(step) * 0.14), y: y), CGPoint(x: half * (0.82 - CGFloat(step) * 0.1), y: y),
            ])
        }
    }

    private static func fall(_ theme: Theme, _ kind: HeaderScene.Fall, isWindy: Bool, tile: CGSize, in context: CGContext) {
        var random = SketchSeeded(808)
        let lean = HeaderArt.lean(isWindy: isWindy)
        let across = CGFloat(lean.across) * tile.width / (CGFloat(lean.down) * tile.height)
        let isPaper = theme == .paper
        /// Draws at `x`, `y` and over every edge it crosses.
        func wrapped(_ draw: (CGFloat, CGFloat) -> Void) {
            let (x, y) = (random.next() * tile.width, random.next() * tile.height)
            for right in [-tile.width, 0, tile.width] { for down in [-tile.height, 0, tile.height] { draw(x + right, y + down) } }
        }
        context.setLineCap(.round)
        if kind == .snow {
            for _ in 0..<40 {
                let radius = 1.2 + random.next() * 1.6
                if isPaper {
                    // Six points, as an engraver cuts a flake.
                    context.setStrokeColor(HeaderColor(0x4A7093).cg(0.6))
                    context.setLineWidth(0.8)
                    wrapped { x, y in
                        for arm in 0..<3 {
                            let angle = CGFloat(arm) * .pi / 3
                            let (dx, dy) = (cos(angle) * radius * 1.5, sin(angle) * radius * 1.5)
                            context.strokeLineSegments(between: [CGPoint(x: x - dx, y: y - dy), CGPoint(x: x + dx, y: y + dy)])
                        }
                    }
                } else {
                    context.setFillColor(HeaderColor(0xD5E4FF).cg(0.35 + random.next() * 0.3))
                    wrapped { context.fillEllipse(in: circle($0, $1, radius)) }
                }
            }
            return
        }
        let (count, length): (Int, CGFloat) = switch kind {
        case .drizzle: (18, 6)
        case .downpour: (58, 17)
        case .rain, .snow, .sleet: (34, 13)
        }
        context.setLineWidth(isPaper ? 0.9 : 2)
        for _ in 0..<count {
            let long = length * (0.7 + random.next() * 0.6)
            let alpha = (isPaper ? 0.3 : 0.18) + random.next() * (isPaper ? 0.22 : 0.18)
            context.setStrokeColor(HeaderColor(isPaper ? 0x4A7093 : 0x6FA8FF).cg(alpha))
            wrapped { x, y in
                context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + long * across, y: y + long)])
            }
        }
    }

    /// Paper's fog: broken lines of ink lying over each other. A wave and its
    /// dashes are each a whole part of the tile, so copies join.
    private static func banks(width: CGFloat, in context: CGContext) {
        context.setLineWidth(1.3)
        context.setLineCap(.round)
        for row in 0..<9 {
            let y = 66 + CGFloat(row) * 13
            context.setStrokeColor(ink.cg(0.16 + Double(row) * 0.022))
            context.setLineDash(phase: CGFloat(row * 57), lengths: row % 2 == 0 ? [88, 32] : [62, 18, 22, 18])
            context.move(to: CGPoint(x: 0, y: y + sin(CGFloat(row)) * 2))
            for x in stride(from: CGFloat(12), through: width, by: 12) {
                context.addLine(to: CGPoint(x: x, y: y + sin(x / width * 4 * .pi + CGFloat(row)) * 2))
            }
            context.strokePath()
        }
    }

    private static func gusts(in context: CGContext) {
        context.setLineCap(.round)
        context.setLineWidth(1)
        context.setStrokeColor(ink.cg(0.35))
        for (x, y, length, curl) in [(40.0, 134.0, 120.0, 6.0), (270.0, 9.0, 110.0, 0.0), (430.0, 131.0, 140.0, 7.0), (560.0, 12.0, 80.0, 0.0)] {
            context.move(to: CGPoint(x: x, y: y))
            context.addCurve(
                to: CGPoint(x: x + length, y: y),
                control1: CGPoint(x: x + length * 0.35, y: y - 4), control2: CGPoint(x: x + length * 0.65, y: y + 4)
            )
            if curl > 0 {
                context.addArc(
                    center: CGPoint(x: x + length, y: y - curl), radius: curl, startAngle: .pi / 2, endAngle: -.pi * 0.85, clockwise: true
                )
            }
            context.strokePath()
        }
    }

    private static func glow(_ light: HeaderScene.Light, level: Int, fall: HeaderScene.Fall?, in context: CGContext) {
        let cover = Double(level) / 4
        let (hex, strength): (UInt32, Double) = switch light {
        case .dawn: (0xFF8F6B, 0.22)
        case .day: (0xFFB35C, 0.3 * (1 - cover * 0.75))
        case .dusk: (0xE8704A, 0.24)
        case .night: (0x465ABE, 0.34 - 0.1 * cover)
        case .unknown: (0x78879A, 0.16)
        }
        func spot(_ hex: UInt32, _ alpha: Double, x: CGFloat, y: CGFloat, radius: CGFloat) {
            let color = HeaderColor(hex)
            radial([color.cg(alpha), color.cg(alpha * 0.4), color.cg(0)], at: CGPoint(x: x, y: y), radius: radius, in: context)
        }
        spot(hex, strength, x: 240, y: 70, radius: 420)
        spot(0x788796, 0.2 * cover, x: 520, y: 40, radius: 380)
        switch fall {
        case .drizzle, .rain, .downpour: spot(0x3C82FF, 0.2, x: 430, y: 130, radius: 440)
        case .snow: spot(0xBED7FF, 0.16, x: 430, y: 130, radius: 440)
        case .sleet: spot(0x7DA8FF, 0.18, x: 430, y: 130, radius: 440)
        case nil: break
        }
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
    }

    private static func radial(_ colors: [CGColor], at center: CGPoint, radius: CGFloat, in context: CGContext) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
}

/// The same sequence every time, so a redrawn sky is the same sky.
private struct SketchSeeded {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    /// 0 up to 1.
    mutating func next() -> CGFloat {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return CGFloat(state >> 40) / CGFloat(1 << 24)
    }
}

extension HeaderScene {
    /// Every picture of this scene in `theme`'s weather screen.
    func sketchParts(_ theme: Theme) -> [HeaderArt.Part] {
        switch theme {
        case .frame: skyParts
        case .paper:
            [
                sketchLines,
                light == .night && !isGrey ? .sketch(.stars) : nil,
                sun.map { _ in .sketch(.sun(.paper)) },
                sketchMoon(.paper),
                sketchCloud(.paper, isNear: false), sketchCloud(.paper, isNear: true),
                isWindy ? .sketch(.gusts) : nil,
            ].compactMap { $0 } + extraParts(.paper)
        case .dial:
            [
                .sketch(.glow(light, level: cloudLevel, fall: fall)),
                starsPart,
                sun.map { _ in .sketch(.sun(.dial)) },
                sketchMoon(.dial),
                sketchCloud(.dial, isNear: false), sketchCloud(.dial, isNear: true),
                isWindy ? .gusts(onDark: true) : nil,
            ].compactMap { $0 } + extraParts(.dial)
        }
    }

    /// Paper's engraving, denser in the dark.
    var sketchLines: HeaderArt.Part { .sketch(.lines(dark: sketchDark)) }

    /// What the view shows of the lines: all of them under a full cover.
    var sketchLinesOpacity: Double {
        HeaderSketch.strength(dark: sketchDark, level: cloudLevel) / HeaderSketch.strength(dark: sketchDark, level: 4)
    }

    var sketchDark: Int {
        switch light {
        case .night: 2
        case .dawn, .dusk: 1
        case .day, .unknown: 0
        }
    }

    func sketchMoon(_ theme: Theme) -> HeaderArt.Part? { moonStep.map { .sketch(.moon(theme, step: $0)) } }

    func sketchCloud(_ theme: Theme, isNear: Bool) -> HeaderArt.Part? {
        cloudLevel == 0 ? nil : .sketch(.clouds(theme, level: cloudLevel, isNear: isNear))
    }

    func sketchFalls(_ theme: Theme) -> [HeaderArt.Part] {
        (fall?.streams ?? []).map { .sketch(.fall(theme, $0, isWindy: isWindy)) }
    }
}
