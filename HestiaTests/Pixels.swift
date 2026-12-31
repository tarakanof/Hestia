import Testing
import UIKit
@testable import Hestia

/// A picture's pixels, four bytes each: red, green, blue and alpha.
func rgba(_ image: CGImage) throws -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return bytes
}

/// What the pictures of a header's parts take at 2×. Each is drawn once: many
/// scenes share them.
@MainActor
struct PartSizes {
    let height: CGFloat
    private var drawn: [HeaderArt.Part: Int] = [:]

    init(height: CGFloat) { self.height = height }

    mutating func megabytes(_ parts: [HeaderArt.Part]) -> Double {
        var sum = 0
        for part in Set(parts) {
            let size = drawn[part] ?? HeaderArt.draw(part, height: height, scale: 2).map { $0.image.bytesPerRow * $0.image.height } ?? 0
            drawn[part] = size
            sum += size
        }
        return Double(sum) / 1_048_576
    }
}
