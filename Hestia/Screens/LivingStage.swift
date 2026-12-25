import HestiaKit
import SwiftUI

/// Where the header's pictures stand when the scene fills a whole screen (#154).
///
/// Blown up to a screen's height each would be four times the header's and
/// take seconds to draw on the wall iPad. Here each kind has its own scale: the
/// city keeps nearly its size on the horizon and is cut to the page, soft
/// clouds and fog have fewer pixels than points, and rain repeats downwards.
struct LivingStage: Equatable {
    let theme: Theme
    /// Below the page's top safe area, down to the screen's edge.
    let size: CGSize
    /// Where the page starts under the screen's top edge.
    var top: CGFloat = 0
    /// The line the city stands on; Dial has none.
    let ground: CGFloat
    /// Where the words end: what falls is faint behind them.
    let words: CGFloat
    /// The free sky ends here on the right, at the days.
    let edge: CGFloat

    /// Points for one of the header's design points.
    func unit(_ part: HeaderArt.Part) -> CGFloat {
        switch part {
        case .clouds, .banks, .sketch(.clouds), .sketch(.banks): theme == .paper ? 1.8 : 2.5
        case .stars, .sketch(.stars): 2
        case .city, .paperHome, .season(.tree), .season(.puff), .season(.drift): city
        case .bolt, .sketch(.bolt): 3
        case .sketch(.skyLines): 1.2
        case .sketch(.skyGlow): 1
        default: air
        }
    }

    var city: CGFloat { Self.city(theme) }
    static func city(_ theme: Theme) -> CGFloat { theme == .paper ? 1.35 : 1.4 }
    /// What falls, flies and blows.
    let air: CGFloat = 1.7

    private func pixels(_ part: HeaderArt.Part, scale: CGFloat) -> CGFloat {
        switch part {
        case .clouds, .sketch(.clouds): theme == .paper ? min(scale, 1.5) : 0.6
        case .banks, .sketch(.banks): theme == .paper ? min(scale, 1.5) : 0.4
        case .bolt, .sketch(.bolt): min(scale, 1.5)
        case .gusts, .sketch(.gusts), .sketch(.skyGlow), .season(.puff): 1
        default: scale
        }
    }

    /// The part of the city on the page, in its design points: the
    /// waterfront on the left, the bridge before the days.
    var cityStart: CGFloat { Self.cityStart(theme) }
    static func cityStart(_ theme: Theme) -> CGFloat { theme == .paper ? 200 : 40 }
    /// Kula Belgrade's middle on the page; it stands higher than the sun gets.
    static func tower(_ theme: Theme) -> CGFloat {
        ((theme == .paper ? PaperHomeArt.towerX : HeaderArt.towerX) - cityStart(theme)) * city(theme)
    }

    func picture(_ part: HeaderArt.Part, scale: CGFloat) -> HeaderArt.Picture {
        let unit = unit(part)
        let start: CGFloat? = switch part {
        case .city, .paperHome(.city), .paperHome(.water): cityStart
        case .stars, .sketch(.stars): 0
        default: nil
        }
        let cut = start.map { $0...min($0 + (size.width / unit).rounded(.up), HeaderArt.size(of: part).width) }
        return HeaderArt.Picture(part: part, height: HeaderArt.designHeight * unit, pixels: pixels(part, scale: scale), cut: cut)
    }

    /// How far down the page the picture's top is.
    func offset(_ part: HeaderArt.Part) -> CGFloat {
        switch part {
        case .clouds(_, _, _, let isNear), .sketch(.clouds(_, _, let isNear)): isNear ? theme == .paper ? 60 : 16 : 0
        case .banks, .sketch(.banks): theme == .dial ? size.height * 0.3 : ground - (theme == .paper ? 172 : 160) * unit(part)
        case .city: ground - HeaderArt.waterline * city
        case .season(.tree), .season(.puff): ground - (theme == .paper ? PaperHomeArt.ground : HeaderArt.waterline) * city
        case .paperHome(.city): ground - PaperHomeArt.citySize.height * city
        case .paperHome(.water): ground
        case .paperHome: ground - PaperHomeArt.ground * city
        case .season(.drift): ground - HeaderArt.size(of: part).height * city
        case .bolt, .sketch(.bolt): 150
        // Over the figure and in the free sky, not through the small print.
        case .gusts, .sketch(.gusts): theme == .dial ? 96 : 196
        default: 0
        }
    }

    /// In the free sky beside the words.
    var boltLeft: CGFloat { edge - HeaderArt.boltSize.width * 3 - 10 }

    /// The stars' one picture, and once more below it turned round.
    var starBands: [CGFloat] { [0, 250] }

    /// Where hail lands, in points.
    var hailGround: CGFloat? { theme == .dial ? nil : ground - 2 }
}

extension HeaderScene {
    /// Every picture of Living sky, but the sun and the Moon: they are its handle.
    func livingParts(_ theme: Theme) -> [HeaderArt.Part] {
        let all: [HeaderArt.Part] = switch theme {
        case .frame: parts
        case .paper: sketchParts(.paper) + [paperCity, paperWater] + paperTrees + [paperCurl].compactMap { $0 }
        case .dial: sketchParts(.dial)
        }
        return all.compactMap { part in
            switch part {
            case .sun, .moon, .sketch(.sun), .sketch(.moon): nil
            case .sketch(.lines(let dark)): .sketch(.skyLines(dark: dark))
            case .sketch(.glow(let light, let level, let fall)): .sketch(.skyGlow(light, level: level, fall: fall))
            default: part
            }
        }
    }
}
