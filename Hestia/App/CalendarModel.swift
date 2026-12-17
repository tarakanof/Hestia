import Foundation
import HestiaKit

/// Whether Hestia may read the iPad's calendars.
enum CalendarAccess: Equatable {
    case unknown, granted, denied
}

/// Loads the events the agenda shows (today and the coming days) and keeps them
/// current: on calendar changes, when a new day starts, and on a schedule for
/// a source that asks for one (Home Assistant). Events stay on the iPad; only
/// counts are logged.
@MainActor
final class CalendarModel: ObservableObject {
    @Published private(set) var access: CalendarAccess = .unknown
    @Published private(set) var events: [CalendarEvent] = []
    /// Home Assistant no longer accepts the panel (it refused the refresh
    /// token): the HA link should check itself, so the panel falls back to
    /// the iPad's calendars.
    var onSignedOut: (() -> Void)?

    /// Days the agenda shows, from today: Home lists today and the six
    /// days after it.
    static let dayCount = 7
    /// After a failed read, try again this soon.
    static let retryAfter: TimeInterval = 60

    let calendar: Calendar
    private var source: CalendarSource
    private var requestAccess: () async -> Bool
    /// Reload this often; nil when the source reports its own changes.
    private var refreshEvery: TimeInterval?
    private let now: () -> Date
    /// The ranges `events` covers: the agenda days, and the page being
    /// browsed (one range when they touch).
    private var loadedRanges: [DateInterval] = []
    /// The day the last good load was for; a new day reloads. Nil until the
    /// current source has been read once.
    @Published private var loadedDay: Date?

    /// The current source has been read at least once, so an empty agenda
    /// means a free one (Home says so only then).
    var hasLoaded: Bool { loadedDay != nil }
    /// The page the Calendar screen shows, loaded next to the agenda days.
    private var browsing: DateInterval?
    /// The screen that asked for `browsing`.
    private var browser: UUID?
    private var lastAttempt: Date?
    private var lastFailed = false
    private var observer: ObserverToken?
    private var pendingReload: Task<Void, Never>?
    /// Counts reloads started; only the latest one may publish what it read,
    /// so an older fetch that finishes last can't bring back stale events.
    private var generation = 0
    /// The generation whose load last finished; behind `generation` while a
    /// load is in flight.
    private var settled = 0

