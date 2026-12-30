import Foundation
import HestiaKit

/// Home Assistant's to-do lists on the panel: each followed list's items, kept
/// live while a screen shows them, and ticks from whoever stands at the panel.
///
/// A tick shows at once and is rolled back when HA refuses it or it doesn't
/// reach HA. Once HA confirms it, it stays shown until HA's next update of the
/// list, which then speaks for itself.
@MainActor
final class ToDoModel: ObservableObject {
    enum Connection: Equatable {
        case connecting, live, offline, signedOut
        /// HA has no such list (or the panel's HA user may not read it).
        case missing
        /// HA refused the panel's sign-in twice; the link stopped trying.
        case refused
    }

    enum Problem: Equatable {
        /// The tick didn't reach HA.
        case unreachable
        /// HA answered the tick with an error.
        case refused
    }

    enum Catalog: Equatable {
        case idle, loading, loaded([HAToDoList]), failed
    }

    /// A tick sent to HA: the status it asked for, and whether HA said yes.
    private struct Tick: Equatable {
        let status: HAToDoItem.Status
        var confirmed = false
    }

    private struct ListState: Equatable {
        var items: [HAToDoItem] = []
        var connection = Connection.connecting
    }

    /// HA's items and the link's condition, by list entity ID.
    @Published private var lists: [String: ListState] = [:]
    /// Ticks by list, then item UID, shown over HA's items.
    @Published private var ticks: [String: [String: Tick]] = [:]
    /// The last tick that failed, by list.
    @Published private var problems: [String: Problem] = [:]
    /// HA's to-do lists, for Settings.
    @Published private(set) var catalog = Catalog.idle
    /// Which sign-in the model's data belongs to: `signInChanged` moves it on,
    /// so work started under an earlier one never publishes. A view that
    /// follows a list keys its task on it, so it follows again after a new
    /// sign-in (`follow` ends at the first update from an earlier one).
    @Published private(set) var generation = 0
    /// Each child's star helpers as HA sent them last (#65), by their list,
    /// while live.
    @Published private var starStates: [String: [String: HAEntityState]] = [:]

    private let link: HAToDoLink
    /// Where the star helpers come from; nil shows no stars.
    private let starsLink: HAEntityLink?
    /// What was logged last, so an update that changes nothing logs nothing.
    private var loggedStars: [String: [Int]] = [:]
    /// The link found the panel signed out: Settings must catch up.
    private let onSignedOut: () -> Void

    init(link: HAToDoLink, stars: HAEntityLink? = nil, onSignedOut: @escaping () -> Void = {}) {
        self.link = link
        self.starsLink = stars
        self.onSignedOut = onSignedOut
    }

    /// A list's items in HA's order, with ticks on their way shown.
    func items(in list: String) -> [HAToDoItem] {
        let shown = ticks[list] ?? [:]
        return (lists[list]?.items ?? []).map { item in
            guard let tick = shown[item.uid] else { return item }
            var ticked = item
            ticked.status = tick.status
            return ticked
        }
    }

    /// Why the list's last tick failed, until the next tick or the list
    /// comes back live.
    func problem(in list: String) -> Problem? {
        problems[list]
    }

    /// A list's items while it is live; nil otherwise, so a count on Home is
    /// never a stale one.
    func liveItems(in list: String) -> [HAToDoItem]? {
        connection(of: list) == .live ? items(in: list) : nil
    }

    func connection(of list: String) -> Connection {
        lists[list]?.connection ?? .connecting
    }

    /// Why the list shows nothing or can't be ticked; nil while all is well.
    func statusMessage(in list: String) -> String? {
        switch problem(in: list) {
        case .refused?: return String(localized: "Home Assistant didn't accept the tick.", bundle: .app, locale: .app)
        case .unreachable?: return String(localized: "The tick didn't reach Home Assistant.", bundle: .app, locale: .app)
        case nil: break
        }
        switch connection(of: list) {
        case .connecting: return String(localized: "Connecting to Home Assistant…", bundle: .app, locale: .app)
        case .live: return items(in: list).isEmpty ? String(localized: "Nothing on this list.", bundle: .app, locale: .app) : nil
        case .offline: return String(localized: "Home Assistant can't be reached. Trying again…", bundle: .app, locale: .app)
        case .missing: return String(localized: "Home Assistant has no such list, or the panel may not read it.", bundle: .app, locale: .app)
        case .refused, .signedOut: return String(localized: "Sign in to Home Assistant again.", bundle: .app, locale: .app)
        }
    }

    /// The item's tick hasn't been answered yet.
    func isPending(_ uid: String, in list: String) -> Bool {
        ticks[list]?[uid].map { !$0.confirmed } ?? false
    }

    // MARK: Following

    /// Follows one list until the calling task is cancelled, or the sign-in
    /// changes: run it from the showing view's `.task(id:)`.
    func follow(_ list: String) async {
        let started = generation
        lists[list, default: ListState()].connection = .connecting
        for await update in await link.subscribeToDo(list) {
            // Signed out or in elsewhere: this subscription speaks for the old one.
            guard generation == started else { return }
            switch update {
            case .connecting:
                lists[list, default: ListState()].connection = .connecting
            case .live(let items):
                let wasLive = connection(of: list) == .live
                lists[list] = ListState(items: items, connection: .live)
                // HA's update speaks for every tick it already confirmed.
                ticks[list] = ticks[list]?.filter { !$0.value.confirmed }
                // A tick that failed while the link was down is old news.
                if !wasLive { problems[list] = nil }
                let open = items.filter { !$0.isDone }.count
                // Ticked since 04:00 by HA's own times: shows they come through (#65).
                let today = ChoreStars.today(items, shownTicks: [], now: Date(), calendar: .autoupdatingCurrent)
                Log.toDo.notice("list \(wasLive ? "updated" : "live", privacy: .public): \(items.count, privacy: .public) items, \(open, privacy: .public) open, \(today, privacy: .public) ticked today")
            case .offline(.failed(let code)):
                // Deleted, or no longer readable: its old items must not show.
                lists[list] = ListState(items: [], connection: .missing)
                ticks[list] = nil
                // The list's own condition speaks now, not an older tick's.
                problems[list] = nil
                Log.toDo.error("list not followed: \(code, privacy: .public)")
            case .offline:
                lists[list, default: ListState()].connection = .offline
            case .refused:
                lists[list, default: ListState()].connection = .refused
                Log.toDo.error("link stopped: HA refused the sign-in twice")
            case .signedOut:
                lists[list, default: ListState()].connection = .signedOut
                onSignedOut()
            }
        }
    }

