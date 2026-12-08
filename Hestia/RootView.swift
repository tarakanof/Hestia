import SwiftUI

/// Placeholder root view until the display state machine (#4) lands.
struct RootView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Text("Hestia")
                .font(.system(size: 72, weight: .thin, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}

#Preview {
    RootView()
}