    init(
        source: CalendarSource,
        requestAccess: @escaping () async -> Bool,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { Date() },
        changes: (center: NotificationCenter, name: Notification.Name)? = nil,
        refreshEvery: TimeInterval? = nil
    ) {
        self.source = source
        self.requestAccess = requestAccess
        self.refreshEvery = refreshEvery
        self.calendar = calendar
        self.now = now
        if let changes {
            let token = changes.center.addObserver(
                forName: changes.name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pendingReload = Task { await self.reload() }
                }
            }
            observer = ObserverToken(center: changes.center, token: token)
        }
    }

    /// Reads from another source from now on (Home Assistant signed in or
    /// out). Forgets the old source's events; call `start()` next.
    func use(source: CalendarSource, requestAccess: @escaping () async -> Bool, refreshEvery: TimeInterval?) {
        self.source = source
        self.requestAccess = requestAccess
        self.refreshEvery = refreshEvery
        forget()
        access = .unknown
    }

    /// Asks for access (iPadOS prompts only the first time), then loads. Run again
    /// whenever the app comes back, so a change made in Settings takes effect.
    func start() async {
        let granted = await requestAccess()
        access = granted ? .granted : .denied
        Log.calendar.notice("access \(granted ? "granted" : "denied", privacy: .public)")
        if granted {
            await reload()
        } else {
            forget()
        }
    }

    /// Reloads when the day has changed since the last load, and when the
    /// source's refresh (or a retry after a failure) is due.
    func tick() async {
        guard access == .granted else { return }
        // After a failure, wait a minute whatever is due, new day included.
        if lastFailed, let lastAttempt, now().timeIntervalSince(lastAttempt) < Self.retryAfter { return }
        if let loadedDay, !calendar.isDate(loadedDay, inSameDayAs: now()) {
            await reload()
        } else if let refreshEvery, let lastAttempt,
                  now().timeIntervalSince(lastAttempt) >= (lastFailed ? Self.retryAfter : refreshEvery) {
            await reload()
        }
    }

    func reload() async {
        guard access == .granted else { return }
        generation += 1
        let mine = generation
        let ranges = wantedRanges()
        let day = calendar.startOfDay(for: now())
        lastAttempt = now()
        let started = Date()
        do {
            var loaded: [CalendarEvent] = []
            var seen = Set<String>()
            for range in ranges {
                // An event spanning both ranges comes back twice; keep one.
                for event in try await source.events(in: range) where seen.insert(event.id).inserted {
                    loaded.append(event)
                }
            }
            guard mine == generation else { return }
            settled = mine
            events = loaded
            loadedRanges = ranges
            loadedDay = day
            lastFailed = false
            Log.calendar.notice("loaded \(self.events.count, privacy: .public) events in \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s")
        } catch {
            guard mine == generation else { return }
            settled = mine
            // Keep what is on screen; the next change, retry or day tries again.
            lastFailed = true
            Log.calendar.error("loading events failed: \(Self.kind(of: error), privacy: .public)")
            if (error as? HAAuthError) == .signedOut { onSignedOut?() }
        }
    }

    /// Also loads `range` (a Calendar page) until called with nil; reloads
    /// only when it isn't loaded yet. `screen` names the caller: a screen
    /// still fading out can't drop the page the one replacing it asked for.
    func browse(_ range: DateInterval?, by screen: UUID? = nil) async {
        if range != nil {
            browser = screen
        } else if screen != browser {
            return
        }
        let wasBrowsing = browsing != nil
        browsing = range
        guard access == .granted else { return }
        guard let range else {
            // Back to the agenda days, so nothing from the page lingers
            // (Glance's next event); this also drops a page load in flight.
            // They are usually loaded already: keep them, with no fetch.
            if wasBrowsing, !keepAgendaDaysOnly() { await reload() }
            return
        }
        if loadedRanges.contains(where: { $0.start <= range.start && $0.end >= range.end }) { return }
        await reload()
    }

    /// Drops the page's events when today's agenda days are loaded and no
    /// load is in flight, and says whether it could.
    private func keepAgendaDaysOnly() -> Bool {
        let agenda = Agenda.range(now: now(), count: Self.dayCount, calendar: calendar)
        guard settled == generation, !lastFailed, let loadedDay, calendar.isDate(loadedDay, inSameDayAs: now()),
              loadedRanges.contains(where: { $0.start <= agenda.start && $0.end >= agenda.end })
        else { return false }
        events = events.filter { event in
            event.start < agenda.end && (event.end > agenda.start || event.start >= agenda.start)
        }
        loadedRanges = [agenda]
        Log.calendar.notice("kept \(self.events.count, privacy: .public) events of the agenda days")
        return true
    }

    /// The agenda days, and the page being browsed: one range when they
    /// touch, otherwise two, so a page far from today loads only itself.
    private func wantedRanges() -> [DateInterval] {
        let agenda = Agenda.range(now: now(), count: Self.dayCount, calendar: calendar)
        guard let browsing else { return [agenda] }
        guard browsing.start <= agenda.end, browsing.end >= agenda.start else { return [agenda, browsing] }
        return [DateInterval(start: min(agenda.start, browsing.start), end: max(agenda.end, browsing.end))]
    }

    /// Forgets what was read, and drops any reload still in flight.
    private func forget() {
        generation += 1
        events = []
        loadedRanges = []
        loadedDay = nil
        lastAttempt = nil
        lastFailed = false
    }

    /// What went wrong, without any calendar data: safe to log.
    static func kind(of error: Error) -> String {
        switch error {
        case HAAuthError.server(let status): "status \(status)"
        case HAAuthError.malformedResponse: "malformed answer"
        case HAAuthError.signedOut: "signed out"
        case let error as URLError: "network \(error.code.rawValue)"
        default: "other"
        }
    }

    /// Lets tests wait for the reload a change notification started.
    func waitForReload() async {
        await pendingReload?.value
    }
}

/// Stops observing when the model goes away.
private final class ObserverToken {
    let center: NotificationCenter
    let token: NSObjectProtocol

    init(center: NotificationCenter, token: NSObjectProtocol) {
        self.center = center
        self.token = token
    }

    deinit {
        center.removeObserver(token)
    }
}
