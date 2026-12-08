import HestiaKit
import SwiftUI

/// Shows the screen for the current display state.
struct RootView: View {
    @StateObject private var model = DisplayModel()
    @State private var screenBrightness = ScreenBrightness()
    @Environment(\.scenePhase) private var scenePhase

    /// `nil` while Hestia isn't in front.
    private var brightness: Double? {
        scenePhase == .active ? DisplayBrightness.defaults.level(for: model.state) : nil
    }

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
        .onAppear { screenBrightness.set(brightness) }
        .onChange(of: brightness) { screenBrightness.set($0) }
    }
}

#Preview {
    RootView()
}
