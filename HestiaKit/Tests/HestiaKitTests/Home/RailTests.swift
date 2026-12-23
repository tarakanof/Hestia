import Foundation
import Testing
@testable import HestiaKit

/// Frame's rail on the right (#106): its width, and the swipes that open and close it.
struct RailTests {
    private let screen = 1024.0

    private func startSwipe(at x: Double, open: Bool = false) -> RailSwipe? {
        RailSwipe(start: RailPoint(x: x, y: 300), screenWidth: screen, isOpen: open)
    }

    @Test func theRailIsAboutSixPercentOfTheWidthAndNeverUnderATarget() {
        #expect(RailMetrics.width(screen: 1024) == 61)
        #expect(RailMetrics.width(screen: 1194) == 72)
        #expect(RailMetrics.width(screen: 600) == 44)
    }

    @Test func anInwardSwipeFromTheRightEdgeOpens() throws {
        var swipe = try #require(startSwipe(at: 1010))
        #expect(swipe.move(to: RailPoint(x: 1000, y: 302)) == .undecided)
        #expect(swipe.move(to: RailPoint(x: 975, y: 305)) == .open)
    }

    /// Only the rightmost 16 points: a pan starting inside the page (the
    /// timeline, a day's row) is left to the page.
    @Test func aPanStartingInsideThePageIsNotTheRails() {
        #expect(startSwipe(at: 1008) != nil)
        #expect(startSwipe(at: 1007) == nil)
        #expect(startSwipe(at: 700) == nil)
    }

    @Test func aVerticalScrollFromTheEdgeNeverOpens() throws {
        var swipe = try #require(startSwipe(at: 1015))
        #expect(swipe.move(to: RailPoint(x: 1010, y: 330)) == .failed)
        // Turning inward later changes nothing.
        #expect(swipe.move(to: RailPoint(x: 900, y: 330)) == .failed)
    }

    @Test func aSlantedDragDoesNotCount() throws {
        var swipe = try #require(startSwipe(at: 1015))
        #expect(swipe.move(to: RailPoint(x: 983, y: 328)) == .failed)
    }

    @Test func anOutwardSwipeOnTheOpenRailCloses() throws {
        var swipe = try #require(startSwipe(at: 970, open: true))
        #expect(swipe.move(to: RailPoint(x: 1002, y: 300)) == .close)
    }

    @Test func theOpenRailTakesOnlySwipesStartingOnIt() {
        // 61 points of rail at this width.
        #expect(startSwipe(at: 963, open: true) != nil)
        #expect(startSwipe(at: 962, open: true) == nil)
    }

    @Test func theWrongWayFails() throws {
        var opening = try #require(startSwipe(at: 1010))
        #expect(opening.move(to: RailPoint(x: 1022, y: 300)) == .failed)
        var closing = try #require(startSwipe(at: 990, open: true))
        #expect(closing.move(to: RailPoint(x: 970, y: 300)) == .failed)
    }

    /// The pages' own swipes leave the same strip alone, so one flick from
    /// the edge can't also turn a page.
    @Test func theEdgeStripIsTheRails() {
        #expect(RailMetrics.isEdge(x: 1008, screenWidth: 1024))
        #expect(!RailMetrics.isEdge(x: 1007, screenWidth: 1024))
    }

    /// One swipe does one thing.
    @Test func itFiresOnce() throws {
        var swipe = try #require(startSwipe(at: 1010))
        #expect(swipe.move(to: RailPoint(x: 970, y: 300)) == .open)
        #expect(swipe.move(to: RailPoint(x: 900, y: 300)) == .failed)
    }
}
