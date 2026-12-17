import HestiaKit
import SwiftUI

@main
struct HestiaApp: App {
    init() {
        _ = LaunchClock.appStarted
        Log.launch()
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
