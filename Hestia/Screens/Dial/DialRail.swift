import HestiaKit
import SwiftUI

/// Dial's rail: on Dial's background, the selected item a filled pill (ink on
/// track), the others dim, the clock in SF Rounded. The items and width are
/// `PanelRail`'s.
struct DialRail: View {
    let rail: PanelRail
    private let palette = DialPalette.day

    var body: some View {
        VStack(spacing: 0) {
            ForEach(PanelRail.places.indices, id: \.self) { index in
                let place = PanelRail.places[index]
                DialRailItem(
                    title: place.title, symbol: place.symbol, selected: rail.selected.railItem == place.screen,
                    palette: palette
                ) { rail.show(place.screen) }
            }
            DialRailItem(
                title: PanelRail.settings.title, symbol: PanelRail.settings.symbol, selected: false,
                palette: palette, action: rail.openSettings
            )
            Spacer(minLength: 0)
            rail.clock { now in
                let time = DialPalette.time(now)
                VStack(spacing: 2) {
                    Text(time).rollingDigits(time).font(DialPalette.font(30))
                    Text(now.formatted(.appDateTime.weekday(.abbreviated).day()).uppercased())
                        .font(DialPalette.font(11, weight: .medium))
                        .foregroundColor(palette.dim)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
        }
        .frame(width: PanelRail.width)
        .frame(maxHeight: .infinity)
        .background(palette.background.ignoresSafeArea())
        .foregroundColor(palette.ink)
    }
}

private struct DialRailItem: View {
    let title: LocalizedStringKey
    let symbol: String
    let selected: Bool
    let palette: DialPalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .medium))
                    .frame(height: 30)
                    // VoiceOver reads the label, not the symbol's name.
                    .accessibilityHidden(true)
                Text(title)
                    .font(DialPalette.font(11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .frame(width: PanelRail.width - 8, height: 78)
            .foregroundColor(selected ? palette.ink : palette.dim)
            .background(Capsule(style: .continuous).fill(selected ? palette.track : Color.clear))
            .frame(width: PanelRail.width, height: 92)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
