import CoreGraphics
import HestiaKit
import SwiftUI

/// What only Paper's Home draws (#152): Belgrade engraved on the header's
/// hairline, its trees and its smoke. The sky over it is `HeaderSketch`'s. In
/// the header's design points, and like the rest drawn once per look, off the
/// main thread.
enum PaperHomeArt {
    enum Part: Hashable, Sendable {
        /// `isDark`: closer lines, and windows left bare for the lamps.
        case city(isDark: Bool, snow: Bool)
        /// The river under the bank, on Living sky only (#174): Home's city
        /// stands on the hairline over the day's plans.
        case water(isDark: Bool)
        /// Upright: the wind leans the layer.
        case tree(Season, variant: Int)
        /// One curl of smoke.
        case curl
        /// A picture the weather screen has at one pixel a point: beside the
        /// city's fine lines it would look blurred.
        case sharp(HeaderSketch.Part)
    }

    static let trees = 3
    /// The city is a strip along the foot: as wide as the widest iPad needs,
    /// no higher than Kula Belgrade.
    static let citySize = CGSize(width: 1780, height: 84)
    static let cityTop = HeaderArt.designHeight - citySize.height
    /// The hairline, which the houses stand on.
    static let ground = HeaderArt.designHeight
    static let waterSize = CGSize(width: citySize.width, height: 23)
    /// The middle of Kula Belgrade, on Home under the weather's words.
    static let towerX: CGFloat = 380
    static let towerHeight: CGFloat = 80
    /// The whole waterfront: no trees or smoke.
    static let waterfront: ClosedRange<CGFloat> = 264...400
    /// Where the header's words end.
    static let words: CGFloat = 134
    /// How far the sun goes from sunrise to sunset, and its rays reach.
    static let sunTravel: CGFloat = 20
    static let sunRadius: CGFloat = 41

    /// Clear of the waterfront, the bridge and the fortress.
    static let bank = SeasonWays.Bank(
        trees: [
            (36, 28), (67, 22), (160, 24), (214, 27), (236, 22), (424, 24), (440, 28), (482, 29), (508, 23), (806, 24), (905, 25),
            (934, 31), (963, 22), (1164, 27), (1196, 21), (1330, 29), (1362, 22), (1520, 27), (1552, 31), (1700, 25),
        ].map { SeasonWays.TreeSpot(x: $0.0, height: $0.1) },
        foot: ground - 1,
        chimneys: [CGPoint(x: 124, y: 169), CGPoint(x: 456, y: 171), CGPoint(x: 854, y: 170), CGPoint(x: 1430, y: 170)],
        treeSize: CGSize(width: 44, height: 44), treeFoot: CGPoint(x: 22, y: 42), treeHeight: 38, smoke: 1
    )

    static func size(of part: Part) -> CGSize {
        switch part {
        case .city: citySize
        case .water: waterSize
        case .tree: bank.treeSize
        case .curl: CGSize(width: 16, height: 16)
        case .sharp(let part): HeaderSketch.size(of: part)
        }
    }

