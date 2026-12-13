import HestiaKit
import SwiftUI
import Testing
@testable import Hestia

struct MotionTests {
    @Test func slidesTheWayTheDatesRunAndFadesAnotherView() {
        #expect(Motion.side(of: .forward, reduceMotion: false) == 1)
        #expect(Motion.side(of: .backward, reduceMotion: false) == -1)
        #expect(Motion.side(of: .crossfade, reduceMotion: false) == 0)
    }

    @Test func reduceMotionTurnsSlidesIntoFades() {
        #expect(Motion.side(of: .forward, reduceMotion: true) == 0)
        #expect(Motion.side(of: .backward, reduceMotion: true) == 0)
    }

    @Test func nightComesOnSlowerThanTheOtherStates() {
        #expect(Motion.screen(to: .night) > Motion.screen(to: .ambient))
    }
}

struct PageDirectionTests {
    private let first = CalendarPage(mode: .month, anchor: Date(timeIntervalSince1970: 0))
    private let second = CalendarPage(mode: .month, anchor: Date(timeIntervalSince1970: 31 * 86400))

    @Test func aTurnBackLeavesThePageAlreadySlidingAwayOnItsWay() {
        let direction = PageDirection()

        direction.turn(from: first, to: second)
        direction.turn(from: second, to: first)

        #expect(direction.change(of: first, leaving: true) == .forward)
        #expect(direction.change(of: second, leaving: true) == .backward)
        #expect(direction.change(of: first, leaving: false) == .backward)
    }

    @Test func aPageNobodyTurnedToFades() {
        #expect(PageDirection().change(of: first, leaving: false) == .crossfade)
    }
}
