import HestiaKit
import SwiftUI

@main
struct HestiaApp: App {
    init() {
        Log.launch()
        // Before Settings reads the PIN: a fresh install clears a forgotten one.
        PinRecovery.atLaunch(store: KeychainPinStore())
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
