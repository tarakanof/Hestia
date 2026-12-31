import CoreGraphics
import HestiaKit

/// The small pictures of the landscape's life (#151): trees by the season,
/// smoke, leaves, petals and drifting snow. Drawn like the rest of the header:
/// once per look, off the main thread, everything going right.
enum SeasonArt {
    enum Part: Hashable, Sendable {
        /// One of `trees` shapes, upright: the wind leans the layer, so a new
        /// wind needs no new picture.
        case tree(Season, variant: Int, HeaderScene.Light, isGrey: Bool)
        case puff(onDark: Bool)
        /// One of `flyers` shapes and colours.
        case flyer(Theme, Flight.Kind, variant: Int)
        case drift(Theme, onDark: Bool)
    }

    static let trees = 3
    static let flyers = 4
    static let treeSize = CGSize(width: 26, height: 26)
    /// Where a tree stands in its picture, and how high it is there.
    static let treeFoot = CGPoint(x: 13, y: 25)
    static let treeHeight: CGFloat = 23
    /// The top of the drifting snow's strip, in the header's points.
    static let driftTop: CGFloat = 122

    static func size(of part: Part) -> CGSize {
        switch part {
        case .tree: treeSize
        case .puff: CGSize(width: 16, height: 16)
        case .flyer: CGSize(width: 18, height: 18)
        case .drift: CGSize(width: 520, height: 34)
        }
    }

    static func isSoft(_ part: Part) -> Bool {
        if case .puff = part { return true }
        return false
    }

    static func draw(_ part: Part, in context: CGContext) {
        switch part {
        case .tree(let season, let variant, let light, let isGrey):
            tree(season, variant, HeaderPalette(light, isGrey: isGrey), light: light, in: context)
        case .puff(let onDark): puff(onDark: onDark, in: context)
        case .flyer(let theme, let kind, let variant): flyer(theme, kind, variant, in: context)
        case .drift(let theme, let onDark): drift(theme, onDark: onDark, in: context)
        }
    }

    // MARK: Trees and smoke

    private static func tree(_ season: Season, _ variant: Int, _ palette: HeaderPalette, light: HeaderScene.Light, in context: CGContext) {
        let shade = { (hex: UInt32) -> HeaderColor in
            let share = switch light {
            case .day, .unknown: 0.1
            case .dawn: 0.4
            case .dusk: 0.45
            case .night: 0.72
            }
            return HeaderColor(hex).mixed(with: palette.land, share)
        }
        let trunk = shade(0x4F5B57)
        let (foot, high) = (treeFoot, treeHeight)
        context.setLineCap(.round)
        context.setStrokeColor(trunk.cg())
        func line(_ width: CGFloat, _ x: CGFloat, _ y: CGFloat, _ toX: CGFloat, _ toY: CGFloat) {
            context.setLineWidth(width)
            context.strokeLineSegments(between: [
                CGPoint(x: foot.x + x * high, y: foot.y - y * high), CGPoint(x: foot.x + toX * high, y: foot.y - toY * high),
            ])
        }
        if season == .winter {
            line(1.5, 0, 0, 0, 0.5)
            line(1, 0, 0.5, 0.02, 0.96)
            let twist = CGFloat(variant - 1) * 0.04
            for (from, reach, rise) in [(0.32, 0.24, 0.24), (0.46, 0.25, 0.25), (0.6, 0.19, 0.22), (0.74, 0.12, 0.16)] {
                for side in [-1.0, 1.0] {
                    let start = from + twist * side
                    line(0.85, 0, start, side * reach, start + rise)
                    // A twig halfway out.
                    line(0.6, side * reach * 0.55, start + rise * 0.55, side * reach * 0.5, start + rise * 1.25)
                }
            }
            return
        }
        let crown = season == .autumn
            ? [0xC47A40, 0xB05E3B, 0xCD9A4D][variant % 3] : [0x5C8F72, 0x4E8168, 0x6C9C78][variant % 3] as UInt32
        let (base, lit) = (shade(crown), shade(crown).mixed(with: HeaderColor(0xFFF3D0), light == .night ? 0.06 : 0.16))
        line(1.7, 0, 0, 0, 0.55)
        let heaps: [(x: CGFloat, y: CGFloat, across: CGFloat, up: CGFloat)] = switch variant {
        case 0: [(0, 0.46, 0.27, 0.2), (-0.03, 0.66, 0.24, 0.2), (0.02, 0.84, 0.15, 0.15)]
        case 1: [(-0.12, 0.5, 0.22, 0.19), (0.13, 0.53, 0.22, 0.2), (0.01, 0.74, 0.25, 0.23)]
        default: [(0, 0.44, 0.19, 0.18), (0.01, 0.62, 0.18, 0.2), (0, 0.81, 0.12, 0.18)]
        }
        for color in [base, lit] {
            context.setFillColor(color.cg(color == lit ? 0.75 : 1))
            for heap in heaps {
                // The light side is a smaller heap inside, up and to the left.
                let (shrink, shift): (CGFloat, CGFloat) = color == lit ? (0.62, 0.05) : (1, 0)
                context.fillEllipse(in: CGRect(
                    x: foot.x + (heap.x - shift - heap.across * shrink) * high,
                    y: foot.y - (heap.y + shift + heap.up * shrink) * high,
                    width: 2 * heap.across * shrink * high, height: 2 * heap.up * shrink * high
                ))
            }
        }
    }

