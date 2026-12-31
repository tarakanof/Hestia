import Foundation

/// Pictures of the screens, for a person to look at
/// (docs/testing/regression-checklist.md).
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` has them written there.
enum Pictures {
    static let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    static var areWanted: Bool { folder != nil }
    /// Nobody looks at the others: a quarter of the pixels shows a crash too.
    static var scale: CGFloat { areWanted ? 2 : 1 }
}
