import Testing
@testable import HestiaKit

struct ChoreProgressTests {
    private func items(_ states: [Bool]) -> [HAToDoItem] {
        states.enumerated().map {
            HAToDoItem(uid: "\($0.offset)", summary: "Chore", status: $0.element ? .completed : .needsAction)
        }
    }

    @Test func countsDoneOverAll() {
        let progress = ChoreProgress(items([true, false, true, false]))
        #expect(progress == ChoreProgress(done: 2, total: 4))
        #expect(progress.fraction == 0.5)
        #expect(!progress.isComplete)
    }

    @Test func anEmptyListIsNeitherStartedNorComplete() {
        let progress = ChoreProgress(items([]))
        #expect(progress.fraction == 0)
        #expect(!progress.isComplete)
    }

    @Test func allDoneIsComplete() {
        #expect(ChoreProgress(items([true, true])).isComplete)
    }

    @Test func clampsOddCounts() {
        #expect(ChoreProgress(done: 5, total: 3) == ChoreProgress(done: 3, total: 3))
        #expect(ChoreProgress(done: -1, total: -2) == ChoreProgress(done: 0, total: 0))
    }

    private typealias Reading = ChoreCelebration.Reading
    private let partly = ChoreProgress(done: 2, total: 3)
    private let all = ChoreProgress(done: 3, total: 3)

    private func step(_ celebration: inout ChoreCelebration, _ old: Reading, _ new: Reading) -> Bool {
        celebration.update(from: old, to: new)
    }

    private func reading(_ progress: ChoreProgress, live: Bool = true, settled: Bool = true) -> Reading {
        Reading(progress: progress, live: live, settled: settled)
    }

    @Test func celebratesOnceTheLastTickIsConfirmed() {
        var celebration = ChoreCelebration()
        // The optimistic tick shows complete while HA hasn't answered.
        #expect(!step(&celebration, reading(partly), reading(all, settled: false)))
        #expect(step(&celebration, reading(all, settled: false), reading(all)))
        // Nothing more on later updates.
        #expect(!step(&celebration, reading(all), reading(all)))
    }

    @Test func aRefusedTickDoesNotCelebrate() {
        var celebration = ChoreCelebration()
        #expect(!step(&celebration, reading(partly), reading(all, settled: false)))
        #expect(!step(&celebration, reading(all, settled: false), reading(partly)))
        #expect(!step(&celebration, reading(partly), reading(partly)))
    }

    @Test func aListThatArrivesCompleteDoesNotCelebrate() {
        var celebration = ChoreCelebration()
        // Opened with no items yet.
        #expect(!step(&celebration, reading(ChoreProgress(done: 0, total: 0), live: false), reading(all)))
        // Opened on old items, then the first live update shows them done.
        #expect(!step(&celebration, reading(partly, live: false), reading(all)))
    }

    @Test func unticksAndNewChoresDoNotCelebrate() {
        var celebration = ChoreCelebration()
        #expect(!step(&celebration, reading(all), reading(partly)))
        #expect(!step(&celebration, reading(partly), reading(ChoreProgress(done: 2, total: 4))))
    }

    /// Deleting the last open chore ticks nothing.
    @Test func removingTheLastOpenChoreDoesNotCelebrate() {
        var celebration = ChoreCelebration()
        #expect(!step(&celebration, reading(partly), reading(ChoreProgress(done: 2, total: 2))))
    }

    @Test func celebratesAgainAfterTheListIsReopened() {
        var celebration = ChoreCelebration()
        #expect(step(&celebration, reading(partly), reading(all)))
        #expect(!step(&celebration, reading(all), reading(partly)))
        #expect(step(&celebration, reading(partly), reading(all)))
    }
}
