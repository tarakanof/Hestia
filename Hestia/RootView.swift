import HestiaKit
import SwiftUI

/// Shows the screen for the current display state.
struct RootView: View {
    @StateObject private var model = DisplayModel()
    @State private var screenBrightness = ScreenBrightness()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.state {
            case .ambient: AmbientScreen()
            case .glance: PlaceholderScreen(title: "Glance")
            case .active: PlaceholderScreen(title: "Active")
            case .night: NightScreen()
            }
        }
        .background(TouchObserver { model.send(.touch) })
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            while !Task.isCancelled {
                model.send(.tick)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onAppear { applyBrightness(in: scenePhase) }
        .onChange(of: model.state) { _ in applyBrightness(in: scenePhase) }
        .onChange(of: scenePhase) { phase in
            Log.app.notice("scene \(String(describing: phase), privacy: .public)")
            // Catch up on the time spent away before lighting the screen.
            if phase == .active {
                model.send(.tick)
            }
            applyBrightness(in: phase)
        }
    }

    private func applyBrightness(in phase: ScenePhase) {
        // Hands the brightness back while Hestia isn't in front.
        let level = phase == .active ? DisplayBrightness.defaults.level(for: model.state) : nil
        if screenBrightness.set(level) {
            Log.brightness(level)
        }
    }
}

#Preview {
    RootView()
}
