import HestiaKit
import SwiftUI

/// How the House screen looks in each theme (#68). The views, layout, order
/// and accessibility are the same in every theme; only colours, type and the
/// way a card shows it is on change.
///
/// - Frame: thick rules, cards on a warm fill when on (#55).
/// - Paper: serif titles over hairlines, open hairline cards, a thin accent
///   bar and tint when on.
/// - Dial: dark, SF Rounded, rounded tiles in the track colour, a warm ring
///   around the icon when on.
struct HouseLook {
    let theme: Theme
    let background: Color
    let ink: Color
    let mute: Color
    let alert: Color
    /// Secondary text on a card that is on.
    let onMute: Color

    static func of(_ theme: Theme) -> HouseLook {
        switch theme {
        case .frame: .frame
        case .paper: .paper
        case .dial: .dial
        }
    }

    static let frame = HouseLook(
        theme: .frame, background: Frame.paper, ink: Frame.ink, mute: Frame.mute, alert: Frame.alert,
        onMute: Frame.ink.opacity(0.65)
    )

    static let paper = HouseLook(
        theme: .paper, background: Paper.paper, ink: Paper.ink, mute: Paper.mute, alert: Paper.accent,
        onMute: Paper.mute
    )

    static let dial = HouseLook(
        theme: .dial, background: DialPalette.day.background, ink: DialPalette.day.ink, mute: DialPalette.day.dim,
        alert: dialAlert, onMute: DialPalette.day.dim
    )

    /// Dial's "on": a warm amber ring and glow.
    static let warm = Color(red: 0.961, green: 0.702, blue: 0.373)  // #F5B35F
    /// Dial's warning text: a soft red that reads on the dark background.
    static let dialAlert = Color(red: 0.937, green: 0.455, blue: 0.392)  // #EF7464
    /// Dial's outlines, as `DialCalendar`'s.
    static let dialBorder = Color(red: 0.200, green: 0.216, blue: 0.239)  // #33373D

    // MARK: Type

    /// The page title, HOUSE.
    var titleFont: Font {
        switch theme {
        case .frame: Frame.caps(30)
        case .paper: Paper.serif(40, weight: .regular)
        case .dial: DialPalette.font(30, weight: .regular)
        }
    }

    var titleIsCaps: Bool { theme == .frame }

    /// An area's name above its cards.
    var headingFont: Font {
        switch theme {
        case .frame: Frame.caps(17)
        case .paper: Paper.serif(24, weight: .regular)
        case .dial: DialPalette.font(15, weight: .semibold)
        }
    }

    var headingIsCaps: Bool { theme != .paper }

    /// A card's name.
    var nameFont: Font {
        switch theme {
        case .frame: Frame.text(19)
        case .paper: Paper.text(19, weight: .medium)
        case .dial: DialPalette.font(19, weight: .medium)
        }
    }

    /// A card's state, a climate's mode, and other small text.
    func small(_ size: CGFloat) -> Font {
        switch theme {
        case .frame: Frame.text(size, weight: .regular)
        case .paper: Paper.text(size)
        case .dial: DialPalette.font(size, weight: .regular)
        }
    }

    /// A measuring card's name, in caps over its number.
    var capsFont: Font {
        switch theme {
        case .frame: Frame.caps(13)
        case .paper: Paper.text(12, weight: .semibold)
        case .dial: DialPalette.font(13, weight: .semibold)
        }
    }

    /// A measuring card's number.
    var numberFont: Font {
        switch theme {
        case .frame: Frame.number(46)
        case .paper: Paper.serif(48, weight: .light).monospacedDigit()
        case .dial: DialPalette.font(46, weight: .light)
        }
    }

    /// A measuring card's unit.
    var unitFont: Font {
        switch theme {
        case .frame: Frame.text(18)
        case .paper: Paper.text(18)
        case .dial: DialPalette.font(18, weight: .regular)
        }
    }

    /// Connected / Offline beside the title, and the warning over the cards.
    func note(_ size: CGFloat) -> Font {
        switch theme {
        case .frame: Frame.serif(size)
        case .paper: Paper.serif(size, weight: .regular)
        case .dial: DialPalette.font(size - 4, weight: .regular)
        }
    }

    /// A control's label: the Buttons / Dashboard switch, Open Settings.
    func control(_ size: CGFloat, selected: Bool = true) -> Font {
        switch theme {
        case .frame: Frame.text(size)
        case .paper: Paper.text(size - 1, weight: selected ? .medium : .regular)
        case .dial: DialPalette.font(size - 3, weight: .regular)
        }
    }

    /// The big line of a message card.
    var messageTitleFont: Font {
        switch theme {
        case .frame: Frame.serif(38)
        case .paper: Paper.serif(38, weight: .regular)
        case .dial: DialPalette.font(34, weight: .regular)
        }
    }

    /// The line under it.
    var messageDetailFont: Font {
        switch theme {
        case .frame: Frame.serif(24)
        case .paper: Paper.text(20)
        case .dial: DialPalette.font(20, weight: .regular)
        }
    }

    var symbolWeight: Font.Weight {
        switch theme {
        case .frame: .semibold
        case .paper: .light
        case .dial: .medium
        }
    }
}
