import Foundation
import HestiaKit

/// The colour picked in Settings for each Home Assistant calendar, as a
/// `CalendarPalette` index by entity ID. Kept in UserDefaults: it holds no
/// event data, only which entity gets which colour, and stays on the iPad.
@MainActor
final class CalendarColorChoices: ObservableObject {
    nonisolated static let key = "calendar.colors"

    @Published private(set) var chosen: [String: Int]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        chosen = Self.stored(in: defaults)
    }

    func choose(_ index: Int?, for entityID: String) {
        chosen[entityID] = index
        defaults.set(chosen, forKey: Self.key)
        Log.calendar.notice("colour \(index == nil ? "automatic" : "picked", privacy: .public)")
    }

    nonisolated static func stored(in defaults: UserDefaults) -> [String: Int] {
        defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }
}

/// Where the calendar comes from: Home Assistant's calendars while the panel
/// is signed in to HA, otherwise the iPad's own (EventKit), as ADR 0008 says.
@MainActor
final class CalendarSources {
    enum Kind: String {
        case iPad, homeAssistant, sample
    }

    /// HA's calendars change in other apps; nothing tells Hestia, so it asks.
    static let homeAssistantRefresh: TimeInterval = 5 * 60

    let session: HASession
    let homeAssistant: HomeAssistantCalendar
    let colors: CalendarColorChoices
    private let debug: DebugOptions
    private lazy var eventKit = EventKitCalendar()
    private(set) var kind: Kind?

    init(debug: DebugOptions = .current, defaults: UserDefaults = .standard) {
        self.debug = debug
        session = debug.sampleHomeAssistant
            ? SampleHomeAssistant.session()
            : HASession(store: KeychainCredentialStore(), transport: URLSessionTransport())
        colors = CalendarColorChoices(defaults: defaults)
        nonisolated(unsafe) let defaults = defaults
        homeAssistant = HomeAssistantCalendar(
            ha: session, panel: .autoupdatingCurrent,
            chosenColors: { CalendarColorChoices.stored(in: defaults) }
        )
    }

    /// The model, reading the iPad's calendars until `select` says otherwise.
    func makeModel() -> CalendarModel {
        if debug.sampleCalendar {
            kind = .sample
            return CalendarModel(source: SampleCalendar(), requestAccess: { true })
        }
        kind = .iPad
        let eventKit = eventKit
        return CalendarModel(
            source: eventKit,
            requestAccess: { await eventKit.requestAccess() },
            changes: (.default, EventKitCalendar.changed)
        )
    }

    /// Points the model at HA or the iPad, following the HA link. True when it
    /// switched: start the model again then. Sign-in in progress changes nothing.
    func select(for status: HomeAssistantModel.Status, in model: CalendarModel) -> Bool {
        guard kind != .sample else { return false }
        let wanted: Kind
        switch status {
        case .signedIn: wanted = .homeAssistant
        case .signedOut: wanted = .iPad
        case .signingIn: return false
        }
        guard wanted != kind else { return false }
        kind = wanted
        switch wanted {
        case .homeAssistant:
            model.use(source: homeAssistant, requestAccess: { true }, refreshEvery: Self.homeAssistantRefresh)
        default:
            let eventKit = eventKit
            model.use(source: eventKit, requestAccess: { await eventKit.requestAccess() }, refreshEvery: nil)
        }
        Log.calendar.notice("source \(wanted.rawValue, privacy: .public)")
        return true
    }
}
