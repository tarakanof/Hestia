import Foundation
import HestiaKit

/// Where the chosen entity IDs are kept: UserDefaults in the app. They aren't
/// secrets, and nothing else about the entities is stored.
protocol HAButtonStore {
    func load() -> [String]
    func save(_ ids: [String])
}

struct DefaultsButtonStore: HAButtonStore {
    private let key = "ha.buttons"

    func load() -> [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    func save(_ ids: [String]) { UserDefaults.standard.set(ids, forKey: key) }
}

/// What Home Assistant has to choose from in Settings, as far as it has come.
enum HACatalog<Item: Equatable>: Equatable {
    case idle, loading, loaded([Item]), failed
}

/// The Home Assistant screen's buttons: the chosen entities, their live
/// states, taps, and the list Settings picks from.
@MainActor
final class HAButtonsModel: ObservableObject {
    enum Connection: Equatable {
        case connecting, live, offline, signedOut
        /// HA refused the panel's sign-in twice; the link stopped trying.
        case refused
    }

    enum Problem: Equatable {
        /// The tap didn't reach HA.
        case unreachable
        /// HA answered the tap with an error.
        case refused
    }

    /// One button: the chosen entity, and its state once HA sent it (nil when
    /// HA has no such entity).
    struct Button: Identifiable, Equatable {
        let entityID: String
        let state: HAEntityState?
        var id: String { entityID }
    }

    @Published private(set) var chosen: HAButtonList
    @Published private(set) var states: [String: HAEntityState] = [:]
    @Published private(set) var connection = Connection.connecting
    /// Buttons tapped whose call HA hasn't answered yet.
    @Published private(set) var pending: Set<String> = []
    @Published private(set) var problem: Problem?
    /// Every entity HA has, for Settings.
    @Published private(set) var catalog = HACatalog<HAEntityState>.idle
    /// HA's areas, to group the buttons by; nil until HA answered.
    @Published private(set) var areas: HAAreas?

    /// Counts sign-in changes: an answer from before one is dropped.
    private var signIn = 0

    private let link: HAEntityLink
    private let store: HAButtonStore
    /// The link found the panel signed out (HA refused the refresh token),
    /// whichever request found it: Settings must catch up.
    private let onSignedOut: () -> Void

    init(link: HAEntityLink, store: HAButtonStore, onSignedOut: @escaping () -> Void = {}) {
        self.link = link
        self.store = store
        self.onSignedOut = onSignedOut
        chosen = HAButtonList(ids: store.load())
    }

    var buttons: [Button] {
        chosen.ids.map { Button(entityID: $0, state: states[$0]) }
    }

    /// The chosen entities by area.
    var sections: [HouseSection] {
        HouseLayout.sections(chosen.ids, areas: areas)
    }

    // MARK: The screen

    /// Follows the chosen entities until the calling task is cancelled: run it
    /// from `.task(id:)` so a new choice starts a new subscription.
    func follow() async {
        connection = .connecting
        // Areas change rarely: asked for on each connection, beside the feed.
        var areaLoad: Task<Void, Never>?
        defer { areaLoad?.cancel() }
        for await update in await link.subscribe(chosen.ids) {
            switch update {
            case .connecting:
                connection = .connecting
            case .live(let live):
                states = live
                if connection != .live {
                    // A tap that failed while the link was down is old news.
                    problem = nil
                    Log.haButtons.notice("buttons live: \(live.count, privacy: .public) of \(self.chosen.ids.count, privacy: .public)")
                    areaLoad?.cancel()
                    areaLoad = Task { await self.loadAreas() }
                }
                connection = .live
            case .offline:
                connection = .offline
            case .refused:
                connection = .refused
                Log.haButtons.error("link stopped: HA refused the sign-in twice")
            case .signedOut:
                connection = .signedOut
                onSignedOut()
            }
        }
    }

    /// A failure keeps the areas HA sent before.
    func loadAreas() async {
        let asked = signIn
        do {
            let fresh = try await link.areas()
            guard asked == signIn, !Task.isCancelled else { return }
            areas = fresh
            // Counts only: area names can carry a person's name.
            let sections = sections.count
            Log.haButtons.notice("areas: \(fresh.all.count, privacy: .public), sections: \(sections, privacy: .public)")
        } catch {
            guard asked == signIn, !Task.isCancelled else { return }
            if case HALinkError.signedOut = error { onSignedOut() }
            Log.haButtons.error("areas not read: \(String(describing: error), privacy: .public)")
        }
    }

    func tap(_ entityID: String) async {
        guard connection == .live, !pending.contains(entityID),
              let call = states[entityID]?.tapAction
        else { return }
        problem = nil
        pending.insert(entityID)
        defer { pending.remove(entityID) }
        // The domain and service only: an entity ID can carry a name.
        Log.haButtons.notice("tap \(call.domain, privacy: .public).\(call.service, privacy: .public)")
        do {
            try await link.callService(call)
        } catch HALinkError.signedOut {
            problem = .unreachable
            onSignedOut()
        } catch HALinkError.failed(let code) {
            problem = .refused
            Log.haButtons.error("tap refused: \(code, privacy: .public)")
        } catch {
            problem = .unreachable
            Log.haButtons.error("tap failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Settings

    /// Fetches HA's entity list; an earlier list stays on screen meanwhile.
    func loadCatalog() async {
        if case .loaded = catalog {} else { catalog = .loading }
        let asked = signIn
        do {
            let all = try await link.states()
            guard asked == signIn else { return }
            catalog = .loaded(all)
            Log.haButtons.notice("entities listed: \(all.count, privacy: .public)")
        } catch {
            // Cancelled: the page went away, HA didn't fail.
            guard asked == signIn, !Task.isCancelled else { return }
            catalog = .failed
            if case HALinkError.signedOut = error { onSignedOut() }
            Log.haButtons.error("entities not listed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Signed out, or in to another server: nothing of the old one may be
    /// offered or shown.
    func signInChanged() {
        signIn += 1
        catalog = .idle
        states = [:]
        connection = .connecting
        areas = nil
    }

    func add(_ id: String) {
        guard chosen.add(id) else { return }
        save()
    }

    /// Adds an entity, or removes it when it is already chosen.
    func toggle(_ id: String) {
        if chosen.ids.contains(id) {
            chosen.remove(id)
            save()
        } else {
            add(id)
        }
    }

    func remove(at offsets: IndexSet) {
        chosen.remove(at: offsets)
        save()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        chosen.move(from: offsets, to: destination)
        save()
    }

    private func save() {
        store.save(chosen.ids)
        Log.haButtons.notice("buttons chosen: \(self.chosen.ids.count, privacy: .public)")
    }
}
