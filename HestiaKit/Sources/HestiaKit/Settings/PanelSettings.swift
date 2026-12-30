import Foundation

/// The panel's own settings, changed in Settings and kept in UserDefaults:
/// nothing here is secret (the PIN and Home Assistant tokens live in the
/// Keychain). Other areas add their settings as more fields; decoding keeps
/// the default for any field a saved copy doesn't have.
public struct PanelSettings: Equatable, Sendable, Codable {
    /// Screen brightness for each display state.
    public var brightness: DisplayBrightness
    public var nightHours: NightHours
    /// How long the panel stays unlocked after it was unlocked or last
    /// touched.
    public var lockTimeout: TimeInterval
    /// The look of every screen.
    public var theme: Theme
    /// The household's members and shared calendars (Settings › Family).
    public var family: Family
    /// What Home counts down to (Settings › Calendar).
    public var countdowns: [Countdown]

    public static let defaults = PanelSettings(
        brightness: .defaults, nightHours: .default, lockTimeout: 900, theme: .frame
    )

    /// The shortest and longest timeout Settings offers.
    public static let timeouts: ClosedRange<TimeInterval> = 15...3600

    public init(
        brightness: DisplayBrightness,
        nightHours: NightHours,
        lockTimeout: TimeInterval,
        theme: Theme = .frame,
        family: Family = Family(),
        countdowns: [Countdown] = []
    ) {
        self.brightness = brightness
        self.nightHours = nightHours
        self.lockTimeout = lockTimeout
        self.theme = theme
        self.family = family
        self.countdowns = countdowns
    }

    /// What the display state machine needs.
    public var display: DisplaySettings {
        DisplaySettings(nightHours: nightHours, unlockTimeout: lockTimeout)
    }

    /// Every value within what Settings offers, so a damaged or hand-edited
    /// copy can't leave the panel dark or stuck awake.
    public func validated() -> PanelSettings {
        var valid = self
        valid.brightness = brightness.validated()
        valid.nightHours = NightHours(start: nightHours.start.validated(), end: nightHours.end.validated())
        valid.lockTimeout = Self.timeout(lockTimeout, else: Self.defaults.lockTimeout)
        valid.family = family.validated()
        valid.countdowns = Countdowns.validated(countdowns)
        return valid
    }

    private static func timeout(_ value: TimeInterval, else fallback: TimeInterval) -> TimeInterval {
        value.isFinite ? min(max(value, timeouts.lowerBound), timeouts.upperBound) : fallback
    }

    private enum CodingKeys: String, CodingKey {
        case brightness, nightHours, lockTimeout, theme, family, countdowns
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        // A damaged value loses only itself, not the other settings.
        brightness = (try? values.decodeIfPresent(DisplayBrightness.self, forKey: .brightness)) ?? defaults.brightness
        nightHours = (try? values.decodeIfPresent(NightHours.self, forKey: .nightHours)) ?? defaults.nightHours
        // The separate Active and Glance times of earlier versions are left
        // behind: a panel that had them gets the default.
        lockTimeout = (try? values.decodeIfPresent(TimeInterval.self, forKey: .lockTimeout)) ?? defaults.lockTimeout
        // A theme this version doesn't know (from a later one) gives the default.
        theme = (try? values.decodeIfPresent(Theme.self, forKey: .theme)) ?? defaults.theme
        // A damaged family loses only the family, not the other settings.
        family = (try? values.decodeIfPresent(Family.self, forKey: .family)) ?? defaults.family
        countdowns = (try? values.decodeIfPresent([Countdown].self, forKey: .countdowns)) ?? defaults.countdowns
    }
}

/// Keeps `PanelSettings` in UserDefaults as JSON under one key.
public struct PanelSettingsStore {
    public static let key = "panel.settings"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The saved settings, or the defaults when none are saved or they can't
    /// be read.
    public func load() -> PanelSettings {
        guard let data = defaults.data(forKey: Self.key),
              let settings = try? JSONDecoder().decode(PanelSettings.self, from: data)
        else { return .defaults }
        return settings.validated()
    }

    public func save(_ settings: PanelSettings) {
        if let data = try? JSONEncoder().encode(settings.validated()) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
