import HestiaKit
import SwiftUI

/// The navigation rail down the left edge while the panel is Active: one item
/// per place, Settings last, and a small clock at the foot (not on Frame's Home,
/// which has its own, #84). Weather has no item:
/// it opens from Home's weather. Frame, Paper and Dial each draw it their own
/// way (`PaperRail`, `DialRail`); the items, width and behaviour are the same.
struct PanelRail: View {
    static let width: CGFloat = 92
    /// The rule between the rail and the screen.
    static let ruleWidth: CGFloat = 3

    let selected: PanelScreen
    let show: (PanelScreen) -> Void
    let openSettings: () -> Void
    /// A time for the clock to stand at, for snapshots.
    var fixedNow: Date?
    var theme: Theme = .frame
    /// A member's page is over Home.
    var memberPageOpen = false

    /// The time shows once on a page: the rail's clock hides where Home's big
    /// one is in view, and stays where nothing else tells the time.
    static func showsClock(on screen: PanelScreen, memberPage: Bool) -> Bool {
        screen.railItem != .today || memberPage
    }

    /// The places, in order; Settings follows them.
    static let places: [(title: LocalizedStringKey, symbol: String, screen: PanelScreen)] = [
        ("HOME", "square.grid.2x2", .today),
        ("CALENDAR", "calendar", .calendar),
        ("HOUSE", "house", .dashboard),
    ]
    static let settings: (title: LocalizedStringKey, symbol: String) = ("SETUP", "slider.horizontal.3")

    var body: some View {
        switch theme {
        case .frame: frame
        case .paper: PaperRail(rail: self)
        case .dial: DialRail(rail: self)
        }
    }

    /// The clock at the foot, drawn by `clock` from the time.
    @ViewBuilder func clock<Clock: View>(@ViewBuilder _ clock: @escaping (Date) -> Clock) -> some View {
        if let fixedNow {
            clock(fixedNow)
        } else {
            TimelineView(.everyMinute) { clock($0.date) }
        }
    }

    private var frame: some View {
        VStack(spacing: 0) {
            ForEach(Self.places.indices, id: \.self) { index in
                let place = Self.places[index]
                RailItem(title: place.title, symbol: place.symbol, selected: selected.railItem == place.screen) {
                    show(place.screen)
                }
            }
            RailItem(title: Self.settings.title, symbol: Self.settings.symbol, selected: false, action: openSettings)
            Spacer(minLength: 0)
            if Self.showsClock(on: selected, memberPage: memberPageOpen) {
                clock { RailClock(now: $0) }
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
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

    /// The rule between the rail and the screen, as wide as Frame's so the
    /// screens beside it don't move.
    @ViewBuilder private var rule: some View {
        switch rail.theme {
        case .frame: Rectangle().fill(Frame.ink).frame(width: PanelRail.ruleWidth).ignoresSafeArea()
        case .paper:
            Rectangle().fill(Paper.paper).frame(width: PanelRail.ruleWidth)
                .overlay(Rectangle().fill(Paper.rule).frame(width: 1), alignment: .leading)
                .ignoresSafeArea()
        case .dial: Rectangle().fill(DialPalette.day.track).frame(width: PanelRail.ruleWidth).ignoresSafeArea()
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            rail
            rule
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
