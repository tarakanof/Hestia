import SwiftUI
import Testing
import UIKit

/// A window on the app's scene, not shown yet; without a size it has the
/// scene's. Hide it when done.
@MainActor
func testWindow(size: CGSize? = nil) throws -> UIWindow {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    if let size { window.frame = CGRect(origin: .zero, size: size) }
    return window
}

/// `view` on screen, in a window of its own. Hide it when done.
@MainActor
func showInWindow(_ view: some View, size: CGSize) throws -> (window: UIWindow, view: UIView) {
    let window = try testWindow(size: size)
    let host = UIHostingController(rootView: view)
    window.rootViewController = host
    window.isHidden = false
    return (window, host.view)
}
