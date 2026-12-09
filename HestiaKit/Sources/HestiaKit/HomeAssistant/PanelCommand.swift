import Foundation

/// A command Home Assistant sends the panel as a notification to
/// `notify.mobile_app_hestia`: the `message` names the command, `data` holds
/// its options. Any other message is shown as a banner.
///
/// ```yaml
/// action: notify.mobile_app_hestia
/// data:
///   message: wake
///   data: { screen: calendar }
/// ```
public enum PanelCommand: Equatable, Sendable {
    public enum Screen: String, Sendable, CaseIterable {
        case today, calendar, weather, dashboard
    }

    /// Active, on a screen when given.
    case wake(Screen?)
    /// Back to Ambient (or Night during night hours).
    case sleep
    /// Night now.
    case night
    /// End Night now.
    case day
    /// Screen brightness 0…1 until the display state next changes.
    case brightness(Double)
    /// Reload the dashboard (nothing yet: #10).
    case reload
    /// A text banner for 30 s.
    case banner(title: String?, message: String)

    /// Longest banner text kept; HA's notifications are short.
    static let messageLimit = 300
    static let titleLimit = 80
    /// LRE, RLE, PDF, LRO, RLO and LRI, RLI, FSI, PDI.
    static let bidiControls: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069]

    /// Reads a push notification event (`{message, title?, data?}`). Nil when
    /// any field is malformed: a command with a bad option is dropped, not
    /// guessed at.
    public init?(event: JSONValue) {
        guard let raw = event["message"]?.string else { return nil }
        let data: [String: JSONValue]
        switch event["data"] {
        case nil, .null?: data = [:]
        case .object(let fields)?: data = fields
        default: return nil
        }
        let title: String?
        switch event["title"] {
        case nil, .null?: title = nil
        case .string(let text)?: title = Self.clean(text, limit: Self.titleLimit)
        default: return nil
        }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "wake":
            switch data["screen"] {
            case nil, .null?: self = .wake(nil)
            case .string(let text)?:
                guard let screen = Screen(rawValue: text) else { return nil }
                self = .wake(screen)
            default: return nil
            }
        case "sleep": self = .sleep
        case "night": self = .night
        case "day": self = .day
        case "brightness":
            guard let level = data["level"]?.double, level.isFinite, (0...100).contains(level) else { return nil }
            self = .brightness(level / 100)
        case "reload": self = .reload
        default:
            guard let message = Self.clean(raw, limit: Self.messageLimit) else { return nil }
            self = .banner(title: title, message: message)
        }
    }

    /// For the log: the command, never the banner's text.
    public var logName: String {
        switch self {
        case .wake(let screen): screen.map { "wake \($0.rawValue)" } ?? "wake"
        case .sleep: "sleep"
        case .night: "night"
        case .day: "day"
        case .brightness: "brightness"
        case .reload: "reload"
        case .banner: "banner"
        }
    }

    /// Plain text: control characters become spaces, runs of space shrink,
    /// and it is cut to `limit`. Nil when nothing is left.
    static func clean(_ text: String, limit: Int) -> String? {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            // Control characters (Cc) become spaces. Format characters (Cf) stay,
            // since emoji need the joiner and tags, except the bidi embeddings,
            // overrides and isolates, which could reorder the text on screen.
            if scalar.properties.generalCategory == .control {
                kept.append(" ")
            } else if !Self.bidiControls.contains(scalar.value) {
                kept.append(scalar)
            }
        }
        let spaced = String(kept).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !spaced.isEmpty else { return nil }
        guard spaced.count > limit else { return spaced }
        return String(spaced.prefix(limit - 1)) + "…"
    }
}
