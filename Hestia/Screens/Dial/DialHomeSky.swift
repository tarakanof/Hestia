import CoreGraphics
import HestiaKit
import SwiftUI

/// The weather behind Dial's Home (#153): light on dark that runs out above
/// the timelines. `HeaderScene` decides what is there, `HeaderScenery` moves
/// it; this is what only Dial's Home has: no city and no ground, its own
/// light, and where its words stand.
struct DialHomeSky: View {
    /// The header's height: 30 pt over the clock, its line of 86 and 24 under.
    nonisolated static let height: CGFloat = 140
    /// Where the words end, in the sky's design points (`Hailstone.words`):
    /// about 105 pt of `height`.
    static let words: CGFloat = 144
    /// The date and the small print over the light: lighter than the page's.
    static let mute = Color(red: 0.812, green: 0.824, blue: 0.847)  // #CFD2D8
    /// Words come first: rain and snow are this strong behind them. The
    /// hailstones are faint by their own rule, down to `words`.
    static let fallStrength = 0.5
    /// The gusts' lines, drawn for a taller sky, go this much lower: over the
    /// clock and under it.
    static let gustDrop: CGFloat = 16

    static let margin: CGFloat = 36
    static let wordsSpacing: CGFloat = 18
    static let wordsWidth: CGFloat = 210
    static let temperatureWidth: CGFloat = 96
    /// "Updated 45 min ago" widens the temperature's column by about this.
    private static let ageWidth: CGFloat = 90

    /// The warning's sign widens it too (#155).
    private static let signWidth: CGFloat = 40

    /// How far from the right edge the Moon and the bolt keep: the words are there.
    static func moonInset(isStale: Bool, warns: Bool = false) -> CGFloat {
        // The age is the wider of the two lines.
        margin + temperatureWidth + wordsSpacing + wordsWidth + (isStale ? ageWidth : warns ? signWidth : 0)
    }

    let scene: HeaderScene
    /// The header's own, which "Updated … ago" makes taller.
    var height = Self.height
    var moonInset = Self.moonInset(isStale: false)

    var body: some View {
        HeaderScenery(
            scene: Self.shown(scene), height: height, showsCity: false, moonInset: moonInset, theme: .dial,
            isDialHome: true
        )
    }

    /// What of the scene Dial's Home draws: with no ground, no snow lies and
    /// none drifts.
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
    nonisolated static func glow(
        _ light: HeaderScene.Light, level: Int, fall: HeaderScene.Fall?,
        center: CGPoint = CGPoint(x: 620, y: 40 * HeaderArt.designHeight / height), radius: CGFloat = 600,
        squeeze: CGFloat = HeaderArt.designHeight / height, in context: CGContext
    ) {
        let cover = Double(level) / 4
        let (hex, strength): (UInt32, Double) = switch light {
        case .dawn: (0xFF8F6B, 0.22)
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
    /// Every picture of Dial's Home: its weather screen's, under Home's light.
    var dialHomeParts: [HeaderArt.Part] {
        sketchParts(.dial).map { part in
            guard case .sketch(.glow(let light, let level, let fall)) = part else { return part }
            return .sketch(.homeGlow(light, level: level, fall: fall))
        }
    }
}
