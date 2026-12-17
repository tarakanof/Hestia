import Foundation
@testable import Hestia

/// Holds what the calendar keeps across launches, in memory.
final class FakeKeep: CalendarKeep {
    var kept: KeptEvents?
    private(set) var saves = 0
    private(set) var clears = 0

    init(_ kept: KeptEvents? = nil) { self.kept = kept }

    func load() -> KeptEvents? { kept }

    func save(_ kept: KeptEvents) {
        self.kept = kept
        saves += 1
    }

    func clear() {
        kept = nil
        clears += 1
    }
}