    private static func puff(onDark: Bool, in context: CGContext) {
        let color = HeaderColor(onDark ? 0xAAB8D6 : 0x8F9DA8)
        guard let gradient = CGGradient(
            colorsSpace: nil, colors: [color.cg(0.95), color.cg(0.7), color.cg(0)] as CFArray, locations: [0, 0.45, 1]
        ) else { return }
        context.drawRadialGradient(
            gradient, startCenter: CGPoint(x: 8, y: 8), startRadius: 0, endCenter: CGPoint(x: 8, y: 8), endRadius: 8, options: []
        )
    }

    // MARK: What flies

    /// Paper's are outlines on its page, in one ink.
    private static func flyer(_ theme: Theme, _ kind: Flight.Kind, _ variant: Int, in context: CGContext) {
        let isPetal = kind == .petals
        let colors: [UInt32] = switch (theme, isPetal) {
        case (.dial, true): [0xF7B6C6, 0xFFE9EC, 0xE98BA4, 0xD7B5F0]
        case (.dial, false): [0xFFB35C, 0xE8784A, 0xF1D27A, 0xC9603F]
        case (_, true): [0xEE8FA6, 0xFFF3F2, 0xD9607F, 0xC79BE0]
        case (_, false): [0xD9822B, 0xB8482C, 0xE3AE3C, 0x8C5A2B]
        }
        let fill = theme == .paper ? HeaderColor(0xF3EFE7) : HeaderColor(colors[variant % colors.count])
        let line: CGColor? = switch (theme, isPetal) {
        case (.paper, true): HeaderColor(0xA84A62).cg(0.95)
        case (.paper, false): HeaderColor(0x783E22).cg(0.9)
        case (.frame, true): HeaderColor(0x963C5A).cg(0.4)
        case (.frame, false): HeaderColor(0x461E0A).cg(0.4)
        case (.dial, _): nil
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 9, y: 9)
        context.setLineWidth(theme == .paper ? 1.2 : 0.9)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        let shape = CGMutablePath()
        if isPetal {
            // Notched at its wide end, as a cherry's is.
            let size: CGFloat = 7
            shape.move(to: CGPoint(x: -size, y: 0))
            shape.addCurve(to: CGPoint(x: size, y: -size * 0.25), control1: CGPoint(x: -size * 0.5, y: -size * 1.05), control2: CGPoint(x: size * 0.75, y: -size * 1.05))
            shape.addLine(to: CGPoint(x: size * 0.68, y: 0))
            shape.addLine(to: CGPoint(x: size, y: size * 0.25))
            shape.addCurve(to: CGPoint(x: -size, y: 0), control1: CGPoint(x: size * 0.75, y: size * 1.05), control2: CGPoint(x: -size * 0.5, y: size * 1.05))
        } else {
            let size: CGFloat = 7.4
            shape.move(to: CGPoint(x: -size * 0.8, y: 0))
            shape.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: -size * 0.1, y: -size * 0.95))
            shape.addQuadCurve(to: CGPoint(x: -size * 0.8, y: 0), control: CGPoint(x: -size * 0.1, y: size * 0.95))
        }
        shape.closeSubpath()
        context.addPath(shape)
        context.setFillColor(fill.cg())
        context.fillPath()
        guard let line else { return }
        context.setStrokeColor(line)
        context.addPath(shape)
        context.strokePath()
        if !isPetal {
            // The stem and the middle vein.
            context.strokeLineSegments(between: [CGPoint(x: -8.3, y: 0), CGPoint(x: 4.5, y: 0)])
        }
    }

    /// Low streaks, most of them close to the ground. What crosses the tile's
    /// edge is drawn again on the other side.
    private static func drift(_ theme: Theme, onDark: Bool, in context: CGContext) {
        let size = size(of: .drift(theme, onDark: onDark))
        let color = switch theme {
        case .paper: HeaderColor(0x4A7093)
        case .dial: HeaderColor(0xD5E4FF)
        case .frame: HeaderColor(onDark ? 0xDCE6FB : 0xFFFFFF)
        }
        context.setLineCap(.round)
        for index in 0..<56 {
            // The golden ratio spreads them without a pattern.
            func mix(_ step: Double) -> CGFloat { CGFloat((Double(index) * step + 0.13).truncatingRemainder(dividingBy: 1)) }
            let height = mix(0.754_878)
            let (x, y) = (mix(0.618_034) * size.width, size.height - 2 - height * height * (size.height - 6))
            let length = 12 + mix(0.381_966) * 20
            context.setLineWidth(theme == .paper ? 0.9 : 1 + mix(0.569_840) * 0.9)
            context.setStrokeColor(color.cg((theme == .dial ? 0.45 : 0.85) * (1 - 0.7 * height)))
            for shift in [-size.width, 0, size.width] {
                context.move(to: CGPoint(x: x + shift, y: y))
                context.addQuadCurve(
                    to: CGPoint(x: x + shift + length, y: y + CGFloat(index % 3 - 1) * 0.8),
                    // Nearly straight, bent up or down: arcs would be waves.
                    control: CGPoint(x: x + shift + length * 0.6, y: y + (index.isMultiple(of: 2) ? 0.9 : -0.9))
                )
                context.strokePath()
            }
        }
    }
}

