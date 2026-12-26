import HestiaKit
import SwiftUI

/// An sRGB colour the header's drawing and its text share.
struct HeaderColor: Equatable, Sendable {
    let red, green, blue: Double

    init(_ hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    private init(red: Double, green: Double, blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    func mixed(with other: HeaderColor, _ share: Double) -> HeaderColor {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * share }
        return HeaderColor(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    func cg(_ alpha: Double = 1) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    var color: Color { Color(red: red, green: green, blue: blue) }
}

/// The scene's colours in one light, under a fair or a grey sky.
struct HeaderPalette: Equatable, Sendable {
    /// The sky from the top to the horizon.
    let sky: [HeaderColor]
    let cloudLight, cloudShade, mist: HeaderColor
    let far, town, land, roof: HeaderColor
    let stone, stoneShade, copper, brick, brickShade, figure, opening: HeaderColor
    let bridge, water, deep, ripple: HeaderColor
    /// The waterfront's towers (#174): a pane, its shaded side, the sky in it.
    let glass, glassShade, glassLight: HeaderColor
    /// Snow that lies (#151).
    let snow: HeaderColor
    /// 0 off to 1 lit.
    let lamps: Double
    /// The sky is dark: light text over it.
    let isDark: Bool

    init(_ light: HeaderScene.Light, isGrey: Bool) {
        isDark = light == .night
        lamps = switch light {
        case .night: 1
        case .dusk: 0.9
        case .dawn: 0.45
        case .day, .unknown: 0
        }
        let sky: [UInt32] = switch (light, isGrey) {
        case (.dawn, false): [0xB9CDE6, 0xEAD6D6, 0xFBD5B2]
        case (.dawn, true): [0xB3B9C6, 0xC9C7CC, 0xDACFC8]
        case (.day, false): [0x9CC6E0, 0xC4DEEA, 0xEAF0E8]
        case (.day, true): [0xADBAC5, 0xBFC9D0, 0xD6DAD9]
        case (.dusk, false): [0xB1B9DE, 0xE4C2C8, 0xF9BD90]
        case (.dusk, true): [0xB0B4C5, 0xC1BBC4, 0xD2BDB5]
        case (.night, false): [0x101B38, 0x1A2A4F, 0x33446D]
        case (.night, true): [0x1B2436, 0x273246, 0x364157]
        case (.unknown, _): [0xCDDEE7, 0xDAE5E9, 0xE9ECE6]
        }
        self.sky = sky.map(HeaderColor.init)

        // Land, stone and water; a grey sky takes some of their colour.
        let set: [UInt32] = switch light {
        case .dawn: [0xC6BAC8, 0x9F92A8, 0x6B7488, 0x9C6E72, 0xFBEADB, 0xD9C3C4, 0x7FA39F, 0xC69A83, 0xA37B74, 0x4C6468, 0x6A6076, 0x5D6B86, 0xC9B9C4, 0x8E9DB9, 0xFFF1E4]
        case .day, .unknown: [0xB3CBCB, 0x94AEB4, 0x64897A, 0xA8695A, 0xFCF6E8, 0xDCD8CB, 0x5F9C93, 0xC79370, 0xA1705A, 0x3C5F5C, 0x5E6F76, 0x46697C, 0x92BACA, 0x6C9BB3, 0xFFFFFF]
        case .dusk: [0xAF9AB3, 0x84748F, 0x575A75, 0x8A5762, 0xF6D9C2, 0xC6A3A4, 0x6C8E92, 0xBB8269, 0x8F6062, 0x3D4F58, 0x54465E, 0x4B5475, 0xC3A0A6, 0x7B82A8, 0xFFE3C9]
        case .night: [0x263455, 0x1C2745, 0x141E37, 0x2B2B45, 0xC9BD9F, 0x8F8A86, 0x4F7F80, 0x9A7258, 0x6B5150, 0x8FB0A4, 0x2A2E42, 0x92A6C8, 0x1D2D50, 0x121C36, 0x8FA8D4]
        }
        let greyed = set.map { hex in
            isGrey ? HeaderColor(hex).mixed(with: HeaderColor(light == .night ? 0x232D40 : 0xA9B2B8), 0.32) : HeaderColor(hex)
        }
        (far, town, land, roof) = (greyed[0], greyed[1], greyed[2], greyed[3])
        (stone, stoneShade, copper) = (greyed[4], greyed[5], greyed[6])
        (brick, brickShade, figure, opening) = (greyed[7], greyed[8], greyed[9], greyed[10])
        (bridge, water, deep, ripple) = (greyed[11], greyed[12], greyed[13], greyed[14])

        let panes: [UInt32] = switch light {
        case .dawn: [0x8C9DBA, 0x6B7A9C, 0xB3B4CB]
        case .day, .unknown: [0x6FA3BD, 0x4C7F9C, 0x9ACADB]
        case .dusk: [0x7C83A8, 0x5B5F86, 0xB797AE]
        case .night: [0x24365E, 0x192848, 0x3F5A8E]
        }
        let glazed = panes.map { hex in
            isGrey ? HeaderColor(hex).mixed(with: HeaderColor(light == .night ? 0x232D40 : 0xA9B2B8), 0.32) : HeaderColor(hex)
        }
        (glass, glassShade, glassLight) = (glazed[0], glazed[1], glazed[2])

        let white: UInt32 = switch light {
        case .dawn: 0xF6EDF2
        case .day, .unknown: 0xFBFDFF
        case .dusk: 0xF3E1E6
        case .night: 0xA3B2D6
        }
        snow = isGrey ? HeaderColor(white).mixed(with: far, 0.14) : HeaderColor(white)

        let clouds: [UInt32] = switch (light, isGrey) {
        case (.dawn, false): [0xFFF4EC, 0xE3C6CC, 0xF0E2E0]
        case (.dawn, true): [0xDAD8DC, 0xACADBA, 0xDCD9DB]
        case (.day, false): [0xFFFFFF, 0xCFE0EB, 0xEDF2F3]
        case (.day, true): [0xDCE1E4, 0xA6B2BC, 0xE3E7E8]
        case (.dusk, false): [0xFBE0D4, 0xC9AEC2, 0xE8D5D8]
        case (.dusk, true): [0xD3CDD4, 0xB4B2C0, 0xD5CDD1]
        case (.night, false): [0x4A5A80, 0x2A3859, 0x46536F]
        case (.night, true): [0x414D64, 0x283346, 0x465267]
        case (.unknown, _): [0xF6F9F9, 0xD3DFE5, 0xEDF0F0]
        }
        (cloudLight, cloudShade, mist) = (HeaderColor(clouds[0]), HeaderColor(clouds[1]), HeaderColor(clouds[2]))
    }
}

extension HeaderPalette {
    /// Dial's city: a dark one with its lights on, by day dimmer ones, a little
    /// of the hour's light on its walls. The river runs out into Dial's page.
    init(onDial light: HeaderScene.Light) {
        let night = HeaderPalette(.night, isGrey: false)
        let (glow, lit): (HeaderColor, Double) = switch light {
        case .dawn: (HeaderColor(0xFF8F6B), 0.75)
        case .day: (HeaderColor(0xFFB35C), 0.5)
        case .dusk: (HeaderColor(0xE8704A), 0.95)
        case .night: (HeaderColor(0x465ABE), 1)
        case .unknown: (HeaderColor(0x78879A), 0.5)
        }
        func wall(_ hex: UInt32, _ share: Double = 0.1) -> HeaderColor { HeaderColor(hex).mixed(with: glow, share) }
        (isDark, lamps, sky) = (true, lit, night.sky)
        (cloudLight, cloudShade, mist) = (night.cloudLight, night.cloudShade, night.mist)
        (far, town, land, roof) = (wall(0x20242B), wall(0x2B3038), wall(0x1B1F24), wall(0x3A3E46))
        (stone, stoneShade, copper) = (wall(0xB9BBBF), wall(0x85888E), wall(0x4F6F70))
        (brick, brickShade, figure, opening) = (wall(0x6A5F58), wall(0x4A4442), wall(0xA9B4B0), HeaderColor(0x1B1D21))
        (bridge, water, deep, ripple) = (wall(0x8D949E), wall(0x1A1D22, 0.06), HeaderColor(0x16181C), wall(0x6A727D))
        (glass, glassShade, glassLight) = (wall(0x343B46), wall(0x23282F), wall(0x566070))
        snow = wall(0xA9AEB8, 0.06)
    }
}

/// The header's text colours, set by the sky behind them. The temperature's
/// are deeper than on paper: the sky is darker.
struct HeaderInk: Equatable {
    let isLight: Bool
    /// Paper's and Dial's sky is drawn on their own page, day and night.
    var theme = Theme.frame

    var text: Color {
        guard theme == .frame else { return WeatherLook(theme).ink }
        return isLight ? Color(red: 1.000, green: 0.976, blue: 0.918) : Frame.ink  // #FFF9EA
    }
    var warm: Color { isLight ? Color(red: 1.000, green: 0.780, blue: 0.541) : Color(red: 0.478, green: 0.204, blue: 0.024) }  // #FFC78A, #7A3406
    var cold: Color { isLight ? Color(red: 0.722, green: 0.835, blue: 1.000) : Color(red: 0.094, green: 0.231, blue: 0.502) }  // #B8D5FF, #183B80
}

extension HeaderScene {
    /// Covered skies, rain, snow and fog take the grey palette.
    var isGrey: Bool { clouds > 0.75 || fall != nil || fog }
    var palette: HeaderPalette { HeaderPalette(light, isGrey: isGrey) }
    var ink: HeaderInk { HeaderInk(isLight: palette.isDark) }
    func ink(in theme: Theme) -> HeaderInk {
        theme == .frame ? ink : HeaderInk(isLight: theme == .dial, theme: theme)
    }

    /// 0 (a clear sky) to 4 (overcast): each has its own drawing.
    var cloudLevel: Int {
        switch clouds {
        case ..<0.08: 0
        case ..<0.3: 1
        case ..<0.55: 2
        case ..<0.8: 3
        default: 4
        }
    }
}
