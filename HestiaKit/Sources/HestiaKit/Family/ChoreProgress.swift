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

    /// The tick that finished the last open chore: one that changes a list
    /// that already had chores from open to complete. A list that arrives
    /// complete (the page just opened) is not a celebration.
    public static func finishedTheLast(from old: ChoreProgress, to new: ChoreProgress) -> Bool {
        old.total > 0 && !old.isComplete && new.isComplete
    }
}