    static func draw(_ part: Part, in context: CGContext) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch part {
        case .city(let isDark, let snow):
            context.translateBy(x: 0, y: -cityTop)
            City(isDark: isDark, snow: snow, context: context).draw()
        case .water(let isDark): water(isDark: isDark, in: context)
        case .tree(let season, let variant): tree(season, variant, in: context)
        case .curl: curl(in: context)
        case .sharp(let part): HeaderSketch.draw(part, in: context)
        }
    }

    fileprivate static let ink = HeaderColor(0x1D1B18)
    fileprivate static let page = HeaderColor(0xF3EFE7)

    // MARK: The river

    /// Short level strokes, close under the bank and further apart towards the
    /// page, thick where the tower, the pylon and the column are mirrored.
    private static func water(isDark: Bool, in context: CGContext) {
        func mix(_ index: Int, _ step: Double) -> CGFloat { CGFloat((Double(index) * step + 0.21).truncatingRemainder(dividingBy: 1)) }
        let mirrored: [(x: CGFloat, half: CGFloat, depth: CGFloat)] = [
            (towerX, 12, 24), (towerX - 97, 9, 13), (towerX - 74, 9, 13), (640, 3.5, 21), (1021, 3, 13), (1098, 7, 12),
        ]
        var (y, row) = (CGFloat(2.4), 0)
        while y < waterSize.height - 1 {
            let fade = 1 - y / waterSize.height
            context.setLineWidth(0.8)
            context.setStrokeColor(ink.cg((isDark ? 0.55 : 0.42) * (0.35 + 0.65 * fade)))
            var (x, index) = (-30 * mix(row, 0.618_034), row * 31)
            while x < waterSize.width {
                let long = 14 + 44 * mix(index, 0.754_878) * (0.5 + fade)
                context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + long, y: y)])
                x += long + 5 + 34 * mix(index, 0.569_840) * (1.25 - fade)
                index += 1
            }
            context.setStrokeColor(ink.cg((isDark ? 0.85 : 0.68) * (0.4 + 0.6 * fade)))
            context.setLineWidth(1.3)
            for (index, shape) in mirrored.enumerated() where y < shape.depth {
                // Broken by the current.
                let (shift, half) = ((mix(row * 7 + index, 0.618_034) - 0.5) * 4, shape.half * (0.72 + 0.4 * mix(row * 5 + index, 0.754_878)))
                context.strokeLineSegments(between: [CGPoint(x: shape.x + shift - half, y: y), CGPoint(x: shape.x + shift + half, y: y)])
                // A lit window or two, after dark.
                guard isDark, index < 3, (row + index).isMultiple(of: 2) else { continue }
                context.setStrokeColor(HeaderColor(0xF0D9A6).cg())
                context.strokeLineSegments(between: [CGPoint(x: shape.x + shift - half * 0.5, y: y), CGPoint(x: shape.x + shift - half * 0.1, y: y)])
                context.setStrokeColor(ink.cg(0.85 * (0.4 + 0.6 * fade)))
            }
            y += 2.2 + CGFloat(row) * 0.22
            row += 1
        }
    }

    // MARK: Trees and smoke

    private static func tree(_ season: Season, _ variant: Int, in context: CGContext) {
        let (foot, high) = (bank.treeFoot, bank.treeHeight)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: foot.x + x * high, y: foot.y - y * high) }
        func line(_ width: CGFloat, _ x: CGFloat, _ y: CGFloat, _ toX: CGFloat, _ toY: CGFloat) {
            context.setLineWidth(width)
            context.strokeLineSegments(between: [at(x, y), at(toX, toY)])
        }
        context.setStrokeColor(ink.cg(0.75))
        if season == .winter {
            line(1.9, 0, 0, 0, 0.5)
            line(1.3, 0, 0.5, 0.02, 0.96)
            let twist = CGFloat(variant - 1) * 0.04
            for (from, reach, rise) in [(0.32, 0.24, 0.24), (0.46, 0.25, 0.25), (0.6, 0.19, 0.22), (0.74, 0.12, 0.16)] {
                for side in [-1.0, 1.0] {
                    line(1.1, 0, from + twist * side, side * reach, from + twist * side + rise)
                }
            }
            return
        }
        line(1.9, 0, 0, 0, 0.5)
        // The few quiet colours: sage, or a washed-out russet.
        let tint = HeaderColor(season == .autumn ? [0xE4C9B0, 0xE0BFA8, 0xE8D3AE][variant % 3] : [0xD3DAC8, 0xCBD5C4, 0xDADDCB][variant % 3])
        let heaps: [(x: CGFloat, y: CGFloat, across: CGFloat, up: CGFloat)] = switch variant {
        case 0: [(0, 0.46, 0.27, 0.19), (-0.02, 0.66, 0.23, 0.18), (0.01, 0.84, 0.15, 0.14)]
        case 1: [(-0.13, 0.5, 0.21, 0.18), (0.14, 0.53, 0.21, 0.19), (0, 0.76, 0.24, 0.21)]
        default: [(0, 0.42, 0.2, 0.17), (0, 0.63, 0.17, 0.18), (0, 0.83, 0.11, 0.15)]
        }
        for heap in heaps {
            let box = CGRect(
                x: foot.x + (heap.x - heap.across) * high, y: foot.y - (heap.y + heap.up) * high,
                width: 2 * heap.across * high, height: 2 * heap.up * high
            )
            context.setFillColor(tint.cg())
            context.fillEllipse(in: box)
            context.saveGState()
            context.addEllipse(in: box)
            context.clip()
            // Its shaded side.
            context.setStrokeColor(ink.cg(0.32))
            context.setLineWidth(0.8)
            for y in stride(from: box.midY, to: box.maxY, by: 2.2) {
                context.strokeLineSegments(between: [CGPoint(x: box.midX + 1, y: y), CGPoint(x: box.maxX, y: y)])
            }
            context.restoreGState()
            context.setStrokeColor(ink.cg(0.6))
            context.setLineWidth(1.1)
            context.strokeEllipse(in: box)
        }
    }

    /// An open turn of the burin, on a little paper of its own.
    private static func curl(in context: CGContext) {
        context.setFillColor(page.cg(0.75))
        context.fillEllipse(in: CGRect(x: 2, y: 2, width: 12, height: 12))
        context.setStrokeColor(ink.cg(0.8))
        context.setLineWidth(1.4)
        context.addArc(center: CGPoint(x: 8, y: 8), radius: 5.4, startAngle: .pi * 0.9, endAngle: .pi * 2.35, clockwise: false)
        context.addArc(center: CGPoint(x: 8.6, y: 9), radius: 2.4, startAngle: .pi * 0.35, endAngle: .pi * 1.35, clockwise: false)
        context.strokePath()
    }
}

