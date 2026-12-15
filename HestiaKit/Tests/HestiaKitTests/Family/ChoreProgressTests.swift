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

    @Test func celebratesOnlyTheTickThatFinishesTheLastChore() {
        let open = ChoreProgress(done: 2, total: 3)
        let all = ChoreProgress(done: 3, total: 3)
        #expect(ChoreProgress.finishedTheLast(from: open, to: all))
        // The page opened on a finished list, or the list just loaded.
        #expect(!ChoreProgress.finishedTheLast(from: ChoreProgress(done: 0, total: 0), to: all))
        // Still finished, or untick, or one more chore appeared.
        #expect(!ChoreProgress.finishedTheLast(from: all, to: all))
        #expect(!ChoreProgress.finishedTheLast(from: all, to: open))
        #expect(!ChoreProgress.finishedTheLast(from: open, to: ChoreProgress(done: 2, total: 4)))
    }
}
