import SwiftUI

/// The button bar along the bottom while the panel is Active: one button per
/// screen, and Settings (Frame theme). Large targets, readable at arm's length.
struct PanelBar: View {
    let selected: PanelScreen
    let show: (PanelScreen) -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            FrameRule()
            HStack(spacing: 10) {
                ForEach(PanelScreen.allCases) { screen in
                    PanelButton(
                        title: screen.title, symbol: screen.symbol, selected: screen == selected
                    ) { show(screen) }
                }
                Spacer(minLength: 0)
                PanelButton(title: "Settings", symbol: "gearshape", selected: false, action: openSettings)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
        }
        .background(Frame.paper)
        .foregroundColor(Frame.ink)
    }
}

private struct PanelButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Frame.text(19))
                .padding(.horizontal, 22)
                .frame(minHeight: 56)
                .foregroundColor(selected ? Frame.paper : Frame.ink)
                .background(selected ? Frame.ink : Frame.card, in: Capsule())
                .overlay(Capsule().stroke(Frame.ink, lineWidth: selected ? 0 : 2))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension PanelScreen {
    var title: LocalizedStringKey {
        switch self {
        case .today: "Today"
        case .calendar: "Calendar"
        case .weather: "Weather"
        case .dashboard: "Home Assistant"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        case .dashboard: "house"
        }
    }
}

/// Stands in for a screen that isn't built yet, so its button already leads
/// somewhere and says what is coming.
struct ComingScreen: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(Frame.number(96))
            FrameRule()
            Text(detail).font(Frame.serif(30)).foregroundColor(Frame.mute)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 36)
        .padding(.top, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
    }
}

#Preview {
    VStack(spacing: 0) {
        ComingScreen(title: "Weather", detail: "Coming soon: now, today by the hour, and the week.")
        PanelBar(selected: .weather, show: { _ in }, openSettings: {})
    }
}
