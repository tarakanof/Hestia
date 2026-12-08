import HestiaKit
import SwiftUI

@main
struct HestiaApp: App {
    init() {
        Log.launch()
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
