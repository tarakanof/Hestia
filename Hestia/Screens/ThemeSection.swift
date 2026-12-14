import HestiaKit
import SwiftUI

/// Settings › Theme (#14): Frame, Paper or Dial, applied at once.
struct ThemeSection: View {
    @ObservedObject var panel: PanelSettingsModel

    var body: some View {
        SettingsSection(title: "Theme") {
            ForEach(Theme.allCases, id: \.self) { theme in
                let selected = panel.settings.theme == theme
                Button {
                    panel.settings.theme = theme
                } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(theme.title).font(Frame.text(19, weight: .heavy))
                            Text(theme.detail).font(Frame.serif(16))
                        }
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark").font(.system(size: 20, weight: .heavy))
                        }
                    }
                    .foregroundColor(selected ? Frame.paper : Frame.ink)
                    .settingsRow(background: selected ? Frame.ink : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

extension Theme {
    var title: LocalizedStringKey {
        switch self {
        case .frame: "Frame"
        case .paper: "Paper"
        case .dial: "Dial"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .frame: "Warm paper, bold numbers and cards."
        case .paper: "Quiet: a thin serif clock and hairlines."
        case .dial: "Dark: the day as a 24-hour ring."
        }
    }
}
