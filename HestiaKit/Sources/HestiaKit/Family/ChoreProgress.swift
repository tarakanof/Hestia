import Foundation

/// How far a child has got through their chores: done ÷ all items on their
/// to-do list. A chore done earlier in its week counts as done; Home Assistant
/// reopens the ones due again, so Hestia resets nothing itself.
public struct ChoreProgress: Equatable, Sendable {
    public let done: Int
    public let total: Int

    public init(done: Int, total: Int) {
        self.total = max(total, 0)
        self.done = min(max(done, 0), self.total)
    }

    public init(_ items: [HAToDoItem]) {
        self.init(done: items.filter(\.isDone).count, total: items.count)
    }

    /// 0 to 1; an empty list is 0.
    public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

    /// Every chore is ticked (and there is at least one).
    public var isComplete: Bool { total > 0 && done == total }

}

/// When a chore list earns the celebration: the last open chore ticked while
/// the list was live, and Home Assistant has accepted that tick. A list that
/// arrives complete (the page opened on old items, or on a finished list) is
/// not a celebration, and neither is a tick that HA refused and rolled back.
public struct ChoreCelebration: Equatable, Sendable {
    /// What the page shows at one moment.
    public struct Reading: Equatable, Sendable {
        public let progress: ChoreProgress
        /// The list is followed live, so a change is one that happened.
        public let live: Bool
        /// No tick is still waiting for HA's answer.
        public let settled: Bool

        public init(progress: ChoreProgress, live: Bool, settled: Bool) {
            self.progress = progress
            self.live = live
            self.settled = settled
        }
    }

    /// A finishing change was seen and waits for HA to confirm it.
    private var armed = false

    public init() {}

    /// Feeds one change of the page; true when to celebrate now.
    public mutating func update(from old: Reading, to new: Reading) -> Bool {
        // Deleting the last open chore completes the list with nothing ticked.
        let finishing = old.live && old.progress.total > 0 && !old.progress.isComplete
            && new.progress.done > old.progress.done
        armed = new.progress.isComplete && new.live && (armed || finishing)
        guard armed, new.settled else { return false }
        armed = false
        return true
    }
}
