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

private struct MovingDetail: UIViewRepresentable {
    let image: UIImage
    let holiday: Holiday
    let theme: Theme

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.layer.contents = image.cgImage
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        // A change of artwork creates a new view. Minute ticks keep the phase.
        guard view.layer.animation(forKey: "holiday") == nil else { return }
        let group = CAAnimationGroup()
        group.duration = holiday == .birthday ? 1 : 2.4
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 10)
        var parts: [CAAnimation] = []
        if travel != 0 {
            let move = CABasicAnimation(keyPath: "transform.translation")
            move.fromValue = NSValue(cgSize: .zero)
            move.toValue = NSValue(cgSize: CGSize(width: holiday == .mayDay ? 4 : 0, height: travel))
            move.duration = group.duration
            parts.append(move)
        }
        if glows {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0.5
            fade.duration = group.duration
            parts.append(fade)
        }
        group.animations = parts
        view.layer.add(group, forKey: "holiday")
    }

    static func dismantleUIView(_ view: UIView, coordinator: ()) {
        view.layer.removeAnimation(forKey: "holiday")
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
