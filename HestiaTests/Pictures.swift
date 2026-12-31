import HestiaKit
import Testing
import UIKit
@testable import Hestia

/// Pictures of the screens, for a person to look at
/// (docs/testing/regression-checklist.md).
/// `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` has them written there.
enum Pictures {
    static let folder = ProcessInfo.processInfo.environment["HESTIA_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    static var areWanted: Bool { folder != nil }
    /// Nobody looks at the others: a quarter of the pixels shows a crash too.
    static var scale: CGFloat { areWanted ? 2 : 1 }

    /// `TEST_RUNNER_HESTIA_APP_LANGUAGE=ru` draws them with the language chosen
    /// in Settings (#85), the process staying as it was. It is kept: every
    /// picture of such a run has the same language, and resetting would change
    /// it under one that is still waiting.
    @MainActor
    static func language() -> AppLanguage {
        let chosen = AppLanguage(code: ProcessInfo.processInfo.environment["HESTIA_APP_LANGUAGE"])
        if chosen != .system { AppText.use(chosen) }
        return chosen
    }

    /// Written only when somebody wants them.
    static func save(_ image: UIImage, _ name: String, in chosen: AppLanguage) throws {
        guard let folder else { return }
        let language = chosen == .system ? Locale.current.language.languageCode?.identifier ?? "en" : "app-\(chosen.rawValue)"
        try #require(image.pngData()).write(to: folder.appendingPathComponent("\(name)-\(language).png"))
    }
}
