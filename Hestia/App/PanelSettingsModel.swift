import Combine
import Foundation
import HestiaKit

/// A brightness slider being dragged: the screen shows its level until it is
/// let go.
struct BrightnessPreview: Equatable {
    var setting: BrightnessLevel
    var level: Double
}

/// The panel's settings while Hestia runs. Every change is saved at once and
/// takes effect without a restart.
@MainActor
final class PanelSettingsModel: ObservableObject {
    @Published var settings: PanelSettings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings)
            Self.log(from: oldValue, to: settings)
        }
    }

    /// Not published: a drag moves it many times a second, and Settings would
    /// draw their page each time. The screen follows `previewChanged`.
    private(set) var preview: BrightnessPreview? {
        didSet { if preview != oldValue { previewChanged.send() } }
    }
    let previewChanged = PassthroughSubject<Void, Never>()

    private let store: PanelSettingsStore

    init(store: PanelSettingsStore = PanelSettingsStore()) {
        self.store = store
        settings = store.load()
    }

    /// The level the screen should have in `state` now.
    func brightness(for state: DisplayState, isNight: Bool) -> Double {
        preview?.level ?? settings.brightness.level(for: state, isNight: isNight)
    }

    /// A slider moved: show the level without saving it yet.
    func preview(_ setting: BrightnessLevel, at level: Double) {
        preview = BrightnessPreview(setting: setting, level: min(max(level, 0), 1))
    }

    /// The slider was let go: keep the level it shows.
    func commitPreview() {
        guard let preview else { return }
        // Saved first: the screen reads the setting once the preview ends.
        settings.brightness[preview.setting] = preview.level
        self.preview = nil
    }

    /// Keeps a member's school timetable, or removes it (nil). False, and the
    /// saved one stays, when it has a problem.
    @discardableResult
    func setTimetable(_ timetable: SchoolTimetable?, for member: UUID) -> Bool {
        var family = settings.family
        guard family.setTimetable(timetable, for: member) else { return false }
        settings.family = family
        return true
    }

    private static func log(from old: PanelSettings, to new: PanelSettings) {
        for level in BrightnessLevel.allCases where old.brightness[level] != new.brightness[level] {
            Log.app.notice("setting brightness \(level.rawValue, privacy: .public) \(new.brightness[level], format: .fixed(precision: 2), privacy: .public)")
        }
        if old.nightHours != new.nightHours {
            let hours = new.nightHours
            Log.app.notice("setting night hours \(hours.start.hour, privacy: .public):\(hours.start.minute, privacy: .public)-\(hours.end.hour, privacy: .public):\(hours.end.minute, privacy: .public)")
        }
        if old.lockTimeout != new.lockTimeout {
            Log.app.notice("setting lock timeout \(Int(new.lockTimeout), privacy: .public)s")
        }
        if old.theme != new.theme {
            Log.app.notice("setting theme \(new.theme.rawValue, privacy: .public)")
        }
        if old.family != new.family {
            // Counts only: names and timetables are personal.
            Log.app.notice("setting family: \(new.family.members.count, privacy: .public) members, \(new.family.sharedCalendars.count, privacy: .public) shared calendars, \(new.family.timetables.count, privacy: .public) timetables")
        }
        if old.countdowns != new.countdowns {
            // Count only: titles are personal.
            Log.app.notice("setting countdowns: \(new.countdowns.count, privacy: .public)")
        }
    }
}
