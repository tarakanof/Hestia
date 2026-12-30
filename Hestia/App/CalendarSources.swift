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

/// A calendar a family member can have, or the household can share.
struct CalendarChoice: Equatable, Identifiable {
    let id: String
    let name: String
}

extension [CalendarChoice] {
    /// With those of `chosen` the source no longer has: the screens say their
    /// plans are missing, so they can still be turned off.
    func adding(_ chosen: [String]) -> [CalendarChoice] {
        let listed = Set(map(\.id))
        return self + chosen.filter { !listed.contains($0) }.map {
            CalendarChoice(id: $0, name: String(localized: "Unavailable calendar", bundle: .app, locale: .app))
        }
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
    /// HA's calendars for the current link. Each switch to HA starts a new
    /// one, so nothing read through an earlier link stands in for this one.
    private(set) var homeAssistant: HomeAssistantCalendar
    let colors: CalendarColorChoices
    private let debug: DebugOptions
    private let defaults: UserDefaults
    private lazy var eventKit = EventKitCalendar()
    private(set) var kind: Kind?
    /// Home Assistant's events kept across launches (not the pretend one's,
    /// and not the iPad's: EventKit reads them at once).
    private let keep: CalendarKeep

    init(
        debug: DebugOptions = .current, defaults: UserDefaults = .standard, session: HASession? = nil,
        keep: CalendarKeep = FileCalendarKeep()
    ) {
        self.debug = debug
        self.defaults = defaults
        self.keep = keep
        let session = session ?? (debug.sampleHomeAssistant
            ? SampleHomeAssistant.session()
            : HASession(store: KeychainCredentialStore(), transport: URLSessionTransport()))
        self.session = session
        colors = CalendarColorChoices(defaults: defaults)
        homeAssistant = Self.homeAssistant(session: session, defaults: defaults)
    }

    private static func homeAssistant(session: HASession, defaults: UserDefaults) -> HomeAssistantCalendar {
        nonisolated(unsafe) let defaults = defaults
        return HomeAssistantCalendar(
            ha: session, panel: .autoupdatingCurrent,
            // A family member's colour wins for their calendars.
            chosenColors: {
                PanelSettingsStore(defaults: defaults).load().family
                    .calendarColors(over: CalendarColorChoices.stored(in: defaults))
            },
            onUnread: { count in Log.calendar.error("\(count, privacy: .public) calendars could not be read") }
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

    /// The calendars a family member can have, from the source in use: HA's
    /// (the last load's when HA can't be reached), or the iPad's. Nil when
    /// they can't be read.
    func choices() async -> [CalendarChoice]? {
        switch kind {
        case .homeAssistant?:
            let listed: [HACalendar]
            if let fresh = try? await homeAssistant.listCalendars() {
                listed = fresh
            } else {
                listed = await homeAssistant.calendars
                if listed.isEmpty { return nil }
            }
            return listed.map { CalendarChoice(id: $0.entityID, name: $0.name) }
        case .sample?:
            return SampleEvents.people.map { CalendarChoice(id: $0.entityID, name: $0.name) }
        case .iPad?, nil:
            return eventKit.calendars()
        }
    }

    /// Points the model at HA or the iPad, following the HA link. True when it
    /// switched: start the model again then. Sign-in in progress, or not
    /// read yet, changes nothing.
    func select(for status: HomeAssistantModel.Status, in model: CalendarModel) -> Bool {
        guard kind != .sample else { return false }
        let wanted: Kind
        switch status {
        case .signedIn: wanted = .homeAssistant
        case .signedOut: wanted = .iPad
        case .signingIn, .unread: return false
        }
        // Signed out: what Home Assistant's calendars held goes, also on a
        // launch that starts signed out (a sign-out cut short left the file).
        if wanted == .iPad { keep.clear() }
        guard wanted != kind else { return false }
        kind = wanted
        switch wanted {
        case .homeAssistant:
            homeAssistant = Self.homeAssistant(session: session, defaults: defaults)
            var kept: (store: CalendarKeep, owner: String)?
            if case .signedIn(let server) = status, !debug.sampleHomeAssistant {
                kept = (keep, server.url.absoluteString)
            }
            model.use(source: homeAssistant, requestAccess: { true }, refreshEvery: Self.homeAssistantRefresh, keep: kept)
        default:
            let eventKit = eventKit
            model.use(source: eventKit, requestAccess: { await eventKit.requestAccess() }, refreshEvery: nil)
        }
        Log.calendar.notice("source \(wanted.rawValue, privacy: .public)")
        return true
    }
}
