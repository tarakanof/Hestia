import Foundation
import Testing

/// Waits for what the screen does in its own time. A fixed pause is too short
/// on a busy Mac or CI runner, and wasted on a quick one. False after `limit`
/// seconds.
@MainActor
func comesTrue(within limit: TimeInterval = 20, _ holds: () -> Bool) async throws -> Bool {
    let end = Date().addingTimeInterval(limit)
    while !holds() {
        guard Date() < end else { return false }
        try await Task.sleep(nanoseconds: 50_000_000)
    }
    return true
}

/// Waits for a model to catch up with something pushed on another actor.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async {
    for _ in 0..<10_000 {
        if await condition() { return }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    Issue.record("condition never held")
}
