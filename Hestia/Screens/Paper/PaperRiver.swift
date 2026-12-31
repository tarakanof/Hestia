import SwiftUI

/// The rest of the river on Paper's Day line: it runs on under the graph and the
/// days, down to reeds on the near bank. Soft enough to read over, and drawn
/// once: nothing in it depends on the weather.
struct PaperRiver: View, Equatable {
    /// Where the header's own river ends.
    let top: CGFloat
    /// The days stand in this many columns, `gap` apart, inside `margin`. The
    /// drawing keeps to the right of each, where a day has no words.
    let days: Int
    let margin: CGFloat
    let gap: CGFloat

    /// How dark the water is, which words are read over, and the plants beside them.
    static let water = 0.11
    static let plants = 0.42

    var body: some View {
        Canvas { context, size in
            Self.water(in: context, from: top, size: size)
            bank(in: context, size: size)
        }
        .accessibilityHidden(true)
    }

    /// 0 up to 1 for each `index`, without a pattern.
    private static func mix(_ index: Int, _ step: Double) -> CGFloat {
        CGFloat((Double(index) * step + 0.37).truncatingRemainder(dividingBy: 1))
    }

    /// Long slow strokes, wider apart the nearer they are.
    private static func water(in context: GraphicsContext, from top: CGFloat, size: CGSize) {
        var (y, row) = (top + 6, 0)
        var path = Path()
        while y < size.height - 16 {
            let near = (y - top) / max(size.height - top, 1)
            var (x, index) = (-120 * mix(row, 0.618_034), row * 17)
            while x < size.width {
                let long = 60 + (90 + 110 * near) * mix(index, 0.754_878)
                let swell = 1 + 1.2 * near
                path.move(to: CGPoint(x: x, y: y))
                path.addCurve(
                    to: CGPoint(x: x + long, y: y), control1: CGPoint(x: x + long * 0.33, y: y - swell * 2),
                    control2: CGPoint(x: x + long * 0.66, y: y + swell * 2)
                )
                x += long + 16 + 80 * mix(index, 0.569_840)
                index += 1
            }
            y += 11 + 7 * near
            row += 1
        }
        context.stroke(path, with: .color(Paper.ink.opacity(water)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }

    private func bank(in context: GraphicsContext, size: CGSize) {
        guard days > 0 else { return }
        let foot = size.height - 7
        let step = (size.width - 2 * margin + gap) / CGFloat(days)
        for day in 0..<days {
            // The gap to the next day; the last one ends at the page's margin.
            let x = margin + step * CGFloat(day + 1) - gap - 22
            switch day % 6 {
            case 1: ducks(in: context, at: CGPoint(x: x - 12, y: foot - 9))
            case 4: boat(in: context, at: CGPoint(x: x - 16, y: foot - 5))
            default: reeds(in: context, at: CGPoint(x: x, y: foot), seed: day)
            }
        }
        // Grass all along, in tufts.
        var grass = Path()
        for index in 0..<Int(size.width / 9) where Self.mix(index / 7, 0.618_034) < 0.62 {
            let x = CGFloat(index) * 9 + 6 * Self.mix(index, 0.754_878)
            let high = 5 + 8 * Self.mix(index, 0.569_840)
            grass.move(to: CGPoint(x: x, y: size.height))
            grass.addQuadCurve(
                to: CGPoint(x: x + 5 * (Self.mix(index, 0.381_966) - 0.4), y: size.height - high), control: CGPoint(x: x, y: size.height - high * 0.6)
            )
        }
        stroke(grass, 0.9, in: context)
    }

    private func stroke(_ path: Path, _ width: CGFloat, in context: GraphicsContext) {
        context.stroke(path, with: .color(Paper.ink.opacity(Self.plants)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    /// Bulrushes: leaning stems, some with a head, and long blades.
    private func reeds(in context: GraphicsContext, at foot: CGPoint, seed: Int) {
        var (stems, blades, heads) = (Path(), Path(), Path())
        for index in 0..<7 {
            let number = seed * 11 + index
            let x = foot.x - 14 + CGFloat(index) * 5 + 3 * Self.mix(number, 0.754_878)
            let high = 34 + 42 * Self.mix(number, 0.618_034)
            let lean = 9 * (Self.mix(number, 0.569_840) - 0.35)
            let tip = CGPoint(x: x + lean, y: foot.y - high)
            let bend = CGPoint(x: x, y: foot.y - high * 0.55)
            if index.isMultiple(of: 2) {
                stems.move(to: CGPoint(x: x, y: foot.y + 7))
                stems.addQuadCurve(to: tip, control: bend)
                heads.addPath(
                    Path(roundedRect: CGRect(x: -1.7, y: 3, width: 3.4, height: 13), cornerRadius: 1.7),
                    transform: CGAffineTransform(translationX: tip.x, y: tip.y).rotated(by: lean / high)
                )
            } else {
                // Folded over at the top.
                blades.move(to: CGPoint(x: x, y: foot.y + 7))
                blades.addQuadCurve(to: CGPoint(x: x + lean, y: foot.y - high * 0.72), control: bend)
                blades.addQuadCurve(
                    to: CGPoint(x: x + lean + (lean < 0 ? -9 : 9), y: foot.y - high * 0.56), control: CGPoint(x: x + lean * 1.6, y: foot.y - high * 0.8)
                )
            }
        }
        stroke(blades, 0.9, in: context)
        stroke(stems, 1, in: context)
        context.fill(heads, with: .color(Paper.ink.opacity(Self.plants)))
    }

    /// Two ducks on the water.
    private func ducks(in context: GraphicsContext, at spot: CGPoint) {
        for (x, y, scale) in [(CGFloat(-4), CGFloat(0), CGFloat(1)), (20, -9, 0.75)] {
            var duck = Path()
            duck.move(to: CGPoint(x: -11, y: -5))
            duck.addQuadCurve(to: CGPoint(x: 4, y: -5.5), control: CGPoint(x: -4, y: -9))
            duck.addQuadCurve(to: CGPoint(x: 4.4, y: -11), control: CGPoint(x: 6, y: -8))
            duck.addCurve(to: CGPoint(x: 11, y: -11.4), control1: CGPoint(x: 4, y: -15.4), control2: CGPoint(x: 10.4, y: -15.4))
            duck.addLine(to: CGPoint(x: 14.4, y: -10.2))
            duck.addLine(to: CGPoint(x: 10.6, y: -9.4))
            duck.addCurve(to: CGPoint(x: 4, y: 0), control1: CGPoint(x: 9, y: -7), control2: CGPoint(x: 13, y: 0))
            duck.addLine(to: CGPoint(x: -5, y: 0))
            duck.addQuadCurve(to: CGPoint(x: -11, y: -5), control: CGPoint(x: -10, y: -1))
            duck.closeSubpath()
            var lines = Path()
            // The wing, and the ripples.
            lines.move(to: CGPoint(x: -7, y: -5))
            lines.addQuadCurve(to: CGPoint(x: 4, y: -4), control: CGPoint(x: -1, y: 0))
            for (from, to, level) in [(-15.0, 13.0, 2.6), (-9.0, 17.0, 5.2)] {
                lines.move(to: CGPoint(x: from, y: level))
                lines.addLine(to: CGPoint(x: to, y: level))
            }
            let place = CGAffineTransform(translationX: spot.x + x, y: spot.y + y).scaledBy(x: scale, y: scale)
            context.fill(duck.applying(place), with: .color(Paper.paper))
            stroke(duck.applying(place), 1, in: context)
            stroke(lines.applying(place), 0.8, in: context)
        }
    }

    /// A rowing boat tied to its post.
    private func boat(in context: GraphicsContext, at spot: CGPoint) {
        var hull = Path()
        hull.move(to: CGPoint(x: -27, y: -13))
        hull.addQuadCurve(to: CGPoint(x: 25, y: -14), control: CGPoint(x: -2, y: -6))
        hull.addQuadCurve(to: CGPoint(x: 15, y: 0), control: CGPoint(x: 22, y: -4))
        hull.addLine(to: CGPoint(x: -17, y: 0))
        hull.addQuadCurve(to: CGPoint(x: -27, y: -13), control: CGPoint(x: -24, y: -4))
        hull.closeSubpath()
        var lines = Path()
        // Planks, an oar, the post with its rope, the ripples.
        for (from, to, level) in [(-23.5, 21.5, -5.6), (-20.5, 18.5, -2.6), (-29.0, 22.0, 2.8), (-18.0, 30.0, 5.4)] {
            lines.move(to: CGPoint(x: from, y: level))
            lines.addLine(to: CGPoint(x: to, y: level))
        }
        lines.move(to: CGPoint(x: -12, y: -17))
        lines.addLine(to: CGPoint(x: 9, y: 1.5))
        lines.addRect(CGRect(x: 30, y: -25, width: 3.4, height: 29))
        lines.move(to: CGPoint(x: 25, y: -14))
        lines.addQuadCurve(to: CGPoint(x: 30, y: -20), control: CGPoint(x: 28, y: -13))
        let place = CGAffineTransform(translationX: spot.x - 6, y: spot.y)
        context.fill(hull.applying(place), with: .color(Paper.paper))
        stroke(hull.applying(place), 1.1, in: context)
        stroke(lines.applying(place), 0.8, in: context)
    }
}
