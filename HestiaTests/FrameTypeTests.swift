import CoreText
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Frame's bundled type (#105): registered from the app, never fetched.
@MainActor
struct FrameTypeTests {
    @Test(arguments: Frame.Face.allCases)
    func theFaceIsBundledWithRussianAndTheSymbolsHomeUses(face: Frame.Face) throws {
        let font = try #require(UIFont(name: face.rawValue, size: 20), "\(face.rawValue) isn't registered")
        #expect(font.fontName == face.rawValue)
        let characters = Array("АБЯабяЁёЖжЩщЭэЮюЙй 0123456789°·–—…«»№%:+AZaz".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        #expect(CTFontGetGlyphsForCharacters(font as CTFont, characters, &glyphs, characters.count))
    }

    /// Times in the agenda line up: Golos Text has tabular figures.
    @Test(arguments: [Frame.Face.textRegular, .textSemibold])
    func theTextFaceSetsTimesInTabularFigures(face: Frame.Face) {
        let widths = Set(["11:11", "00:00", "44:47"].map { time in
            UIHostingController(rootView: Text(verbatim: time).font(face.font(40)).monospacedDigit())
                .sizeThatFits(in: CGSize(width: 1000, height: 1000)).width
        })
        #expect(widths.count == 1, "\(widths)")
    }

    /// Oswald has no tabular figures, so a clock keeps the width of all
    /// zeros, its widest digit, and nothing beside it moves.
    @Test(arguments: [("19:11", "00:00"), ("9:41 PM", "0:00 PM")])
    func aClockKeepsOneWidth(time: String, template: String) {
        #expect(Frame.clockTemplate(time) == template)
    }
}
