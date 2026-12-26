import HestiaKit
import SwiftUI

/// An extra item on the rail, between the places and Settings (the time
/// scale, the school week). Passed only while it has something to show.
struct RailAction: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let symbol: String
    var hint: LocalizedStringKey?
    /// What it opened is on screen: it is marked in place of the screen's item.
    var selected = false
    /// A part of the screen it shows and hides is there: its icon is teal, and
    /// the screen's item stays marked.
    var isOn = false
    let perform: () -> Void
}

extension RailAction {
    /// Home's time scale (#112).
    static func timeScale(isOpen: Bool, toggle: @escaping () -> Void) -> RailAction {
        RailAction(
            id: "time-scale", title: isOpen ? "Hide time scale" : "Show time scale", symbol: "ruler",
            isOn: isOpen, perform: toggle
        )
    }
}

/// The navigation rail while the panel is Active: one item per place, Settings
/// last. Weather has no item: it opens from Home's weather.
///
/// It is down the right edge, icons only, and hidden until asked for (#106):
/// `RailLayout` shows it.
struct PanelRail: View {
    @Environment(\.pageLook) private var look
    /// Icons only (owner, #91): the labels are for VoiceOver.
    static let width: CGFloat = 64
    /// Each item: a square the width of the rail.
    static let itemHeight: CGFloat = 64

    let selected: PanelScreen
    let show: (PanelScreen) -> Void
    let openSettings: () -> Void
    var theme: Theme = .frame
    /// Later items.
    var actions: [RailAction] = []
    /// Hide.
    var close: () -> Void = {}
    /// Set by `RailLayout` from the screen's.
    var barWidth: CGFloat = RailMetrics.width(screen: 1024)

    /// The places, in order; Settings follows them.
    static let places: [(title: LocalizedStringKey, symbol: String, screen: PanelScreen)] = [
        ("HOME", "square.grid.2x2", .today),
        ("CALENDAR", "calendar", .calendar),
        ("HOUSE", "house", .dashboard),
    ]
    static let settings: (title: LocalizedStringKey, symbol: String) = ("SETUP", "slider.horizontal.3")

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.places.indices, id: \.self) { index in
                let place = Self.places[index]
                RailItem(
                    title: place.title, symbol: place.symbol, hint: Self.hint(for: place.screen),
                    selected: selected.railItem == place.screen && !actions.contains(where: \.selected),
                    width: barWidth
                ) {
                    show(place.screen)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            ForEach(actions) { action in
                RailItem(
                    title: action.title, symbol: action.symbol, hint: action.hint,
                    selected: action.selected, isOn: action.isOn, width: barWidth, action: action.perform
                )
            }
            Spacer(minLength: 0)
            RailItem(
                title: Self.settings.title, symbol: Self.settings.symbol, hint: "Opens Settings",
                selected: false, width: barWidth, action: openSettings
            )
            .keyboardShortcut(",", modifiers: .command)
            Rectangle().fill(look.rule).frame(height: 1).padding(.horizontal, 8)
            RailItem(title: "Hide menu", symbol: "chevron.right", selected: false, width: barWidth, action: close)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.vertical, 8)
        .frame(width: barWidth)
        .frame(maxHeight: .infinity)
        .background(look.page.ignoresSafeArea())
        .overlay(Rectangle().fill(look.rule).frame(width: 1).ignoresSafeArea(), alignment: .leading)
        .foregroundColor(look.ink)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
    }

    private static func hint(for screen: PanelScreen) -> LocalizedStringKey? {
        switch screen {
        case .today: return "Shows Home"
        case .calendar: return "Shows the calendar"
        case .dashboard: return "Shows the house controls"
        case .weather: return nil
        }
    }
}

/// An icon; the selected one is a teal block.
private struct RailItem: View {
    @Environment(\.pageLook) private var look
    let title: LocalizedStringKey
    let symbol: String
    var hint: LocalizedStringKey?
    let selected: Bool
    var isOn = false
    let width: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .frame(width: width - 8, height: PanelRail.itemHeight - 8)
                .foregroundColor(selected ? look.onChosen : isOn ? look.accent : look.ink)
                .background(selected ? look.chosen : Color.clear, in: look.shape(12))
                .frame(width: width, height: PanelRail.itemHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityHint(hint.map { Text($0) } ?? Text(verbatim: ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The round button at the bottom right that opens the rail.
struct FrameMenuButton: View {
    @Environment(\.pageLook) private var look
    static let size: CGFloat = 48
    /// From the screen's edges: just inside Home's lower cards.
    static let trailing: CGFloat = 22
    static let bottom: CGFloat = 18
    /// The room a card under the button keeps free, from its own edge.
    static let clearance: CGFloat = 56

    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(look.onChosen)
                .frame(width: Self.size, height: Self.size)
                .background(look.chosen, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("m", modifiers: .command)
        // On Glance `RootView` opens the rail for the touch that wakes the panel.
        .background(GeometryReader { box in
            Color.clear.preference(key: MenuButtonFrame.self, value: box.frame(in: .global))
        })
        .padding(.trailing, Self.trailing)
        .padding(.bottom, Self.bottom)
        .accessibilityLabel(Text("Menu"))
        .accessibilityHint(Text("Shows the navigation"))
    }
}

/// Where the menu button is, for a touch on Glance.
struct MenuButtonFrame: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

private struct MenuButtonShownKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CardFootKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// The menu button floats over the screen's bottom right corner.
    var menuButtonShown: Bool {
        get { self[MenuButtonShownKey.self] }
        set { self[MenuButtonShownKey.self] = newValue }
    }

    /// Room a card keeps free at its foot, for the menu button over it.
    var cardFoot: CGFloat {
        get { self[CardFootKey.self] }
        set { self[CardFootKey.self] = newValue }
    }
}

extension View {
    /// Floats the menu button over the bottom right corner while `shown`. A
    /// window over the screen `covers` the button: the screen keeps its room.
    func frameMenuButton(shown: Bool, covered: Bool = false, open: @escaping () -> Void) -> some View {
        environment(\.menuButtonShown, shown)
            .overlay(alignment: .bottomTrailing) {
                if shown && !covered { FrameMenuButton(open: open) }
            }
    }
}

/// Active's layout: the screen, with the rail hidden on its right (#106).
struct RailLayout<Content: View>: View {
    let rail: PanelRail
    var menuOpen = false
    var openMenu: () -> Void = {}
    @ViewBuilder let content: Content

    private var screen: some View {
        content.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    var body: some View {
        GeometryReader { page in
            HStack(spacing: 0) {
                // The same view shut or open, so it keeps its place.
                screen.frameMenuButton(
                    shown: !menuOpen, covered: rail.selected != .today && rail.selected.railItem == .today, open: openMenu
                )
                if menuOpen { sized(width: RailMetrics.width(screen: page.size.width)) }
            }
        }
        .environment(\.pageLook, PageLook(rail.theme))
    }

    private func sized(width: CGFloat) -> PanelRail {
        var rail = rail
        rail.barWidth = width
        return rail
    }
}

extension PanelScreen {
    /// The screen whose rail item is marked: Weather is part of Home.
    var railItem: PanelScreen { self == .weather ? .today : self }
}

#Preview {
    RailLayout(rail: PanelRail(selected: .today, show: { _ in }, openSettings: {}), menuOpen: true) {
        PageLook(.frame).page
    }
}
