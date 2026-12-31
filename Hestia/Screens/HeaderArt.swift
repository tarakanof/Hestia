import CoreGraphics
import Foundation
import HestiaKit

/// Hestia's own drawing of Belgrade for Frame's header (#115): the Belgrade
/// Waterfront, the Ada Bridge and the fortress with Pobednik over the river.
/// Every shape is drawn here, in the header's points at `designHeight`.
enum HeaderArt {
    /// One picture of the scene. Each is drawn once per look, never per frame.
    enum Part: Hashable, Sendable {
        case stars
        case sun(HeaderScene.Light)
        /// By its phase, in steps of `moonStep` degrees.
        case moon(step: Int)
        /// `level` 1 (a few) to 4 (overcast).
        case clouds(HeaderScene.Light, isGrey: Bool, level: Int, isNear: Bool)
        /// The hedges by the season, none under Calm; `snow`: it lies on the
        /// bank and the roofs (#151).
        case city(HeaderScene.Light, isGrey: Bool, Season?, snow: Bool)
        case fall(HeaderScene.Fall, onDark: Bool, isWindy: Bool)
        case gusts(onDark: Bool)
        /// One of two shapes (#150).
        case bolt(variant: Int, onDark: Bool)
        case hailstone
        /// Fog's banks, the far ones and the near.
        case banks(HeaderScene.Light, isGrey: Bool, isNear: Bool)
        /// Paper's and Dial's (#147).
        case sketch(HeaderSketch.Part)
        /// Trees, smoke and what flies (#151).
        case season(SeasonArt.Part)
        /// The city on Paper's Home (#152).
        case paperHome(PaperHomeArt.Part)
        /// Frame's city after dark, whatever the hour, on Dial's own page.
        case dialCity(HeaderScene.Light, Season?, snow: Bool)

        /// Any theme's Moon.
        var isMoon: Bool {
            switch self {
            case .moon, .sketch(.moon): true
            default: false
            }
        }
    }

    /// A drawn part. The bitmap never changes, so it may cross threads.
    struct Tile: @unchecked Sendable {
        let image: CGImage
        /// In points.
        let size: CGSize
    }

    /// A part at a size: what is drawn once and kept.
    struct Picture: Hashable, Sendable {
        let part: Part
        /// The header's height it is drawn for.
        let height: CGFloat
        /// To a point.
        let pixels: CGFloat
        /// Only this much of its width, in design points.
        var cut: ClosedRange<CGFloat>?
    }

    static let designHeight: CGFloat = 192
    /// Wide enough for every iPad's landscape, so that Glance and Active,
    /// beside the rail, share one picture, cut on the right.
    static let designWidth: CGFloat = 1280
    static let waterline: CGFloat = 156
    /// Where the bank meets the water while the city is drawn.
    private static let ground: CGFloat = 142
    static let sunSize = CGSize(width: 130, height: 130)
    static let moonRadius: CGFloat = 20
    /// About half a day of the phase: one picture lasts a night.
    static let moonStep = 6.0
    static let boltSize = CGSize(width: 70, height: 150)
    static let stoneSize = CGSize(width: 11, height: 11)

    static func size(of part: Part) -> CGSize {
        switch part {
        case .stars, .city, .dialCity: CGSize(width: designWidth, height: designHeight)
        case .sun, .moon: sunSize
        case .clouds(_, _, _, let isNear): CGSize(width: isNear ? 940 : 780, height: 140)
        case .fall: CGSize(width: 192, height: designHeight)
        case .gusts: CGSize(width: 700, height: 140)
        case .bolt: boltSize
        case .hailstone: stoneSize
        case .banks(_, _, let isNear): CGSize(width: isNear ? 940 : 780, height: designHeight)
        case .sketch(let part): HeaderSketch.size(of: part)
        case .season(let part): SeasonArt.size(of: part)
        case .paperHome(let part): PaperHomeArt.size(of: part)
        }
    }

    /// Draws `part` for a header `height` points high. Safe on any thread.
    static func draw(_ part: Part, height: CGFloat, scale: CGFloat) -> Tile? { draw(picture(part, height: height, scale: scale)) }

    static func picture(_ part: Part, height: CGFloat, scale: CGFloat) -> Picture {
        // Clouds and fog are soft: one pixel a point is enough, and a quarter of the memory.
        let isSoft = switch part {
        case .clouds, .banks: true
        case .sketch(let sketch): HeaderSketch.isSoft(sketch)
        case .season(let part): SeasonArt.isSoft(part)
        default: false
        }
        return Picture(part: part, height: height, pixels: isSoft ? 1 : scale)
    }