    /// Follows several lists at once (every member's, from `RootView`), and
    /// the star helpers of `starLists` (the children's chore lists), until the
    /// calling task is cancelled.
    func follow(lists: [String], starLists: [String] = []) async {
        await withTaskGroup(of: Void.self) { group in
            for list in lists {
                group.addTask { await self.follow(list) }
            }
            for list in Set(starLists) {
                group.addTask { await self.followStars(of: list) }
            }
        }
    }

    /// Follows one child's star helpers (#65) on the link the lists use. A
    /// subscription of its own per child: one for all could pass the link's
    /// cap on entities and leave a child without stars.
    private func followStars(of list: String) async {
        guard let starsLink, let helpers = StarHelpers(list: list) else { return }
        let started = generation
        starStates[list] = nil
        for await update in await starsLink.subscribe(helpers.all) {
            guard generation == started else { return }
            switch update {
            case .live(let states):
                starStates[list] = states
                // Numbers only, never the reward's text.
                let stars = stars(for: list, now: Date(), calendar: .autoupdatingCurrent)
                let numbers = [states.count] + (stars.map { [$0.banked, $0.today, $0.goal] } ?? [])
                if numbers != loggedStars[list] {
                    loggedStars[list] = numbers
                    Log.toDo.notice("stars live: \(states.count, privacy: .public) of 4 helpers, \(numbers.dropFirst().map(String.init).joined(separator: " "), privacy: .public) (banked today goal)")
                }
            case .connecting, .offline, .refused, .signedOut:
                // The lists' own follow tells Settings about a sign-out.
                starStates[list] = nil
            }
        }
    }

    /// A child's stars: HA's banked count, goal and reward, and the chores
    /// ticked since 04:00. Nil unless the list and its helpers are live.
    func stars(for list: String, now: Date, calendar: Calendar) -> ChoreStars? {
        guard let states = starStates[list], connection(of: list) == .live, let helpers = StarHelpers(list: list) else { return nil }
        // Every tick shown over HA's items, answered or not: until HA's update
        // brings the new time, the item carries its old one.
        let shown = Set(ticks[list]?.keys.map { $0 } ?? [])
        return ChoreStars(states: states, helpers: helpers, today: ChoreStars.today(
            items(in: list), shownTicks: shown, now: now, calendar: calendar, rewardGiven: helpers.rewardGiven(in: states)
        ))
    }


    // MARK: Ticking

    /// Ticks an open item done, or opens a done one again.
    func toggle(_ uid: String, in list: String) async {
        guard connection(of: list) == .live, !isPending(uid, in: list),
              let item = items(in: list).first(where: { $0.uid == uid })
        else { return }
        let status: HAToDoItem.Status = item.isDone ? .needsAction : .completed
        problems[list] = nil
        ticks[list, default: [:]][uid] = Tick(status: status)
        // The new status only: never the item's text or the list's name.
        Log.toDo.notice("tick: \(status.rawValue, privacy: .public)")
        do {
            try await link.setToDo(uid, in: list, to: status)
            guard ticks[list]?[uid] == Tick(status: status) else { return }
            if lists[list]?.items.first(where: { $0.uid == uid })?.status == status {
                // HA's update came before its answer.
                ticks[list]?[uid] = nil
            } else {
                ticks[list]?[uid]?.confirmed = true
            }
        } catch {
            // Signed out or in elsewhere meanwhile: the tick is gone already.
            guard ticks[list]?[uid] == Tick(status: status) else { return }
            ticks[list]?[uid] = nil
            switch error {
            case HALinkError.signedOut:
                problems[list] = .unreachable
                onSignedOut()
            case HALinkError.failed(let code):
                problems[list] = .refused
                Log.toDo.error("tick refused: \(code, privacy: .public)")
            default:
                problems[list] = .unreachable
                Log.toDo.error("tick failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: Settings

    /// Fetches HA's to-do lists; an earlier list stays on screen meanwhile.
    func loadCatalog() async {
        if case .loaded = catalog {} else { catalog = .loading }
        let started = generation
        do {
            let all = try await link.toDoLists()
            guard generation == started else { return }
            catalog = .loaded(all)
            Log.toDo.notice("lists found: \(all.count, privacy: .public)")
        } catch {
            // Cancelled: the page went away, HA didn't fail.
            guard generation == started, !Task.isCancelled else { return }
            catalog = .failed
            if case HALinkError.signedOut = error { onSignedOut() }
            Log.toDo.error("lists not found: \(String(describing: error), privacy: .public)")
        }
    }

    /// Signed out, or in to another server: nothing of the old one may show.
    func signInChanged() {
        generation += 1
        catalog = .idle
        lists = [:]
        ticks = [:]
        problems = [:]
        starStates = [:]
        loggedStars = [:]
    }
}
