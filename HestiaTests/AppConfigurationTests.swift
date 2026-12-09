import Foundation
import Testing

/// Guards the wall-panel invariants that live in the app's Info.plist.
struct AppConfigurationTests {
    private let info = Bundle.main.infoDictionary ?? [:]

    @Test func iPadSupportsLandscapeOnly() {
        let orientations = info["UISupportedInterfaceOrientations~ipad"] as? [String]
        #expect(Set(orientations ?? []) == [
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight",
        ])
    }

    @Test func runsOnIPadOnly() {
        // UIDeviceFamily 2 = iPad. 1 (iPhone) must never be added.
        #expect(info["UIDeviceFamily"] as? [Int] == [2])
    }

    @Test func statusBarStartsHidden() {
        #expect(info["UIStatusBarHidden"] as? Bool == true)
    }

    @Test func explainsTheCameraBeforeAskingForIt() {
        let text = info["NSCameraUsageDescription"] as? String ?? ""
        #expect(text.contains("never stored or sent"))
    }

    @Test func minimumOSIsiPadOS16() {
        #expect(info["MinimumOSVersion"] as? String == "16.0")
    }
}