    static func draw(_ picture: Picture) -> Tile? {
        let (part, pixels) = (picture.part, picture.pixels)
        let factor = picture.height / designHeight
        var design = size(of: part)
        if let cut = picture.cut { design.width = cut.upperBound - cut.lowerBound }
        // Whole pixels, so a tile meets its copy without a seam.
        let (width, rows) = ((design.width * factor * pixels).rounded(), (design.height * factor * pixels).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: Int(width), height: Int(rows), bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.translateBy(x: 0, y: rows)
        context.scaleBy(x: width / design.width, y: -rows / design.height)
        if let cut = picture.cut { context.translateBy(x: -cut.lowerBound, y: 0) }
        switch part {
        case .stars: stars(in: context)
        case .sun(let light): sun(light, in: context)
        case .moon(let step): moon(MoonPhase(elongation: Double(step) * moonStep), in: context)
        case .clouds(let light, let isGrey, let level, let isNear):
            clouds(HeaderPalette(light, isGrey: isGrey), level: level, isNear: isNear, width: design.width, in: context)
        case .city(let light, let isGrey, let season, let snow):
            city(HeaderPalette(light, isGrey: isGrey), season, snow: snow, in: context)
        case .dialCity(let light, let season, let snow): city(HeaderPalette(onDial: light), season, snow: snow, in: context)
        case .fall(let fall, let onDark, let isWindy):
            self.fall(fall, onDark: onDark, isWindy: isWindy, tile: design, in: context)
        case .gusts(let onDark):
            gusts(
                [(40, 134, 120, 6), (92, 139, 70, 0), (270, 9, 110, 0), (430, 131, 140, 7), (520, 138, 60, 0)],
                width: 1.7, HeaderColor(0xFFFFFF).cg(onDark ? 0.28 : 0.75), in: context
            )
        case .bolt(let variant, let onDark):
            // Yellow on the night; on a day's grey an amber edge holds it.
            let core = HeaderColor(0xFFFDF0)
            bolt(variant, strokes: (onDark ? [] : [(6, HeaderColor(0xB97A10).cg(0.85))]) + [
                (12, HeaderColor(0xFFECAA).cg(0.18)), (6, HeaderColor(0xFFECAA).cg(onDark ? 0.4 : 0.2)),
                (onDark ? 2.4 : 2.8, core.cg()),
            ], in: context)
        case .hailstone:
            stone(fill: HeaderColor(0xF6FAFF).cg(), line: HeaderColor(0x425C82).cg(0.85), in: context)
        case .banks(let light, let isGrey, let isNear):
            let palette = HeaderPalette(light, isGrey: isGrey)
            banks(palette.mist, alpha: palette.isDark ? 0.7 : 0.85, isNear: isNear, width: design.width, in: context)
        case .sketch(let sketch): HeaderSketch.draw(sketch, in: context)
        case .season(let part): SeasonArt.draw(part, in: context)
        case .paperHome(let part): PaperHomeArt.draw(part, in: context)
        }
        return context.makeImage().map { Tile(image: $0, size: CGSize(width: width / pixels, height: rows / pixels)) }
    }

    // MARK: Sky

    private static func stars(in context: CGContext) {
        var random = Seeded(41)
        for _ in 0..<95 {
            let radius = 0.45 + random.next() * 0.75
            context.setFillColor(HeaderColor(0xFFF3D6).cg(0.3 + random.next() * 0.6))
            context.fillEllipse(in: circle(random.next() * designWidth, 4 + pow(random.next(), 1.3) * 118, radius))
        }
    }

    private static func sun(_ light: HeaderScene.Light, in context: CGContext) {
        let isLow = light == .dawn || light == .dusk
        let center = CGPoint(x: sunSize.width / 2, y: sunSize.height / 2)
        let glow = HeaderColor(isLow ? 0xFFC27D : 0xFFE9A8)
        radial([glow.cg(0.75), glow.cg(0.28), glow.cg(0)], at: center, radius: 62, in: context)
        context.setFillColor(HeaderColor(isLow ? 0xFFB45E : 0xFFD257).cg())
        context.fillEllipse(in: circle(center.x, center.y, 20))
        context.setFillColor(HeaderColor(isLow ? 0xFFCB84 : 0xFFE384).cg())
        context.fillEllipse(in: circle(center.x, center.y, 16))
    }

    /// Its dark side stands out a little from the night, and glows by how much
    /// is lit.
    private static func moon(_ phase: MoonPhase, in context: CGContext) {
        let center = CGPoint(x: sunSize.width / 2, y: sunSize.height / 2)
        let disc = circle(center.x, center.y, moonRadius)
        let glow = HeaderColor(0xFFF0CD)
        radial([glow.cg(0.34 * phase.illumination), glow.cg(0.1 * phase.illumination), glow.cg(0)], at: center, radius: 62, in: context)
        context.setFillColor(HeaderColor(0x2E3D63).cg())
        context.fillEllipse(in: disc)
        context.addPath(MoonLit(elongation: phase.elongation).path(in: disc).cgPath)
        context.clip()
        context.setFillColor(HeaderColor(0xF6EBCB).cg())
        context.fill([disc])
        // Hestia's own few seas, so a full disc still reads as the Moon.
        context.setFillColor(HeaderColor(0x968460).cg(0.24))
        for (x, y, radius) in [(-0.32, -0.3, 0.3), (0.2, -0.42, 0.2), (0.32, 0.06, 0.24), (-0.12, 0.28, 0.17), (0.14, 0.58, 0.14)] {
            context.fillEllipse(in: circle(center.x + x * moonRadius, center.y + y * moonRadius, radius * moonRadius))
        }
    }

    /// Flat-bottomed heaps of puffs. What crosses the tile's edge is drawn
    /// again on the other side, so copies join.
    private static func clouds(_ palette: HeaderPalette, level: Int, isNear: Bool, width: CGFloat, in context: CGContext) {
        var random = Seeded(isNear ? 1207 : 577)
        let count = [0, 3, 5, 8, 11][min(max(level, 0), 4)]
        let grow = 0.75 + CGFloat(level) * 0.14
        for index in 0..<count {
            let x = (CGFloat(index) + 0.15 + random.next() * 0.7) / CGFloat(count) * width
            let base = isNear ? 62 + random.next() * 48 : 34 + random.next() * 40
            let half = (isNear ? 62 + random.next() * 52 : 44 + random.next() * 40) * grow
            let rise = (isNear ? 26 + random.next() * 14 : 17 + random.next() * 10) * grow
            let heap = CGMutablePath()
            heap.addRoundedRect(
                in: CGRect(x: -half, y: -rise * 0.42, width: half * 2, height: rise * 0.42),
                cornerWidth: rise * 0.2, cornerHeight: rise * 0.2
            )
            let puffs = 6
            for puff in 0..<puffs {
                let along = (CGFloat(puff) + 0.5) / CGFloat(puffs) * 2 - 1
                let radius = rise * (0.34 + 0.3 * (1 - along * along) + random.next() * 0.14)
                heap.addEllipse(in: circle(along * half * 0.82, -radius * 0.95, radius))
            }
            let opacity = (isNear ? 0.72 : 0.6) + random.next() * 0.2
            for shift in [-width, 0, width] {
                context.saveGState()
                context.translateBy(x: x + shift, y: base)
                context.setAlpha(opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                context.addPath(heap)
                context.clip()
                linear(
                    [palette.cloudLight.cg(), palette.cloudShade.cg(), palette.cloudShade.cg(0)], at: [0, 0.68, 1],
                    from: -rise * 1.35, to: 0, in: context
                )
                context.endTransparencyLayer()
                context.restoreGState()
            }
        }
    }

    // MARK: City

    private static func city(_ palette: HeaderPalette, _ season: Season?, snow: Bool, in context: CGContext) {
        // The bank once, then its reflection upside down in the river.
        let bank = { (context: CGContext) in
            context.saveGState()
            context.translateBy(x: 0, y: waterline - ground)
            hills(palette, snow: snow, in: context)
            town(palette, snow: snow, in: context)
            chimneys(palette, in: context)
            fortress(palette, snow: snow, in: context)
            waterfront(palette, snow: snow, in: context)
            bridge(palette, in: context)
            bushes(palette, season, snow: snow, in: context)
            if snow { snowdrift(palette, in: context) }
            context.restoreGState()
        }
        bank(context)
        let river = CGRect(x: 0, y: waterline, width: designWidth, height: designHeight - waterline)
        context.saveGState()
        context.clip(to: river)
        linear([palette.water.cg(), palette.deep.cg()], at: [0, 1], from: river.minY, to: river.maxY, in: context)
        context.setAlpha(palette.isDark ? 0.4 : 0.26)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.translateBy(x: 0, y: waterline * 1.62)
        context.scaleBy(x: 1, y: -0.62)
        bank(context)
        context.endTransparencyLayer()
        context.restoreGState()
        ripples(palette, in: context)
        if palette.lamps > 0 { lamps(palette, in: context) }
    }

    private static func hills(_ palette: HeaderPalette, snow: Bool, in context: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: ground))
        path.addLine(to: CGPoint(x: 0, y: 128))
        path.addCurve(to: CGPoint(x: 330, y: 127), control1: CGPoint(x: 90, y: 113), control2: CGPoint(x: 220, y: 133))
        path.addCurve(to: CGPoint(x: 760, y: 125), control1: CGPoint(x: 470, y: 119), control2: CGPoint(x: 600, y: 131))
        path.addCurve(to: CGPoint(x: designWidth, y: 118), control1: CGPoint(x: 930, y: 117), control2: CGPoint(x: 1100, y: 126))
        path.addLine(to: CGPoint(x: designWidth, y: ground))
        path.closeSubpath()
        fill(path, snow ? palette.far.mixed(with: palette.snow, 0.6).cg(0.9) : palette.far.cg(0.8), in: context)
    }

