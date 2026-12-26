import CoreGraphics
import HestiaKit
import SwiftUI

/// The weather behind Dial's Home (#153): light on dark that runs out above
/// the date. `HeaderScene` decides what is there, `HeaderScenery` moves
/// it; this is what only Dial's Home has: Frame's Belgrade after dark with its
/// lights on, its own light, and where its words stand.
struct DialHomeSky: View {
    /// The header's on the wall iPad: a quarter of the screen.
    nonisolated static let height: CGFloat = 192
    /// Where the words end, in the sky's design points (`Hailstone.words`).
    static let words: CGFloat = 144
    /// Small print over Living sky's light: lighter than the page's.
    static let mute = Color(red: 0.812, green: 0.824, blue: 0.847)  // #CFD2D8
    /// Words come first: rain and snow are this strong behind them. The
    /// hailstones are faint by their own rule, down to `words`.
    static let fallStrength = 0.5
    /// The gusts' lines, drawn for a taller sky, go this much lower: over the
    /// clock and under it.
    static let gustDrop: CGFloat = 16

    let scene: HeaderScene
    var height = Self.height
    var moonInset: CGFloat = 0

    var body: some View {
        HeaderScenery(
            scene: scene, height: height, moonInset: moonInset, theme: .dial,
            isDialHome: true
        )
    }

    /// What of the scene Dial's Living sky draws: with no city and no ground,
    /// no snow lies and none drifts.
    static func shown(_ scene: HeaderScene) -> HeaderScene {
        guard var land = scene.landscape else { return scene }
        land.snowLies = false
        if land.flight?.kind == .driftingSnow { land.flight = nil }
        var shown = scene
        shown.landscape = land
        return shown
    }

    /// The light of the hour and of what falls, from over the words: warm by
    /// day, blue at night and in rain. Stretched to the header's width.
    /// `squeeze`: round on the page, though the picture is stretched to it.
    /// `dawn`: how strong its light is; Home's words lie right over it.
    nonisolated static func glow(
        _ light: HeaderScene.Light, level: Int, fall: HeaderScene.Fall?, dawn: Double = 0.22,
        center: CGPoint = CGPoint(x: 620, y: 40 * HeaderArt.designHeight / height), radius: CGFloat = 600,
        squeeze: CGFloat = HeaderArt.designHeight / height, in context: CGContext
    ) {
        let cover = Double(level) / 4
        let (hex, strength): (UInt32, Double) = switch light {
        case .dawn: (0xFF8F6B, dawn)
        case .day: (0xFFB35C, 0.32 * (1 - cover * 0.75))
        case .dusk: (0xE8704A, 0.24)
        case .night: (0x465ABE, 0.28 - 0.1 * cover)
        case .unknown: (0x78879A, 0.14)
        }
        func spot(_ hex: UInt32, _ alpha: Double) {
            let color = HeaderColor(hex)
            guard let gradient = CGGradient(colorsSpace: nil, colors: [color.cg(alpha), color.cg(0)] as CFArray, locations: nil)
            else { return }
            context.saveGState()
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: 1, y: squeeze)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius, options: [])
            context.restoreGState()
        }
        spot(hex, strength)
        if light != .night { spot(0x788796, 0.2 * cover) }
        switch fall {
        case .drizzle, .rain, .downpour: spot(0x3C82FF, 0.22)
        case .snow: spot(0xBED7FF, 0.1)
        case .sleet: spot(0x7DA8FF, 0.12)
        case nil: break
        }
    }
}

extension HeaderScene {
    /// Every picture of Dial's Home: its weather screen's, under Home's light,
    /// and the city.
    var dialHomeParts: [HeaderArt.Part] {
        sketchParts(.dial).map { part in
            guard case .sketch(.glow(let light, let level, let fall)) = part else { return part }
            return .sketch(.homeGlow(light, level: level, fall: fall))
        } + [dialCity] + dialTrees + [dialPuff].compactMap { $0 }
    }
}
