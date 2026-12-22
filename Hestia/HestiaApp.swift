import HestiaKit
import SwiftUI

@main
struct HestiaApp: App {
    init() {
        _ = LaunchClock.appStarted
        Log.launch()
        // A face that didn't register falls back to the system's, silently.
        let missing = Frame.Face.allCases.map(\.rawValue).filter { UIFont(name: $0, size: 12) == nil }
        Log.app.notice("frame fonts: \(missing.isEmpty ? "all registered" : "missing " + missing.joined(separator: ","), privacy: .public)")
        // Before Settings reads the PIN: a reinstall clears a forgotten one.
        PinRecovery.atLaunch(store: KeychainPinStore(), mark: KeychainInstallMark())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onAppear {
                    // A wall panel must never auto-lock while Hestia is in front.
                    UIApplication.shared.isIdleTimerDisabled = true
                }
        }
    }
}
