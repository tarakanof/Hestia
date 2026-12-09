import HestiaKit
import SwiftUI

/// Settings › Theme (#14): Frame, Paper or Dial, applied at once.
struct ThemeSection: View {
    @ObservedObject var panel: PanelSettingsModel

    var body: some View {
        Section {
            Picker("Theme", selection: $panel.settings.theme) {
                ForEach(Theme.allCases, id: \.self) { theme in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.title)
                        Text(theme.detail).font(.footnote).foregroundColor(.secondary)
                    }
                    .tag(theme)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Theme")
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