    /// Low blocks along the bank, some windows lit after dark.
    private static func town(_ palette: HeaderPalette, snow: Bool, in context: CGContext) {
        var random = Seeded(2026)
        var x: CGFloat = -6
        while x < designWidth {
            let width = 9 + random.next() * 15
            let height = 5 + pow(random.next(), 1.6) * 13
            let block = CGRect(x: x, y: 140 - height, width: width, height: height + 3)
            context.setFillColor(palette.town.mixed(with: palette.far, random.next() * 0.5).cg())
            context.fill([block])
            if random.next() > 0.55 {
                // A pitched roof.
                polygon([(x - 1, block.minY), (x + width / 2, block.minY - 3.5), (x + width + 1, block.minY)], (snow ? palette.snow : palette.roof).cg(), in: context)
            } else if snow {
                context.setFillColor(palette.snow.cg())
                context.fill([CGRect(x: x - 0.3, y: block.minY - 0.6, width: width + 0.6, height: 1.6)])
            }
            for column in stride(from: x + 2.5, to: x + width - 3, by: 3.6) {
                for row in stride(from: block.minY + 2, to: 137, by: 3.8) {
                    let isLit = random.next() < 0.42
                    guard palette.lamps > 0, isLit else { continue }
                    context.setFillColor(HeaderColor(0xFFD78A).cg(palette.lamps * 0.85))
                    context.fill([CGRect(x: column, y: row, width: 1.3, height: 1.7)])
                }
            }
            x += width + random.next() * 5
        }
        context.setFillColor((snow ? palette.snow : palette.land).cg())
        context.fill([CGRect(x: 0, y: 139.5, width: designWidth, height: ground - 139.5)])
    }

    /// Stacks for the smoke to come out of, whether it does or not.
    private static func chimneys(_ palette: HeaderPalette, in context: CGContext) {
        for top in SeasonWays.chimneys {
            let high = top.y - (waterline - ground)
            context.setFillColor(palette.town.mixed(with: palette.roof, 0.35).cg())
            context.fill([CGRect(x: top.x - 1.5, y: high, width: 3, height: 140 - high), CGRect(x: top.x - 2.1, y: high + 1, width: 4.2, height: 1.4)])
        }
    }

