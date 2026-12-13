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
