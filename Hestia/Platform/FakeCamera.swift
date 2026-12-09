import Foundation
import HestiaKit

/// Stands in for the front camera in the simulator (`-fake-camera`, debug
/// builds only). Each frame shows what the file `Library/Caches/fake-camera.txt`
/// in Hestia's container says: `person`, `nobody` or `dark`. Change the file
/// while Hestia runs to walk up to the panel and away from it:
///
///     data=$(xcrun simctl get_app_container <udid> <bundle id> data)
///     echo person > "$data/Library/Caches/fake-camera.txt"
///
/// Without the file, frames show `fallback`.
struct FakeCamera: PresenceCamera {
    var fallback = "nobody"

    static var file: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("fake-camera.txt")
    }

    func takeFrame() async throws -> any PresenceFrame {
        // About as long as the real camera takes to settle.
        try await Task.sleep(nanoseconds: 500_000_000)
        let text = (try? String(contentsOf: Self.file, encoding: .utf8)) ?? fallback
        switch text.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "person": return Frame(brightness: 0.5, person: true)
        case "dark": return Frame(brightness: 0.01, person: false)
        default: return Frame(brightness: 0.5, person: false)
        }
    }

    private struct Frame: PresenceFrame {
        let brightness: Double
        let person: Bool
        func containsPerson() async throws -> Bool { person }
    }
}

/// The fake camera is always allowed.
struct FakeCameraPermission: CameraPermission {
    func status() -> CameraAccess { .granted }
    func request() async -> Bool { true }
}
