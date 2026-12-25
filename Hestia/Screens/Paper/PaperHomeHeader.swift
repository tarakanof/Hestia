import HestiaKit
import SwiftUI

/// The top of Paper's Home (#152): the clock, the date, the sky in words, the
/// gusts and the temperature, over the engraved scene. It ends on the hairline
/// the city stands on.
struct PaperHomeHeader: View {
    static let height: CGFloat = 150
    static let margin: CGFloat = 40

    let now: Date
    let scene: HeaderScene
    var weather: WeatherReport?
    var weatherAge: WeatherRefresh.Age?
    var warning: WeatherWarning.Level?
    var openWeather: (() -> Void)?
    /// How far the free sky's right end is from the header's.
    let moonInset: CGFloat
    /// Off in a test that looks at what is behind them.
    var showsWords = true

    /// The Moon, the sun and the bolt stand in the sky between the clock and
    /// the words, which a 12-hour clock leaves further right.
    static func moonInset(width: CGFloat, now: Date) -> CGFloat {
        let middle: CGFloat = Paper.time(now).count > 5 ? 440 : 325
        return width - middle - HeaderScenery.moonRoom(height: height) / 2
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(Paper.time(now)).rollingDigits(Paper.time(now)).font(Paper.serif(64))
                .lineLimit(1)
                .fixedSize()
                .opacity(showsWords ? 1 : 0)
                .background(PaperWash())
            Spacer(minLength: 28)
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(Paper.longDate(now)).font(Paper.text(22)).foregroundColor(WeatherLook(.paper).mute)
                    if let weather {
                        sky(weather).opensWeather(openWeather)
                        WeatherAgeMark(age: weatherAge, font: Paper.text(14), tint: WeatherLook(.paper).mute)
                    }
                }
                .lineLimit(1)
                .padding(.top, 4)
                if let weather {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        if let warning { HomeWarningSign(level: warning) }
                        Text(degrees(weather.now.temperature)).font(Paper.serif(50, weight: .regular)).lineLimit(1).fixedSize()
                    }
                    .opensWeather(openWeather)
                    .accessibilityIdentifier("paper-temperature")
                } else if let warning {
                    HomeWarningSign(level: warning).opensWeather(openWeather)
                }
            }
            .opacity(showsWords ? 1 : 0)
            .background(PaperWash())
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 20)
        .frame(height: Self.height, alignment: .top)
        .background(HeaderScenery(scene: scene, height: Self.height, moonInset: moonInset, theme: .paper).ignoresSafeArea())
    }

    private func sky(_ report: WeatherReport) -> some View {
        HStack(spacing: 14) {
            if report.now.condition != .unknown {
                Text(verbatim: report.now.condition.title).minimumScaleFactor(0.8)
            }
            if let wind = scene.wind, let strongest = wind.gust ?? wind.speed {
                HStack(spacing: 7) {
                    WindsockView(wind: wind, stripe: WeatherLook(.paper).line, line: Paper.ink, height: 26, isFine: true)
                    Text(verbatim: WeatherText.wind(strongest, locale: .app)).monospacedDigit()
                }
                .fixedSize()
                .windSign()
            }
        }
        .font(Paper.text(18))
        .frame(minHeight: 26)
    }
}

/// Clear paper behind the header's words, with soft edges: the engraving stops
/// short of them, as an engraver leaves room for a title.
private struct PaperWash: View {
    private static let cap: CGFloat = 52
    private static let edge: CGFloat = 26

    /// A small picture that stretches: soft edges need no blur on screen.
    private static let picture: CGImage? = {
        let side = Int(cap) * 2 + 2
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        // Only the shadow of a square that lies outside the picture.
        let away = CGFloat(side * 2)
        context.setShadow(offset: CGSize(width: away, height: 0), blur: 22, color: HeaderColor(0xF3EFE7).cg())
        context.setFillColor(HeaderColor(0xF3EFE7).cg())
        context.fill([CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: edge, dy: edge).offsetBy(dx: -away, dy: 0)])
        return context.makeImage()
    }()

    var body: some View {
        if let picture = Self.picture {
            Image(decorative: picture, scale: 1)
                .resizable(capInsets: EdgeInsets(top: Self.cap, leading: Self.cap, bottom: Self.cap, trailing: Self.cap))
                .padding(.horizontal, -(Self.edge + 15))
                .padding(.vertical, -(Self.edge + 11))
                .allowsHitTesting(false)
        }
    }
}
