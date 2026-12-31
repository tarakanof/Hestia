import HestiaKit
import SwiftUI

/// The two transparent layers share a canvas. Only the detail moves, leaving
/// the skyline and the rest of the illustration alone.
struct HolidayPicture: View {
    let holiday: Holiday
    let theme: Theme
    @Environment(\.headerMotion) private var motion
    @Environment(\.headerEffects) private var effects
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let name = "holiday-\(theme.rawValue)-\(holiday.rawValue)"
        let moves = HeaderScenery.moves(motion, reduceMotion: reduceMotion, savesPower: savesPower, effects: effects)
        ZStack {
            if let base = UIImage(named: name) { Image(uiImage: base).resizable() }
            if let detail = UIImage(named: name + "-detail") {
                if moves {
                    MovingDetail(image: detail, holiday: holiday, theme: theme).id(name)
                } else {
                    Image(uiImage: detail).resizable()
                }
            }
        }
        .aspectRatio(1.6, contentMode: .fit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

private struct MovingDetail: View {
    let image: UIImage
    let holiday: Holiday
    let theme: Theme
    @State private var second = false

    var body: some View {
        Image(uiImage: image).resizable()
            .offset(x: second && holiday == .mayDay ? 4 : 0, y: second ? travel : 0)
            .opacity(second && glows ? 0.5 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: holiday == .birthday ? 1 : 2.4).repeatForever()) {
                    second = true
                }
            }
    }

    private var travel: CGFloat {
        switch holiday {
        case .maslenitsa, .mayDay, .valentine: -4
        case .womensDay: 9
        case .easter: -1
        case .halloween where theme == .dial: -3
        default: 0
        }
    }

    private var glows: Bool {
        switch holiday {
        case .fireworks, .tree, .birthday, .saintSava, .maslenitsa, .womensDay: true
        case .halloween: theme != .dial
        default: false
        }
    }
}
