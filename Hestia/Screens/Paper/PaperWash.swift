import HestiaKit
import SwiftUI

/// Clear paper behind Home's header words, with soft edges: the engraving stops
/// short of them, as an engraver leaves room for a title.
struct PaperWash: View {
    private static let cap: CGFloat = 52
    private static let edge: CGFloat = 26

    /// A small picture that stretches: soft edges need no blur on screen.
    private static let picture: CGImage? = {
        let side = Int(cap) * 2 + 2
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        // Only the shadow of a square that lies outside the picture.
        let away = CGFloat(side * 2)
        context.setShadow(offset: CGSize(width: away, height: 0), blur: 22, color: HeaderColor(0xF3EFE7).cg())
        context.setFillColor(HeaderColor(0xF3EFE7).cg())
        context.fill([CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: edge, dy: edge).offsetBy(dx: -away, dy: 0)])
        return context.makeImage()
    }()

    var body: some View {
        if let picture = Self.picture {
            Image(decorative: picture, scale: 1)
                .resizable(capInsets: EdgeInsets(top: Self.cap, leading: Self.cap, bottom: Self.cap, trailing: Self.cap))
                .padding(.horizontal, -(Self.edge + 15))
                .padding(.vertical, -(Self.edge + 11))
                .allowsHitTesting(false)
        }
    }
}
