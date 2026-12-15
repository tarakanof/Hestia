import Foundation
import HestiaKit

/// Who's home, for Home's People column: the family's Home Assistant persons,
/// kept live while Home shows them, and the persons Settings picks from.
/// Follows them over the WebSocket link the buttons and to-do lists use.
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

    /// What HA sent last for the followed persons. Kept while the link is
    /// down and tries again, as the buttons keep theirs.
    @Published private(set) var states: [String: HAEntityState] = [:]
    @Published private(set) var connection = Connection.connecting
    /// HA's `person.*` entities, for Settings › Family.
    @Published private(set) var catalog = Catalog.idle
    /// Which sign-in the model's data belongs to: `signInChanged` moves it on,
    /// so work started under an earlier one never publishes. Home keys its
    /// task on it, so it follows again after a new sign-in.
    @Published private(set) var generation = 0

    private let link: HAEntityLink
    /// The link found the panel signed out: Settings must catch up.
    private let onSignedOut: () -> Void
    /// What was logged last, so a feed update that moves nobody logs nothing.
    private var logged: PersonPlace.Counts?

    init(link: HAEntityLink, onSignedOut: @escaping () -> Void = {}) {
        self.link = link
        self.onSignedOut = onSignedOut
    }

    /// The People column for `family`: none while signed out.
    func rows(for family: Family) -> [PersonRow] {
        guard connection != .signedOut, !family.personIDs.isEmpty else { return [] }
        return family.people(states)
    }

    /// Follows the persons until the calling task is cancelled, or the
    /// sign-in changes: run it from Home's `.task(id:)`.
    func follow(_ persons: [String]) async {
        guard !persons.isEmpty else { return }
        let started = generation
        connection = .connecting
        logged = nil
        for await update in await link.subscribe(persons) {
            guard generation == started else { return }
            switch update {
            case .connecting:
                connection = .connecting
            case .live(let live):
                states = live
                connection = .live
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
            guard generation == started else { return }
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
        logged = nil
    }
}
