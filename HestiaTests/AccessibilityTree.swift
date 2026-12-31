import Foundation
import Testing
import UIKit

/// SwiftUI builds its accessibility tree only for someone who reads it. A
/// fresh simulator (CI) has nobody, so a test turns on what UI tests turn on,
/// and off again with `close()`. No public API does it from inside the app;
/// tests only.
@MainActor
struct AccessibilityTree {
    private typealias Get = @convention(c) () -> Int32
    private typealias Set = @convention(c) (Int32) -> Void
    private let set: Set
    private let wasOn: Int32

    init() throws {
        let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let get = unsafeBitCast(try #require(dlsym(library, "_AXSAutomationEnabled")), to: Get.self)
        set = unsafeBitCast(try #require(dlsym(library, "_AXSSetAutomationEnabled")), to: Set.self)
        wasOn = get()
        set(1)
    }

    func close() { set(wasOn) }

    static func elements(in root: NSObject) -> [NSObject] {
        let inside = (root.accessibilityElements ?? []).compactMap { $0 as? NSObject }
        let views = (root as? UIView)?.subviews ?? []
        return [root] + (inside + views).flatMap(elements)
    }

    static func labels(in root: NSObject) -> [String] { elements(in: root).compactMap(\.accessibilityLabel) }
}
