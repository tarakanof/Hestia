import HestiaKit
import SwiftUI

/// Paper's rail: on paper, SF caps labels over thin line icons, the selected
/// item in ink with a thin accent bar, the others in mute, the clock in the
/// serif. The items and width are `PanelRail`'s.
struct PaperRail: View {
    let rail: PanelRail

    var body: some View {
        VStack(spacing: 0) {
            ForEach(PanelRail.places.indices, id: \.self) { index in
                let place = PanelRail.places[index]
                PaperRailItem(
                    title: place.title, symbol: place.symbol, selected: rail.selected.railItem == place.screen
                ) { rail.show(place.screen) }
            }
            PaperRailItem(
                title: PanelRail.settings.title, symbol: PanelRail.settings.symbol, selected: false,
                action: rail.openSettings
            )
            Spacer(minLength: 0)
            rail.clock { now in
                let time = Paper.time(now)
                VStack(spacing: 2) {
                    Text(time).rollingDigits(time).font(Paper.serif(30))
                    Text(now.formatted(.appDateTime.weekday(.abbreviated).day()).uppercased())
                        .font(Paper.text(11, weight: .medium))
                        .tracking(1)
                        .foregroundColor(Paper.mute)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
        }
        .frame(width: PanelRail.width)
        .frame(maxHeight: .infinity)
        .background(Paper.paper.ignoresSafeArea())
        .foregroundColor(Paper.ink)
    }
}

private struct PaperRailItem: View {
    let title: LocalizedStringKey
    let symbol: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .thin))
                    .frame(height: 32)
                    // VoiceOver reads the label, not the symbol's name.
                    .accessibilityHidden(true)
                Text(title)
                    .font(Paper.text(11, weight: selected ? .semibold : .regular))
                    .tracking(1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)
            }
            .frame(width: PanelRail.width, height: 92)
            .foregroundColor(selected ? Paper.ink : Paper.mute)
            .overlay(
                Rectangle().fill(selected ? Paper.accent : Color.clear).frame(width: 2).padding(.vertical, 18),
                alignment: .leading
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
