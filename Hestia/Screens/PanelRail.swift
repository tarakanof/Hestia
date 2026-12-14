import HestiaKit
import SwiftUI

/// The navigation rail down the left edge while the panel is Active (Frame
/// theme): one item per place, Settings last, and a small clock at the foot.
/// Weather has no item: it opens from Home's weather.
struct PanelRail: View {
    static let width: CGFloat = 92
    /// The rule between the rail and the screen.
    static let ruleWidth: CGFloat = 3

    let selected: PanelScreen
    let show: (PanelScreen) -> Void
    let openSettings: () -> Void
    /// A time for the clock to stand at, for snapshots.
    var fixedNow: Date?

    var body: some View {
        VStack(spacing: 0) {
            item("HOME", "square.grid.2x2", .today)
            item("CALENDAR", "calendar", .calendar)
            item("HOUSE", "house", .dashboard)
            RailItem(title: "SETUP", symbol: "slider.horizontal.3", selected: false, action: openSettings)
            Spacer(minLength: 0)
            if let fixedNow {
                RailClock(now: fixedNow)
            } else {
                TimelineView(.everyMinute) { RailClock(now: $0.date) }
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
    }

    private func item(_ title: LocalizedStringKey, _ symbol: String, _ screen: PanelScreen) -> some View {
        RailItem(title: title, symbol: symbol, selected: selected.railItem == screen) { show(screen) }
    }
}

/// An icon over a caps label; the selected one is an ink block.
private struct RailItem: View {
    let title: LocalizedStringKey
    let symbol: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .semibold))
                    .frame(height: 32)
                    // VoiceOver reads the label, not the symbol's name.
                    .accessibilityHidden(true)
                Text(title)
                    .font(Frame.caps(12))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)
            }
            .frame(width: PanelRail.width, height: 92)
            .foregroundColor(selected ? Frame.paper : Frame.ink)
            .background(selected ? Frame.ink : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "14:35" over "TUE 8".
private struct RailClock: View {
    let now: Date

    var body: some View {
        let time = ClockText.time(now, locale: .autoupdatingCurrent, timeZone: .autoupdatingCurrent)
        VStack(spacing: 0) {
            Text(time)
                .rollingDigits(time)
                .font(Frame.number(34))
            Text(now.formatted(.dateTime.weekday(.abbreviated).day()).uppercased())
                .font(Frame.caps(12))
                .foregroundColor(Frame.mute)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 6)
        .padding(.bottom, 14)
    }
}

/// Active's layout: the rail, a rule, then the screen.
struct RailLayout<Content: View>: View {
    let rail: PanelRail
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) {
            rail
            Rectangle().fill(Frame.ink).frame(width: PanelRail.ruleWidth).ignoresSafeArea()
            // A screen too wide for what is left spills to the right, never
            // over the rail.
            content.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

extension PanelScreen {
    /// The screen whose rail item is marked: Weather is part of Home.
    var railItem: PanelScreen { self == .weather ? .today : self }
}

#Preview {
    RailLayout(rail: PanelRail(selected: .today, show: { _ in }, openSettings: {})) {
        Frame.paper
    }
}