extension HeaderScene {
    /// Dial's Home stands after dark: its city, its trees and its smoke.
    var dialCity: HeaderArt.Part { .dialCity(light, landscape?.season, snow: landscape?.snowLies == true) }
    var dialTrees: [HeaderArt.Part] {
        guard let landscape else { return [] }
        return (0..<SeasonArt.trees).map { .season(.tree(landscape.season, variant: $0, .night, isGrey: true)) }
    }
    var dialPuff: HeaderArt.Part? { puffPart == nil ? nil : .season(.puff(onDark: true)) }

    private var isDark: Bool { palette.isDark }

    /// The trees and the smoke, where the city is drawn.
    var bankLife: [HeaderArt.Part] { treeParts + [puffPart].compactMap { $0 } }

    var treeParts: [HeaderArt.Part] {
        guard let landscape else { return [] }
        return (0..<SeasonArt.trees).map { .season(.tree(landscape.season, variant: $0, light, isGrey: isGrey)) }
    }

    var puffPart: HeaderArt.Part? {
        (landscape?.smoke ?? 0) > 0 ? .season(.puff(onDark: isDark)) : nil
    }

    /// Leaves or petals, one part to a kind of each.
    func flyerParts(_ theme: Theme) -> [HeaderArt.Part] {
        guard let kind = landscape?.flight?.kind, kind != .driftingSnow else { return [] }
        return (0..<SeasonArt.flyers).map { .season(.flyer(theme, kind, variant: $0)) }
    }

    func driftPart(_ theme: Theme) -> HeaderArt.Part? {
        landscape?.flight?.kind == .driftingSnow ? .season(.drift(theme, onDark: theme == .dial || isDark)) : nil
    }
}
