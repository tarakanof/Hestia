import Foundation
import HestiaKit

/// Who's home, for Home's People column: the family's Home Assistant persons,
/// kept live for as long as the panel runs signed in, and the persons
/// Settings picks from. Follows them over the WebSocket link the buttons and
/// to-do lists use.
///
/// `RootView` runs `follow`, not Home: Home comes and goes with every walk-by,
/// and each new subscription after a refused token would spend two more
/// failed logins toward HA's ban.
@MainActor
final class PeopleModel: ObservableObject {
    enum Connection: Equatable {
        case connecting, live, offline, signedOut
        /// HA refused the panel's sign-in twice; the link stopped trying.
        case refused
    }

    enum Catalog: Equatable {
        case idle, loading, loaded([HAEntityState]), failed
    }

    /// Places HA hasn't confirmed for this long show as dashes.
    static let staleAfter: TimeInterval = 5 * 60
    /// Home's clock ticks each minute and passes the minute's start, so the
    /// date `rows(for:at:)` gets trails the real time by up to this.
    static let clockStep: TimeInterval = 60

    /// What HA sent last for the followed persons. Kept while the link is
    /// down and tries again, until `staleAfter`.
    @Published private(set) var states: [String: HAEntityState] = [:]
    @Published private(set) var connection = Connection.connecting
    /// HA's `person.*` entities, for Settings › Family.
    @Published private(set) var catalog = Catalog.idle
    /// Which sign-in the model's data belongs to: `signInChanged` moves it on,
    /// so work started under an earlier one never publishes. `RootView` keys
    /// its follow task on it, so it follows again after a new sign-in.
    @Published private(set) var generation = 0
    /// When the feed stopped being live, after it was: the places shown are
    /// HA's as of then. Nil while live, and before the first live update.
    @Published private(set) var lostAt: Date?
    /// The sign-in HA refused twice: no more following until it changes.
    private var refusedIn: Int?
    /// The newest `follow`: an older one, superseded by a new list of
    /// persons, drops whatever it still had on its way.
    private var following: UUID?

    private let link: HAEntityLink
    /// The link found the panel signed out: Settings must catch up.
    private let onSignedOut: () -> Void
    /// What was logged last, so a feed update that moves nobody logs nothing.
    private var logged: PersonPlace.Counts?
    private let now: () -> Date

    init(link: HAEntityLink, now: @escaping () -> Date = Date.init, onSignedOut: @escaping () -> Void = {}) {
        self.link = link
        self.now = now
        self.onSignedOut = onSignedOut
    }

    /// The People column for `family` at `date`: none while signed out, and
    /// dashes once the link has been down for `staleAfter`.
    func rows(for family: Family, at date: Date) -> [PersonRow] {
        guard connection != .signedOut, !family.personIDs.isEmpty else { return [] }
        // A clock set back before the loss expires them too, never stretches
        // it; a date from the minute the link dropped in is just Home's tick.
        if let lostAt, date.timeIntervalSince(lostAt) < -Self.clockStep
            || date.timeIntervalSince(lostAt) >= Self.staleAfter {
            return family.people([:])
        }
        return family.people(states)
    }

    /// Follows the persons until the calling task is cancelled, or the
    /// sign-in changes: run it from `RootView`'s `.task(id:)`, keyed on the
    /// persons and `generation`. After HA refused the sign-in it returns at
    /// once until the sign-in changes.
    func follow(_ persons: [String]) async {
        guard !persons.isEmpty, refusedIn != generation else { return }
        let started = generation
        let me = UUID()
        following = me
        connection = .connecting
        logged = nil
        for await update in await link.subscribe(persons) {
            // Signed in elsewhere, or a newer follow took over.
            guard generation == started, following == me, !Task.isCancelled else { return }
            if case .live = update {} else if lostAt == nil, !states.isEmpty {
                // The places shown stop being current here, whatever follows.
                lostAt = now()
            }
            switch update {
            case .connecting:
                connection = .connecting
            case .live(let live):
                states = live
                connection = .live
                lostAt = nil
                // Counts only: names and zones are personal data.
                let counts = PersonPlace.counts(persons.map { PersonPlace(live[$0]) })
                if counts != logged {
                    logged = counts
                    Log.people.notice("people live: \(persons.count, privacy: .public), home \(counts.home, privacy: .public), away \(counts.away, privacy: .public), zone \(counts.zone, privacy: .public), unknown \(counts.unknown, privacy: .public)")
                }
            case .offline:
                connection = .offline
            case .refused:
                connection = .refused
                refusedIn = started
                states = [:]
                Log.people.error("link stopped: HA refused the sign-in twice")
            case .signedOut:
                connection = .signedOut
                states = [:]
                onSignedOut()
            }
        }
    }

    // MARK: Settings

    /// Fetches HA's persons; an earlier list stays on screen meanwhile.
    func loadCatalog() async {
        if case .loaded = catalog {} else { catalog = .loading }
        let started = generation
        do {
            let persons = PersonPlace.persons(in: try await link.states())
            guard generation == started else { return }
            catalog = .loaded(persons)
            Log.people.notice("persons found: \(persons.count, privacy: .public)")
        } catch {
            // Cancelled: the page went away, HA didn't fail.
            guard generation == started, !Task.isCancelled else { return }
            catalog = .failed
            if case HALinkError.signedOut = error { onSignedOut() }
            Log.people.error("persons not found: \(String(describing: error), privacy: .public)")
        }
    }

    /// Signed out, or in to another server: nothing of the old one may show.
    func signInChanged() {
        generation += 1
        catalog = .idle
        states = [:]
        connection = .connecting
        lostAt = nil
        logged = nil
    }
}