// MARK: The city

/// Every shape is paper first, so that nothing shows through it, then its
/// hatching, then its outline.
private struct City {
    let isDark: Bool
    let snow: Bool
    let context: CGContext

    private let ground = PaperHomeArt.ground
    private let ink = PaperHomeArt.ink
    private let page = PaperHomeArt.page

    enum Hatch { case across, down, slant }

    func draw() {
        hills()
        chimneys()
        town()
        fortress()
        waterfront()
        bridge(at: 640)
        if snow { drifts() }
    }

    /// `tone`: how dark its lines are; at night they are darker.
    private func engrave(
        _ path: CGPath, _ hatch: Hatch = .slant, tone: Double = 0.4, by step: CGFloat = 2.2, outline: Double = 0.7, width: CGFloat = 0.9
    ) {
        context.addPath(path)
        context.setFillColor(page.cg())
        context.fillPath()
        let box = path.boundingBox
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.setStrokeColor(ink.cg(min(tone * (isDark ? 1.4 : 1), 0.9)))
        context.setLineWidth(0.8)
        switch hatch {
        case .across:
            for y in stride(from: box.minY + step / 2, to: box.maxY, by: step) { line(box.minX, y, box.maxX, y) }
        case .down:
            for x in stride(from: box.minX + step / 2, to: box.maxX, by: step) { line(x, box.minY, x, box.maxY) }
        case .slant:
            for x in stride(from: box.minX - box.height, to: box.maxX, by: step * 1.3) { line(x, box.maxY, x + box.height, box.minY) }
        }
        context.restoreGState()
        guard outline > 0 else { return }
        context.addPath(path)
        context.setStrokeColor(ink.cg(outline))
        context.setLineWidth(width)
        context.strokePath()
    }

