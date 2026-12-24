import HestiaKit
import SwiftUI

// The Moon in Frame (#117): the silver disc of the forecast's night hours.
// The phase comes from `MoonPhase` in HestiaKit; nothing here says the Moon
// is up.

/// The lit part of the disc, as seen from north of the equator: on the right
/// while it grows, on the left while it shrinks.
struct MoonLit: Shape {
    let elongation: Double

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let side: Double = MoonPhase(elongation: elongation).isWaxing ? 1 : -1
        // The terminator is the limb squeezed by this.
        let squeeze = side * cos(elongation * .pi / 180)
        let angles = stride(from: -90.0, through: 90, by: 5).map { $0 * .pi / 180 }
        func point(_ x: Double, _ angle: Double) -> CGPoint {
            CGPoint(x: rect.midX + radius * x * cos(angle), y: rect.midY + radius * sin(angle))
        }
        var path = Path()
        path.addLines(angles.map { point(side, $0) } + angles.reversed().map { point(squeeze, $0) })
        path.closeSubpath()
        return path
    }
}

/// Silver on a dark disc, with a rim that shows on paper and on a night sky.
struct MoonDisc: View {
    let phase: MoonPhase
    let size: CGFloat

    static let dark = Color(red: 0.180, green: 0.231, blue: 0.341)  // #2E3B57
    static let silver = Color(red: 0.839, green: 0.871, blue: 0.918)  // #D6DEEA
    static let rim = Color(red: 0.486, green: 0.537, blue: 0.639)  // #7C89A3

    var body: some View {
        ZStack {
            Circle().fill(Self.dark)
            MoonLit(elongation: phase.elongation).fill(Self.silver)
            // Faint seas, so a full disc still reads as the Moon.
            seas.fill(Self.dark.opacity(0.16))
                .mask(MoonLit(elongation: phase.elongation))
            Circle().strokeBorder(Self.rim, lineWidth: max(size / 20, 0.75))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var seas: Path {
        Path { path in
            for (x, y, width) in [(0.22, 0.2, 0.26), (0.54, 0.46, 0.3), (0.3, 0.66, 0.16)] {
                path.addEllipse(in: CGRect(x: size * x, y: size * y, width: size * width, height: size * width))
            }
        }
    }
}