    /// The bank under snow: uneven, over the feet of the houses.
    private static func snowdrift(_ palette: HeaderPalette, in context: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: ground))
        for x in stride(from: CGFloat(0), through: designWidth, by: 8) {
            path.addLine(to: CGPoint(x: x, y: 139.2 - 1.1 * sin(x / 41) - 0.8 * sin(x / 17 + 1)))
        }
        path.addLine(to: CGPoint(x: designWidth, y: ground))
        path.closeSubpath()
        fill(path, palette.snow.cg(), in: context)
        // Its shaded edge by the water, so it isn't a cut-out.
        context.setFillColor(palette.snow.mixed(with: palette.far, 0.45).cg())
        context.fill([CGRect(x: 0, y: ground - 0.9, width: designWidth, height: 0.9)])
    }

    /// The middle of Kula Belgrade. On Home it stands between the clock and the
    /// weather, the one place with nothing over it.
    static let towerX: CGFloat = 209
    /// Half its width, balconies and all.
    static let towerHalf: CGFloat = 12.5
    static let towerHeight: CGFloat = 77
    /// The whole waterfront, from the mall to the podium: no trees, smoke or lamps.
    static let waterfront: ClosedRange<CGFloat> = 96...228

    /// The Belgrade Waterfront (#174): Kula Belgrade, residential towers and
    /// the long low mall on the quay.
    private static func waterfront(_ palette: HeaderPalette, snow: Bool, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 0, y: 140)
        residence(palette, x: 103, width: 16, height: 30, snow: snow, seed: 5, in: context)
        residence(palette, x: 124, width: 16, height: 30, snow: snow, seed: 11, in: context)
        residence(palette, x: 149, width: 13, height: 20, snow: snow, seed: 23, in: context)
        residence(palette, x: 167, width: 14, height: 24, snow: snow, seed: 37, in: context)
        mall(palette, snow: snow, in: context)
        context.translateBy(x: towerX, y: 0)
        tower(palette, snow: snow, in: context)
    }

    /// Flats behind white balconies, a floor at a time.
    private static func residence(
        _ palette: HeaderPalette, x: CGFloat, width: CGFloat, height: CGFloat, snow: Bool, seed: UInt64, in context: CGContext
    ) {
        var random = Seeded(seed)
        let side = width * 0.3
        context.setFillColor(palette.glass.mixed(with: palette.town, 0.45).cg())
        context.fill([CGRect(x: x, y: -height, width: width - side, height: height)])
        context.setFillColor(palette.glassShade.mixed(with: palette.town, 0.45).cg())
        context.fill([CGRect(x: x + width - side, y: -height, width: side, height: height)])
        for y in stride(from: -height + 1.6, to: -4, by: 2.6) {
            context.setFillColor(palette.stone.cg(palette.isDark ? 0.34 : 0.95))
            context.fill([CGRect(x: x - 0.5, y: y, width: width - side + 0.5, height: 0.9)])
            context.setFillColor(palette.stoneShade.cg(palette.isDark ? 0.24 : 0.85))
            context.fill([CGRect(x: x + width - side, y: y, width: side + 0.5, height: 0.9)])
            lit(palette, x: x + 0.8, to: x + width - 1.6, y: y + 1, chance: 0.4, &random, in: context)
        }
        // The set-back top floor.
        context.setFillColor(palette.stoneShade.cg(palette.isDark ? 0.5 : 1))
        context.fill([CGRect(x: x + 2, y: -height - 1.6, width: width - 5, height: 1.8)])
        guard snow else { return }
        context.setFillColor(palette.snow.cg())
        context.fill([CGRect(x: x - 0.4, y: -height - 0.7, width: width + 0.8, height: 1.4), CGRect(x: x + 1.6, y: -height - 2.4, width: width - 4.2, height: 1.3)])
    }

    /// Some windows of one floor, after dark.
    private static func lit(
        _ palette: HeaderPalette, x: CGFloat, to end: CGFloat, y: CGFloat, chance: CGFloat, _ random: inout Seeded, in context: CGContext
    ) {
        for window in stride(from: x, to: end, by: 2.1) {
            let isLit = random.next() < chance
            guard palette.lamps > 0, isLit else { continue }
            context.setFillColor(HeaderColor(0xFFD78A).cg(palette.lamps * (0.6 + 0.35 * random.next())))
            context.fill([CGRect(x: window, y: y, width: 1.4, height: 1.1)])
        }
    }

    /// Long and low under a folded roof with grass on it, glazed to the quay.
    private static func mall(_ palette: HeaderPalette, snow: Bool, in context: CGContext) {
        context.setFillColor(palette.glassShade.cg())
        context.fill([CGRect(x: 99, y: -7, width: 92, height: 7)])
        context.setFillColor(palette.lamps > 0 ? HeaderColor(0xFFD78A).cg(palette.lamps * 0.7) : palette.glassLight.cg(0.8))
        for x in stride(from: CGFloat(100.5), to: 189, by: 4.4) { context.fill([CGRect(x: x, y: -4.6, width: 3, height: 3.2)]) }
        let roof: [(CGFloat, CGFloat)] = [(96, -7.4), (103, -9.6), (121, -8), (138, -10.8), (156, -8.4), (174, -10.2), (193, -7.6)]
        let edge = roof.reversed().map { ($0.0, $0.1 + 2.2) }
        polygon(roof + edge, palette.stone.mixed(with: palette.town, palette.isDark ? 0.62 : 0.12).cg(), in: context)
        let top = snow ? palette.snow : palette.land.mixed(with: palette.copper, 0.35)
        polygon(roof + roof.reversed().map { ($0.0, $0.1 + 0.9) }, top.cg(), in: context)
    }

    /// Kula Belgrade: the foot shows its narrow side and the body, turned a
    /// quarter over it, its wide one, so the walls lean out between them.
    /// Balconies line the body; the crown is bare glass with round shoulders.
    private static func tower(_ palette: HeaderPalette, snow: Bool, in context: CGContext) {
        let (foot, turn, body, crown) = (CGFloat(-7), CGFloat(-24), CGFloat(-37), CGFloat(-67))
        let (narrow, wide, top) = (CGFloat(8.7), CGFloat(11.8), CGFloat(11))
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: -narrow - 0.7, y: foot))
        outline.addLine(to: CGPoint(x: -narrow, y: turn))
        outline.addCurve(to: CGPoint(x: -wide, y: body), control1: CGPoint(x: -narrow, y: turn - 6), control2: CGPoint(x: -wide, y: body + 7))
        // The shoulders, and the roof a little bowed between them.
        func roof(_ path: CGMutablePath) {
            path.addCurve(to: CGPoint(x: -top + 5.6, y: -towerHeight + 0.7), control1: CGPoint(x: -top + 0.1, y: -towerHeight + 3.4), control2: CGPoint(x: -top + 1.6, y: -towerHeight + 1.2))
            path.addCurve(to: CGPoint(x: top - 5.6, y: -towerHeight + 0.7), control1: CGPoint(x: -2, y: -towerHeight - 0.2), control2: CGPoint(x: 2, y: -towerHeight - 0.2))
            path.addCurve(to: CGPoint(x: top, y: crown), control1: CGPoint(x: top - 1.6, y: -towerHeight + 1.2), control2: CGPoint(x: top - 0.1, y: -towerHeight + 3.4))
        }
        outline.addLine(to: CGPoint(x: -top, y: crown))
        roof(outline)
        outline.addLine(to: CGPoint(x: wide, y: body))
        outline.addCurve(to: CGPoint(x: narrow, y: turn), control1: CGPoint(x: wide, y: body + 7), control2: CGPoint(x: narrow, y: turn - 6))
        outline.addLine(to: CGPoint(x: narrow + 0.7, y: foot))
        outline.closeSubpath()
        fill(outline, palette.glass.cg(), in: context)

        context.saveGState()
        context.addPath(outline)
        context.clip()
        // The body's shaded side.
        context.setFillColor(palette.glassShade.cg())
        context.fill([CGRect(x: 5.4, y: crown - 12, width: 8, height: body - crown + 12)])
        // The turn: a lit wall leans out to the left, a dark one to the right.
        polygon([(-12.5, body), (5.4, body), (narrow - 5, turn), (-narrow, turn)], palette.glassLight.mixed(with: palette.glass, 0.35).cg(), in: context)
        polygon([(5.4, body), (12.5, body), (narrow + 1, turn), (narrow - 5, turn)], palette.glassShade.cg(), in: context)
        // The foot's own shaded side.
        context.setFillColor(palette.glassShade.cg())
        context.fill([CGRect(x: narrow - 5, y: turn, width: 7, height: foot - turn)])
        // The crown has more of the sky in it.
        context.setFillColor(palette.glassLight.cg())
        context.fill([CGRect(x: -12, y: crown - 12, width: 17.4, height: 12)])
        context.setFillColor(palette.glassLight.mixed(with: palette.glassShade, 0.55).cg())
        context.fill([CGRect(x: 5.4, y: crown - 12, width: 8, height: 12)])
        // The foot's and the turn's floors are fine lines.
        context.setFillColor(palette.stone.cg(palette.isDark ? 0.2 : 0.5))
        for y in stride(from: foot - 2.6, to: body + 1, by: -2.6) { context.fill([CGRect(x: -13, y: y, width: 26, height: 0.5)]) }
        var random = Seeded(174)
        for y in stride(from: foot - 2, to: body + 1, by: -2.6) { lit(palette, x: -narrow + 0.8, to: narrow - 1, y: y, chance: 0.42, &random, in: context) }
        for y in stride(from: body - 1.6, to: crown + 1, by: -2.5) { lit(palette, x: -10.4, to: 10.6, y: y, chance: 0.38, &random, in: context) }
        context.restoreGState()

        // The balconies stand out over the walls.
        for y in stride(from: body, through: crown, by: -2.5) {
            let half = wide + 0.7 - (body - y) / (body - crown) * (wide - top)
            context.setFillColor(palette.stone.cg(palette.isDark ? 0.5 : 0.95))
            context.fill([CGRect(x: -half, y: y, width: half + 5.4, height: 0.95)])
            context.setFillColor(palette.stoneShade.cg(palette.isDark ? 0.36 : 0.9))
            context.fill([CGRect(x: 5.4, y: y, width: half - 5.4, height: 0.95)])
        }
        // The podium's disc, and its hall under it.
        context.setFillColor(palette.lamps > 0 ? HeaderColor(0xFFD78A).mixed(with: palette.glass, 1 - palette.lamps * 0.75).cg() : palette.glassLight.cg())
        context.fill([CGRect(x: -14, y: -6, width: 28, height: 6)])
        context.setFillColor(palette.glassShade.cg())
        for x in stride(from: CGFloat(-14), through: 13.2, by: 3.4) { context.fill([CGRect(x: x, y: -6, width: 0.8, height: 6)]) }
        let disc = CGRect(x: -19, y: -8.2, width: 38, height: 3.2)
        context.setFillColor((snow ? palette.snow : palette.isDark ? palette.stone.mixed(with: palette.town, 0.35) : palette.stone).cg())
        context.fillEllipse(in: disc)
        // The roof's edge: lit after dark, or under snow.
        let rim = CGMutablePath()
        rim.move(to: CGPoint(x: -top, y: crown))
        roof(rim)
        context.addPath(rim)
        context.setStrokeColor((snow ? palette.snow : palette.isDark ? HeaderColor(0xCFDDF5) : palette.stone).cg(snow ? 1 : palette.isDark ? 0.8 : 0.9))
        context.setLineWidth(0.8)
        context.strokePath()
        guard snow else { return }
        let cap = CGMutablePath()
        cap.move(to: CGPoint(x: -top + 1.4, y: -towerHeight + 2.4))
        cap.addCurve(to: CGPoint(x: top - 1.4, y: -towerHeight + 2.4), control1: CGPoint(x: -5, y: -towerHeight - 1.6), control2: CGPoint(x: 5, y: -towerHeight - 1.6))
        cap.addQuadCurve(to: CGPoint(x: -top + 1.4, y: -towerHeight + 2.4), control: CGPoint(x: 0, y: -towerHeight + 1.6))
        fill(cap, palette.snow.cg(), in: context)
    }

    /// The Ada Bridge: one needle of a pylon off the middle, cables to both
    /// sides, the long span towards the waterfront.
    private static func bridge(_ palette: HeaderPalette, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 48, y: 0)
        let color = palette.bridge.cg()
        func deck(_ x: CGFloat) -> CGFloat { 132.5 - 2.4 * sin((x - 196) / 352 * .pi) }
        context.setStrokeColor(palette.bridge.cg(0.55))
        context.setLineWidth(0.65)
        for index in 0..<11 {
            let step = CGFloat(index)
            let anchor = 102 + step * 1.45
            context.move(to: CGPoint(x: 452, y: anchor))
            context.addLine(to: CGPoint(x: 266 + step * 16, y: deck(266 + step * 16)))
            context.move(to: CGPoint(x: 452, y: anchor))
            context.addLine(to: CGPoint(x: 534 - step * 6.6, y: deck(534 - step * 6.6)))
        }
        context.strokePath()
        let road = CGMutablePath()
        road.move(to: CGPoint(x: 190, y: 133.6))
        for x in stride(from: CGFloat(196), through: 548, by: 8) { road.addLine(to: CGPoint(x: x, y: deck(x))) }
        road.addLine(to: CGPoint(x: 560, y: 134))
        context.addPath(road)
        context.setStrokeColor(color)
        context.setLineWidth(2.4)
        context.setLineJoin(.round)
        context.strokePath()
        context.setFillColor(color)
        context.fill([246, 300, 496, 532].map { CGRect(x: $0, y: 132, width: 2.6, height: 11) })
        // Two legs that meet above the road.
        polygon([(445.5, 143), (449, 143), (451.6, 118), (452.4, 118), (455, 143), (458.5, 143), (453.3, 111), (452.3, 95), (451.7, 95), (450.7, 111)], color, in: context)
    }

    /// The fortress on its hill, and Pobednik on his column.
    private static func fortress(_ palette: HeaderPalette, snow: Bool, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 88, y: ground * 0.1)
        context.scaleBy(x: 0.9, y: 0.9)
        let hill = CGMutablePath()
        hill.move(to: CGPoint(x: 540, y: 143))
        hill.addCurve(to: CGPoint(x: 612, y: 127), control1: CGPoint(x: 566, y: 141), control2: CGPoint(x: 584, y: 128))
        hill.addCurve(to: CGPoint(x: 706, y: 128), control1: CGPoint(x: 640, y: 125), control2: CGPoint(x: 680, y: 125))
        hill.addCurve(to: CGPoint(x: 790, y: 143), control1: CGPoint(x: 738, y: 132), control2: CGPoint(x: 756, y: 142))
        hill.closeSubpath()
        fill(hill, (snow ? palette.snow.mixed(with: palette.far, 0.18) : palette.land).cg(), in: context)
        let (brick, shade) = (palette.brick.cg(), palette.brickShade.cg())
        // The lower wall steps down the slope, the upper one stands on the top.
        polygon([(574, 141), (574, 135), (628, 133), (628, 131), (704, 131), (704, 134), (738, 137), (738, 142)], shade, in: context)
        context.setFillColor(brick)
        context.fill([CGRect(x: 622, y: 121.5, width: 74, height: 8)])
        for x in stride(from: CGFloat(622), to: 695, by: 5) { context.fill([CGRect(x: x, y: 119.6, width: 2.8, height: 2.2)]) }
        // The gate's two towers and a round one with a pointed roof.
        for (x, top, width) in [(638.0, 113.0, 9.0), (653.0, 113.0, 9.0), (684.0, 109.0, 11.0)] {
            context.setFillColor(brick)
            context.fill([CGRect(x: x, y: top, width: width, height: 130 - top)])
            context.setFillColor(shade)
            context.fill([CGRect(x: x + width * 0.62, y: top, width: width * 0.38, height: 130 - top)])
        }
        context.setFillColor(brick)
        for x in [637.4, 641.2, 645.0, 652.4, 656.2, 660.0] { context.fill([CGRect(x: x, y: 111, width: 2.4, height: 2.4)]) }
        polygon([(682, 109.4), (689.5, 99.5), (697, 109.4)], palette.roof.cg(), in: context)
        context.setFillColor(palette.opening.cg())
        context.fill([
            CGRect(x: 648.4, y: 122.5, width: 3.6, height: 7), CGRect(x: 641.4, y: 117, width: 1.6, height: 3),
            CGRect(x: 656.4, y: 117, width: 1.6, height: 3), CGRect(x: 687.2, y: 113.5, width: 1.8, height: 3.6),
        ])
        // The column on its plinth.
        context.setFillColor(palette.stone.cg())
        context.fill([
            CGRect(x: 596, y: 126.5, width: 9, height: 2.6), CGRect(x: 597.6, y: 124.4, width: 5.8, height: 2.4),
            CGRect(x: 599.2, y: 108, width: 2.6, height: 17), CGRect(x: 598.1, y: 106.6, width: 4.8, height: 1.7),
        ])
        // The figure: a falcon on the left hand, the sword's point down on the right.
        context.setFillColor(palette.figure.cg())
        context.fillEllipse(in: circle(600.6, 97.1, 1.1))
        polygon([(599.5, 98.2), (601.7, 98.2), (601.5, 102.2), (602.1, 106.7), (601, 106.7), (600.5, 103), (600.1, 106.7), (599, 106.7), (599.6, 102.2)], palette.figure.cg(), in: context)
        polygon([(599.7, 98.4), (596.6, 97.7), (596.4, 98.5), (599.6, 100)], palette.figure.cg(), in: context)
        polygon([(595.6, 97.8), (594.8, 96.1), (596.2, 96.7), (597.2, 95.4), (597.5, 97.8)], palette.figure.cg(), in: context)
        context.setStrokeColor(palette.figure.cg())
        context.setLineWidth(0.75)
        context.strokeLineSegments(between: [
            CGPoint(x: 601.6, y: 98.9), CGPoint(x: 603.6, y: 101), CGPoint(x: 603.6, y: 100), CGPoint(x: 603.9, y: 106.4),
        ])
    }

    private static func bushes(_ palette: HeaderPalette, _ season: Season?, snow: Bool, in context: CGContext) {
        // Dry in autumn, twigs in winter.
        let hedge = switch season {
        case .autumn: palette.land.mixed(with: HeaderColor(0x9A6B45), palette.isDark ? 0.15 : 0.5)
        case .winter: palette.land.mixed(with: HeaderColor(0x857F78), palette.isDark ? 0.12 : 0.62)
        case .summer, nil: palette.land
        }
        var random = Seeded(93)
        for (from, to, tall) in [(0.0, 74.0, 6.0), (232.0, 262.0, 4.0), (580.0, 618.0, 4.0), (730.0, 806.0, 5.0), (806.0, 1280.0, 7.0)] {
            var x = from
            while x < to {
                let radius = tall * (0.55 + random.next() * 0.55)
                context.setFillColor(hedge.mixed(with: palette.far, random.next() * 0.22).cg())
                context.fillEllipse(in: circle(x, 141.5 - radius * 0.9, radius))
                if snow {
                    // Over its top, running into the next one's.
                    context.setFillColor(palette.snow.mixed(with: palette.far, random.next() * 0.2).cg())
                    context.fillEllipse(in: CGRect(x: x - radius * 1.05, y: 141.5 - radius * 1.98, width: radius * 2.1, height: radius * 1.25))
                }
                x += radius * (1 + random.next() * 0.8)
            }
        }
    }

    private static func ripples(_ palette: HeaderPalette, in context: CGContext) {
        var random = Seeded(311)
        context.setLineCap(.round)
        for _ in 0..<150 {
            let y = waterline + 2 + pow(random.next(), 1.2) * 34
            let x = random.next() * designWidth
            context.setLineWidth(0.5 + (y - waterline) * 0.015)
            context.setStrokeColor(palette.ripple.cg(0.15 + random.next() * 0.3))
            context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + 6 + random.next() * 20, y: y)])
        }
    }

    /// Lamps on the quay and the bridge, each with its light drawn out on the water.
    private static func lamps(_ palette: HeaderPalette, in context: CGContext) {
        var random = Seeded(17)
        let warm = HeaderColor(0xFFD27A)
        let quay = stride(from: CGFloat(10), to: designWidth, by: 27).map { CGPoint(x: $0 + random.next() * 7, y: waterline - 3) }
            .filter { !waterfront.contains($0.x) }
        let road = stride(from: CGFloat(252), to: 596, by: 17).map { CGPoint(x: $0, y: waterline - 13) }
        for lamp in quay + road {
            radial([warm.cg(0.55 * palette.lamps), warm.cg(0)], at: lamp, radius: 5, in: context)
            context.setFillColor(HeaderColor(0xFFF0C4).cg(palette.lamps))
            context.fillEllipse(in: circle(lamp.x, lamp.y, 0.95))
            // Broken by the ripples, wider and weaker further out.
            let reach = 15 + random.next() * 12
            for step in stride(from: CGFloat(1.5), to: reach, by: 2.4) {
                let fade = 1 - step / reach
                let half = 0.8 + step * 0.07 + random.next() * 0.8
                context.setFillColor(warm.cg(0.62 * fade * palette.lamps))
                context.fill([CGRect(x: lamp.x - half + (random.next() - 0.5) * 1.6, y: waterline + step, width: half * 2, height: 1.1)])
            }
        }
    }

    // MARK: What falls and blows

    /// How many tiles the rain or snow moves, right and down, before its
    /// picture repeats: the way it leans.
    static func lean(isWindy: Bool) -> (across: Int, down: Int) { isWindy ? (2, 3) : (1, 4) }

    private static func fall(_ fall: HeaderScene.Fall, onDark: Bool, isWindy: Bool, tile: CGSize, in context: CGContext) {
        var random = Seeded(808)
        let lean = lean(isWindy: isWindy)
        let across = CGFloat(lean.across) * tile.width / (CGFloat(lean.down) * tile.height)
        /// Draws at `x`, `y` and over every edge it crosses.
        func wrapped(_ draw: (CGFloat, CGFloat) -> Void, _ x: CGFloat, _ y: CGFloat) {
            for right in [-tile.width, 0, tile.width] { for down in [-tile.height, 0, tile.height] { draw(x + right, y + down) } }
        }
        if fall == .snow {
            for _ in 0..<54 {
                let (x, y, radius) = (random.next() * tile.width, random.next() * tile.height, 0.7 + random.next() * 1.5)
                context.setFillColor(HeaderColor(0xFFFFFF).cg((onDark ? 0.45 : 0.75) + random.next() * 0.25))
                wrapped({ context.fillEllipse(in: circle($0, $1, radius)) }, x, y)
            }
            return
        }
        let (count, length, line): (Int, CGFloat, CGFloat) = switch fall {
        case .drizzle: (22, 7, 0.8)
        case .downpour: (74, 19, 1.25)
        case .rain, .snow, .sleet: (44, 14, 1.05)
        }
        context.setLineCap(.round)
        context.setLineWidth(line)
        for _ in 0..<count {
            let long = length * (0.7 + random.next() * 0.6)
            context.setStrokeColor(HeaderColor(onDark ? 0xC9DCF5 : 0x47667F).cg((onDark ? 0.2 : 0.24) + random.next() * 0.26))
            wrapped({ x, y in
                context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + long * across, y: y + long)])
            }, random.next() * tile.width, random.next() * tile.height)
        }
    }

    /// A few long strokes, some with a curl, between the text and the city: a
    /// line through the small print would read as struck out.
    static func gusts(
        _ strokes: [(x: CGFloat, y: CGFloat, length: CGFloat, curl: CGFloat)], width: CGFloat, _ color: CGColor, in context: CGContext
    ) {
        context.setLineCap(.round)
        context.setLineWidth(width)
        context.setStrokeColor(color)
        for (x, y, length, curl) in strokes {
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

    // MARK: Lightning, hail and fog

    /// A forked stroke from the clouds to the roofs, drawn once for each of
    /// `strokes`, the widest first. It ends above the Day line's switch.
    static func bolt(_ variant: Int, strokes: [(width: CGFloat, color: CGColor)], in context: CGContext) {
        let main: [(CGFloat, CGFloat)] = variant == 0
            ? [(42, 8), (33, 34), (39, 42), (27, 70), (35, 78), (24, 106), (31, 112), (22, 140)]
            : [(28, 8), (38, 30), (31, 40), (42, 66), (34, 76), (44, 102), (37, 110), (43, 140)]
        let branches: [[(CGFloat, CGFloat)]] = variant == 0
            ? [[(27, 70), (43, 88), (47, 104), (58, 116)], [(39, 42), (54, 56), (56, 68)]]
            : [[(42, 66), (24, 84), (22, 98), (10, 110)], [(31, 40), (16, 54), (15, 66)]]
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            context.setStrokeColor(stroke.color)
            for (index, points) in ([main] + branches).enumerated() {
                context.setLineWidth(stroke.width * (index == 0 ? 1 : 0.6))
                context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1 * 0.9) })
                context.strokePath()
            }
        }
    }

    static func stone(fill: CGColor, line: CGColor, in context: CGContext) {
        let disc = circle(stoneSize.width / 2, stoneSize.height / 2, 4.3)
        context.setFillColor(fill)
        context.fillEllipse(in: disc)
        context.setStrokeColor(line)
        context.setLineWidth(1.2)
        context.strokeEllipse(in: disc)
    }

    /// Long flat patches in the lower part, thicker near the ground. What
    /// crosses the tile's edge is drawn again on the other side.
    static func banks(_ color: HeaderColor, alpha: Double, isNear: Bool, width: CGFloat, in context: CGContext) {
        var random = Seeded(isNear ? 4021 : 1789)
        let count = isNear ? 5 : 4
        for index in 0..<count {
            let x = (CGFloat(index) + random.next() * 0.6) / CGFloat(count) * width
            let y = isNear ? 132 + random.next() * 34 : 82 + random.next() * 34
            let half = (isNear ? 130 : 110) + random.next() * 70
            let flat = (isNear ? 0.15 : 0.11) + random.next() * 0.05
            for shift in [-width, 0, width] {
                context.saveGState()
                context.translateBy(x: x + shift, y: y)
                context.scaleBy(x: 1, y: flat)
                radial([color.cg(alpha), color.cg(alpha * 0.6), color.cg(0)], at: .zero, radius: half, in: context)
                context.restoreGState()
            }
        }
    }

    // MARK: Strokes and fills

    private static func fill(_ path: CGPath, _ color: CGColor, in context: CGContext) {
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)], _ color: CGColor, in context: CGContext) {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        fill(path, color, in: context)
    }

    private static func linear(_ colors: [CGColor], at stops: [CGFloat], from top: CGFloat, to bottom: CGFloat, in context: CGContext) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: stops) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation])
    }
}

func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGRect {
    CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
}

func radial(_ colors: [CGColor], at center: CGPoint, radius: CGFloat, in context: CGContext) {
    guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return }
    context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

/// The same sequence every time, so a redrawn picture is the same picture.
struct Seeded {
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