    private func line(_ x: CGFloat, _ y: CGFloat, _ toX: CGFloat, _ toY: CGFloat) {
        context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: toX, y: toY)])
    }

    private func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGPath {
        CGPath(rect: CGRect(x: x, y: y, width: width, height: height), transform: nil)
    }

    private func shape(_ points: [(CGFloat, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    private func hills() {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -4, y: ground))
        path.addLine(to: CGPoint(x: -4, y: 170))
        for x in stride(from: CGFloat(0), through: PaperHomeArt.citySize.width, by: 10) {
            path.addLine(to: CGPoint(x: x, y: 166 - 7 * sin(x / 173 + 0.6) - 3.5 * sin(x / 71)))
        }
        path.addLine(to: CGPoint(x: PaperHomeArt.citySize.width + 4, y: ground))
        path.closeSubpath()
        engrave(path, .across, tone: snow ? 0.07 : 0.17, by: 3, outline: 0.3, width: 0.8)
    }

    private func chimneys() {
        for top in PaperHomeArt.bank.chimneys {
            engrave(box(top.x - 2, top.y, 4, ground - top.y), .down, tone: 0.6, by: 1.6)
            engrave(box(top.x - 2.8, top.y, 5.6, 2), .down, tone: 0.6, by: 1.6)
        }
    }

    /// Low houses along the hairline.
    private func town() {
        // The golden ratio spreads the sizes without a pattern.
        func mix(_ index: Int, _ step: Double) -> CGFloat { CGFloat((Double(index) * step + 0.21).truncatingRemainder(dividingBy: 1)) }
        var (x, index): (CGFloat, Int) = (-6, 0)
        while x < PaperHomeArt.citySize.width {
            let (a, b, c) = (mix(index, 0.618_034), mix(index, 0.754_878), mix(index, 0.569_840))
            let (width, height) = (13 + a * 14, 7 + b * b * 13)
            let top = ground - height
            engrave(box(x, top, width, height), c < 0.5 ? .slant : .down, tone: 0.26 + 0.2 * a, by: c < 0.5 ? 2.2 : 2.6, outline: 0.6)
            if c > 0.45 {
                engrave(shape([(x - 1.2, top), (x + width / 2, top - 5), (x + width + 1.2, top)]), .across, tone: snow ? 0 : 0.5, by: 1.7, outline: 0.65)
            } else if snow {
                engrave(box(x - 0.8, top - 2, width + 1.6, 2.6), tone: 0, outline: 0.55)
            }
            windows(x: x, top: top, width: width, height: height, seed: index)
            x += width + c * 5
            index += 1
        }
    }

    /// Bare paper: by day a few, after dark the lit ones.
    private func windows(x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat, seed: Int) {
        guard height > 8 else { return }
        for (row, y) in stride(from: top + 3, to: ground - 4, by: 5).enumerated() {
            for (column, across) in stride(from: x + 3, to: x + width - 4, by: 5.2).enumerated() where (seed * 7 + row * 5 + column * 3) % (isDark ? 5 : 4) < 2 {
                let window = CGRect(x: across, y: y, width: 2.2, height: 2.8)
                context.setFillColor(isDark ? HeaderColor(0xF0D9A6).cg() : page.cg())
                context.fill([window.insetBy(dx: -0.4, dy: -0.4)])
                context.setStrokeColor(ink.cg(0.55))
                context.setLineWidth(0.5)
                context.stroke(window)
            }
        }
    }

    /// The Belgrade Waterfront (#174), the proportions of Frame's: Kula
    /// Belgrade, the residential towers and the long low mall on the quay.
    private func waterfront() {
        let tower = PaperHomeArt.towerX
        for (x, width, height) in [(-106.0, 17.0, 33.0), (-83.0, 17.0, 33.0), (-57.0, 14.0, 21.0), (-39.0, 14.0, 26.0)] as [(CGFloat, CGFloat, CGFloat)] {
            residence(tower + x, width: width, height: height)
        }
        // The mall under its folded roof.
        engrave(box(tower - 112, ground - 8, 94, 8), .down, tone: 0.6, by: 2.9, outline: 0.6)
        let roof: [(CGFloat, CGFloat)] = [(-116, -8), (-108, -11), (-90, -8.8), (-72, -12), (-54, -9.2), (-36, -11.4), (-15, -8.2)]
        engrave(
            shape((roof + roof.reversed().map { ($0.0, $0.1 + 2.6) }).map { (tower + $0.0, ground + $0.1) }),
            .across, tone: snow ? 0 : 0.12, by: 1.3, outline: 0.75, width: 0.8
        )
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: tower, y: ground)
        kula()
    }

    /// Flats behind their balconies.
    private func residence(_ x: CGFloat, width: CGFloat, height: CGFloat) {
        let (top, side) = (ground - height, width * 0.3)
        engrave(box(x, top, width, height), .across, tone: 0.42, by: 2.7, outline: 0.65, width: 0.8)
        shade(box(x + width - side, top, side, height), .down, tone: 0.42, by: 1.5)
        engrave(box(x + 2, top - 2, width - 5, 2), .across, tone: snow ? 0 : 0.5, by: 1.2, outline: 0.6, width: 0.7)
        lights(from: x + 1.6, to: x + width - side - 1.4, top: top + 2.7, foot: ground - 13, by: 5.4, seed: Int(x))
        if snow { engrave(box(x - 0.8, top - 1, width + 1.6, 2), tone: 0, outline: 0.55, width: 0.7) }
    }

    /// Lines over what is there already.
    private func shade(_ path: CGPath, _ hatch: Hatch, tone: Double, by step: CGFloat) {
        let box = path.boundingBox
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.setStrokeColor(ink.cg(min(tone * (isDark ? 1.3 : 1), 0.9)))
        context.setLineWidth(0.7)
        if hatch == .down {
            for x in stride(from: box.minX + step / 2, to: box.maxX, by: step) { line(x, box.minY, x, box.maxY) }
        } else {
            for x in stride(from: box.minX - box.height, to: box.maxX, by: step) { line(x, box.maxY, x + box.height, box.minY) }
        }
        context.restoreGState()
    }

    /// Lit windows between the floors, after dark only.
    private func lights(from left: CGFloat, to right: CGFloat, top: CGFloat, foot: CGFloat, by step: CGFloat, seed: Int) {
        guard isDark else { return }
        context.setFillColor(HeaderColor(0xF0D9A6).cg())
        for (row, y) in stride(from: top, to: foot, by: step).enumerated() {
            for (column, x) in stride(from: left, to: right - 1.6, by: 3.1).enumerated() where (abs(seed) + row * 5 + column * 3) % 7 < 3 {
                context.fill([CGRect(x: x, y: y, width: 2.3, height: 1.8)])
            }
        }
    }

    /// Kula Belgrade: a slender foot, walls that lean out through the turn, the
    /// wide body behind balconies and a bare glass crown with round shoulders.
    private func kula() {
        let height = PaperHomeArt.towerHeight
        let (foot, turn, body, crown) = (CGFloat(-7), CGFloat(-25), CGFloat(-39), CGFloat(-70))
        let (narrow, wide, top) = (CGFloat(9.2), CGFloat(12.6), CGFloat(11.8))
        func side(_ path: CGMutablePath, _ sign: CGFloat, up: Bool) {
            if up {
                path.move(to: CGPoint(x: sign * narrow, y: foot))
                path.addLine(to: CGPoint(x: sign * narrow, y: turn))
                path.addCurve(to: CGPoint(x: sign * wide, y: body), control1: CGPoint(x: sign * narrow, y: turn - 6), control2: CGPoint(x: sign * wide, y: body + 7))
                path.addLine(to: CGPoint(x: sign * top, y: crown))
            } else {
                path.addLine(to: CGPoint(x: sign * wide, y: body))
                path.addCurve(to: CGPoint(x: sign * narrow, y: turn), control1: CGPoint(x: sign * wide, y: body + 7), control2: CGPoint(x: sign * narrow, y: turn - 6))
                path.addLine(to: CGPoint(x: sign * narrow, y: foot))
            }
        }
        let outline = CGMutablePath()
        side(outline, -1, up: true)
        outline.addCurve(to: CGPoint(x: -top + 6, y: -height + 0.7), control1: CGPoint(x: -top, y: -height + 3.4), control2: CGPoint(x: -top + 1.8, y: -height + 1.2))
        outline.addCurve(to: CGPoint(x: top - 6, y: -height + 0.7), control1: CGPoint(x: -2, y: -height - 0.2), control2: CGPoint(x: 2, y: -height - 0.2))
        outline.addCurve(to: CGPoint(x: top, y: crown), control1: CGPoint(x: top - 1.8, y: -height + 1.2), control2: CGPoint(x: top, y: -height + 3.4))
        side(outline, 1, up: false)
        outline.closeSubpath()
        engrave(outline, .across, tone: 0, outline: 0)

        context.saveGState()
        context.addPath(outline)
        context.clip()
        // The shaded walls: the body's right, and the turn's, leaning out.
        shade(box(5.6, crown, 9, body - crown), .down, tone: 0.55, by: 1.4)
        shade(shape([(5.6, body), (14, body), (narrow, turn), (narrow, foot), (narrow - 5, foot), (narrow - 5, turn)]), .down, tone: 0.6, by: 1.4)
        shade(box(5.6, -height, 9, height + crown), .down, tone: 0.3, by: 1.8)
        // The turn's lit wall is bare but for a few slanting lines.
        shade(shape([(-14, body), (5.6, body), (narrow - 5, turn), (-narrow, turn)]), .slant, tone: 0.22, by: 3.6)
        context.setStrokeColor(ink.cg(0.35))
        context.setLineWidth(0.6)
        for y in stride(from: foot - 3, to: turn, by: -3) { line(-narrow, y, narrow, y) }
        lights(from: -narrow + 1.4, to: narrow - 5, top: turn + 1, foot: foot - 3, by: 6, seed: 3)
        lights(from: -10.6, to: 5.4, top: crown + 1.5, foot: body - 2, by: 5.4, seed: 8)
        context.restoreGState()

        context.setStrokeColor(ink.cg(isDark ? 0.85 : 0.7))
        context.setLineWidth(0.95)
        for y in stride(from: body, through: crown - 0.1, by: -2.7) {
            let half = wide + 0.9 - (body - y) / (body - crown) * (wide - top)
            line(-half, y, half, y)
        }
        context.addPath(outline)
        context.setStrokeColor(ink.cg(0.8))
        context.setLineWidth(1)
        context.strokePath()
        // The hall and the podium's disc over it.
        engrave(box(-14.5, -6, 29, 6), .down, tone: 0.55, by: 2.4, outline: 0.65, width: 0.8)
        let disc = CGPath(ellipseIn: CGRect(x: -20, y: -9, width: 40, height: 3.8), transform: nil)
        engrave(disc, tone: 0, outline: 0.8, width: 0.9)
        guard snow else { return }
        let cap = CGMutablePath()
        cap.move(to: CGPoint(x: -top + 1, y: -height + 3))
        cap.addCurve(to: CGPoint(x: top - 1, y: -height + 3), control1: CGPoint(x: -5, y: -height - 1.8), control2: CGPoint(x: 5, y: -height - 1.8))
        cap.addQuadCurve(to: CGPoint(x: -top + 1, y: -height + 3), control: CGPoint(x: 0, y: -height + 2.4))
        engrave(cap, tone: 0, outline: 0.6, width: 0.8)
    }

    /// The Ada Bridge, its one pylon a needle.
    private func bridge(at x: CGFloat) {
        let (top, road) = (ground - 66, ground - 9)
        context.setStrokeColor(ink.cg(isDark ? 0.62 : 0.5))
        context.setLineWidth(0.7)
        for index in 1...10 {
            let step = CGFloat(index)
            line(x, top + step * 2.6, x - step * 12.6, road)
            line(x, top + step * 2.6, x + step * 9.6, road)
        }
        for pier in [-104, -58, 46, 84] as [CGFloat] { engrave(box(x + pier, road, 3, 9), .down, tone: 0.7, by: 1.2) }
        engrave(box(x - 138, road - 1.5, 246, 3), .across, tone: 0.7, by: 1.2, outline: 0.75)
        engrave(shape([(x - 7, ground), (x - 1.2, top), (x + 1.2, top), (x + 7, ground), (x + 3, ground), (x, ground - 34), (x - 3, ground)]), .down, tone: 0.7, by: 1.3)
    }

    /// The fortress on its hill, and Pobednik on his column.
    private func fortress() {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 1066, y: ground)
        let hill = CGMutablePath()
        hill.move(to: CGPoint(x: -78, y: 0))
        hill.addCurve(to: CGPoint(x: -34, y: -15), control1: CGPoint(x: -62, y: -2), control2: CGPoint(x: -52, y: -14))
        hill.addCurve(to: CGPoint(x: 44, y: -14), control1: CGPoint(x: -10, y: -17), control2: CGPoint(x: 24, y: -17))
        hill.addCurve(to: CGPoint(x: 88, y: 0), control1: CGPoint(x: 62, y: -11), control2: CGPoint(x: 74, y: -1))
        hill.closeSubpath()
        engrave(hill, .slant, tone: snow ? 0.06 : 0.28, by: 2.6)
        engrave(box(-22, -23, 62, 9), .across, tone: 0.34, by: 2.2)
        for x in stride(from: CGFloat(-22), through: 36, by: 6.4) { engrave(box(x, -25.4, 3.6, 2.8), tone: 0.3, outline: 0.65, width: 0.7) }
        for (x, top, width) in [(-9.0, -34.0, 9.0), (6.0, -34.0, 9.0), (27.0, -37.0, 11.0)] { engrave(box(x, top, width, -top - 14), .down, tone: 0.42, by: 2) }
        engrave(shape([(25, -37), (32.5, -48), (40, -37)]), .down, tone: snow ? 0.12 : 0.65, by: 1.8)
        // The column, the figure and his sword.
        engrave(box(-49, -17.5, 9, 3.4), tone: 0.2)
        engrave(box(-46, -38, 3, 20.5), .down, tone: 0.3, by: 1.5)
        engrave(box(-47.2, -39.6, 5.4, 1.8), tone: 0.2)
        context.setFillColor(ink.cg(0.85))
        context.fillEllipse(in: CGRect(x: -45.9, y: -51, width: 2.8, height: 2.8))
        context.addPath(shape([(-46, -48), (-43, -48), (-42.6, -39.8), (-46.4, -39.8)]))
        context.fillPath()
        context.setStrokeColor(ink.cg(0.85))
        context.setLineWidth(0.9)
        line(-46, -47.4, -49.4, -48.4)
        line(-43, -47.4, -40.8, -45.6)
        line(-40.8, -46.8, -40.6, -40)
    }

    /// Snow against the houses, its shade by the hairline.
    private func drifts() {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -4, y: ground + 3))
        for x in stride(from: CGFloat(-4), through: PaperHomeArt.citySize.width + 4, by: 6) {
            path.addLine(to: CGPoint(x: x, y: ground - 4.6 - 1.5 * sin(x / 43) - 1.1 * sin(x / 17 + 1)))
        }
        path.addLine(to: CGPoint(x: PaperHomeArt.citySize.width + 4, y: ground + 3))
        path.closeSubpath()
        engrave(path, .across, tone: 0, outline: 0.6)
    }
}

extension HeaderArt.Part {
    /// The same for Paper's Home.
    var sharp: HeaderArt.Part {
        guard case .sketch(let part) = self, HeaderSketch.isSoft(part) else { return self }
        return .paperHome(.sharp(part))
    }
}

extension HeaderScene {
    /// Every picture of Paper's Home: its weather screen's sky, and the city.
    var paperHomeParts: [HeaderArt.Part] { sketchParts(.paper).map(\.sharp) + [paperCity] + paperTrees + [paperCurl].compactMap { $0 } }

    var paperCity: HeaderArt.Part { .paperHome(.city(isDark: light == .night, snow: landscape?.snowLies == true)) }

    var paperWater: HeaderArt.Part { .paperHome(.water(isDark: light == .night)) }

    var paperTrees: [HeaderArt.Part] {
        guard let landscape else { return [] }
        return (0..<PaperHomeArt.trees).map { .paperHome(.tree(landscape.season, variant: $0)) }
    }

    var paperCurl: HeaderArt.Part? { (landscape?.smoke ?? 0) > 0 ? .paperHome(.curl) : nil }
}
