import Foundation
import HestiaKit

/// Whether Hestia may read the iPad's calendars.
enum CalendarAccess: Equatable {
    case unknown, granted, denied
}

/// Loads the events Home shows (today and the coming days, with the Calendar's
/// current week and month pages, so opening Calendar waits for nothing) and
/// keeps them current: on calendar changes, when a new day starts, and on a
/// schedule for a source that asks for one (Home Assistant). A Calendar page
/// further away loads with its neighbours, so the next one is ready before
/// it's asked for. Events stay on the iPad; only counts are logged.
@MainActor
final class CalendarModel: ObservableObject {
    @Published private(set) var access: CalendarAccess = .unknown
    @Published private(set) var events: [CalendarEvent] = []
    /// Which calendars `events` came from, for which days and as of when.
    /// Always replaced together with `events`.
    @Published private var ledger = CalendarLedger()
    /// Home Assistant no longer accepts the panel (it refused the refresh
    /// token): the HA link should check itself, so the panel falls back to
    /// the iPad's calendars.
    var onSignedOut: (() -> Void)?

    /// Days of events kept loaded from today, for the screens that look ahead
    /// (Ambient's next event, the time scale) and for a cold start. Frame's
    /// Home list shows one of them (#118).
    static let dayCount = 7
    /// After a failed read, try again this soon.
    static let retryAfter: TimeInterval = 60

    let calendar: Calendar
    private var source: CalendarSource
    private var requestAccess: () async -> Bool
    /// Reload this often; nil when the source reports its own changes.
    private var refreshEvery: TimeInterval?
    private let now: () -> Date
    /// The ranges `events` covers: Home's range, and the pages being browsed
    /// (one range when they touch).
    private var loadedRanges: [DateInterval] = []
    /// The day the last good load was for; a new day reloads. Nil until the
    /// current source has been read once.
    private var loadedDay: Date?
    /// The page the Calendar screen shows with its neighbours, loaded next
    /// to Home's range.
    private var browsing: DateInterval?
    /// The screen that asked for `browsing`.
    private var browser: UUID?
    private var lastAttempt: Date?
    @Published private var lastFailed = false
    private var observer: ObserverToken?
    private var pendingReload: Task<Void, Never>?
    /// Counts reloads started; only the latest one may publish what it read,
    /// so an older fetch that finishes last can't bring back stale events.
    private var generation = 0
    /// The generation whose load last finished; behind `generation` while a
    /// load is in flight.
    private var settled = 0
    /// The generation of the last load that read everything; ahead of
    /// `settled` while it is in flight.
    private var fullLoad = 0
    /// Where Home's events are kept across launches, and whose they are
    /// (the Home Assistant server); nil for a source that isn't kept.
    private var keep: (store: CalendarKeep, owner: String)?
    /// What was kept last, so a read that changes nothing writes nothing
    /// until the kept one is `rewriteAfter` old.
    private var lastKept: (range: DateInterval, events: [CalendarEvent], calendars: [String: Bool], savedAt: Date)?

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
    /// out). Forgets the old source's events, and shows those `keep` holds
    /// for `owner` until the first read; call `start()` next.
    func use(
        source: CalendarSource, requestAccess: @escaping () async -> Bool, refreshEvery: TimeInterval?,
        keep: (store: CalendarKeep, owner: String)? = nil
    ) {
        self.source = source
        self.requestAccess = requestAccess
        self.refreshEvery = refreshEvery
        forget()
        access = .unknown
        self.keep = keep
        lastKept = nil
        restoreKept()
    }

    /// Kept events younger than this are shown at launch.
    static let keptFor: TimeInterval = 7 * 24 * 60 * 60
    /// An unchanged read is kept again once the kept one is this old, so a
    /// calendar HA keeps confirming never ages out.
    static let rewriteAfter: TimeInterval = 60 * 60

    /// Shows the kept events in today's Home range that the kept range
    /// covers. They aren't a read: they show as of when Home Assistant last
    /// confirmed them, no day is called free from them, and paging reads
    /// everything.
    private func restoreKept() {
        guard let keep, let kept = keep.store.load(), kept.owner == keep.owner else { return }
        let age = now().timeIntervalSince(kept.savedAt)
        guard age >= 0, age < Self.keptFor else { return }
        let home = Self.homeRange(now: now(), calendar: calendar)
        guard let shown = home.intersection(with: kept.range) else { return }
        // A calendar that keeps failing is written again with the others:
        // its own events still go once they are too old.
        let oldest = now().addingTimeInterval(-Self.keptFor)
        let calendars = kept.calendars?.clipped(to: [shown]).restored(savedAt: kept.savedAt)
        let expired = calendars?.expired(before: oldest) ?? [:]
        events = kept.events.filter { event in
            event.falls(in: shown) && !(expired[event.calendarID] ?? []).contains { event.falls(in: $0) }
        }
        ledger = calendars?.dropping(before: oldest) ?? Self.unconfirmed(events, in: shown)
        Log.calendar.notice("showing \(self.events.count, privacy: .public) kept events from \(Int(age / 60), privacy: .public) min ago")
    }

    /// For events kept before Hestia kept when they were confirmed: their
    /// calendars, as of an unknown time.
    private static func unconfirmed(_ events: [CalendarEvent], in range: DateInterval) -> CalendarLedger {
        var ledger = CalendarLedger()
        for event in events where !ledger.entries.contains(where: { $0.id == event.calendarID }) {
            ledger.entries.append(.init(
                id: event.calendarID, name: event.calendarTitle, spans: [.init(range: range, readAt: nil)]
            ))
        }
        return ledger
    }

    /// How far `range` on a screen can be trusted to show every plan: from
    /// all calendars, or only those with `ids`. A page not read yet is being
    /// read; one read too long ago, or not again since a failure, says so.
    func coverage(of range: DateInterval, only ids: Set<String>? = nil, family: Family, now: Date) -> ScheduleCoverage {
        if access == .denied { return .off }
        return ledger.coverage(
            of: range, only: ids, family: family,
            progress: lastFailed ? .failed : covers(range) ? .current : .pending,
            now: now, freshFor: refreshEvery.map { $0 * Self.missedRefreshes }
        )
    }

    /// The same for what no member was given: the shared calendars and the
    /// ones nobody chose.
    func householdCoverage(of range: DateInterval, family: Family, now: Date) -> ScheduleCoverage {
        let listed = Set(ledger.entries.map(\.id))
        let ids = listed.union(family.usedCalendars).filter { family.owner(of: $0) == nil }
        return coverage(of: range, only: ids, family: family, now: now)
    }

    /// Events not confirmed for this many refreshes are no longer current,
    /// even when no read has failed (one that hangs, an app held up).
    static let missedRefreshes = 3.0

    /// Keeps Home's part of a full read for the next launch, unless it is
    /// what was kept less than `rewriteAfter` ago. Each calendar keeps the
    /// time it was confirmed, whenever the file is written.
    private func keepHomeRange() {
        guard let keep else { return }
        let home = Self.homeRange(now: now(), calendar: calendar)
        let events = events.filter { $0.falls(in: home) }
        let calendars = ledger.clipped(to: [home])
        // Which were read, and all of it or not, but not when: a new time
        // alone isn't worth a write.
        let read = Dictionary(
            calendars.entries.filter { !$0.spans.isEmpty }.map { ($0.id, $0.spans.contains(where: \.isPartial)) },
            uniquingKeysWith: { $0 || $1 }
        )
        let savedAt = now()
        if let lastKept, lastKept.range == home, lastKept.events == events, lastKept.calendars == read {
            let age = savedAt.timeIntervalSince(lastKept.savedAt)
            // A clock set back rewrites too, so the kept time is never ahead.
            if age >= 0, age < Self.rewriteAfter { return }
        }
        keep.store.save(KeptEvents(owner: keep.owner, savedAt: savedAt, range: home, events: events, calendars: calendars))
        lastKept = (home, events, read, savedAt)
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
        if lastFailed, !isDue(after: Self.retryAfter) { return }
        if let loadedDay, !calendar.isDate(loadedDay, inSameDayAs: now()) {
            await reload()
        } else if let refreshEvery, lastAttempt != nil, isDue(after: lastFailed ? Self.retryAfter : refreshEvery) {
            await reload()
        }
    }

    /// The last full read was started that long ago, or ahead of now: the
    /// clock was set back, and waiting for it to catch up could take hours.
    private func isDue(after wait: TimeInterval) -> Bool {
        guard let lastAttempt else { return true }
        let elapsed = now().timeIntervalSince(lastAttempt)
        return elapsed < 0 || elapsed >= wait
    }

    func reload() async {
        await load(all: true)
    }

    /// Reads the wanted ranges: all of them, or (`all` false, for paging)
    /// only the parts not loaded yet, keeping the events of the rest. Paging
    /// reads everything while the last full read is in flight, after a
    /// failure, and on another day. A calendar that fails while others answer
    /// keeps what it had on screen.
    private func load(all: Bool) async {
        guard access == .granted else { return }
        let ranges = wantedRanges()
        let day = calendar.startOfDay(for: now())
        let all = all || fullLoad > settled || lastFailed || loadedDay != day
        generation += 1
        let mine = generation
        if all {
            fullLoad = mine
            // Only a full read counts toward the source's refresh schedule.
            lastAttempt = now()
        }
        let started = Date()
        do {
            var loaded = CalendarReadout(over: events, ledger: ledger)
            for range in ranges {
                var parts = [range]
                if !all {
                    parts = CalendarLedger.missing(range, from: loadedRanges)
                    for kept in CalendarLedger.missing(range, from: parts) { loaded.keep(kept) }
                }
                for part in parts {
                    let startedAt = now()
                    loaded.add(try await source.read(part), of: part, startedAt: startedAt)
                }
            }
            guard mine == generation else { return }
            settled = mine
            events = loaded.events
            ledger = loaded.ledger
            loadedRanges = ranges
            loadedDay = day
            lastFailed = false
            if all { keepHomeRange() }
            Log.calendar.notice("loaded \(self.events.count, privacy: .public) events in \(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s\(all ? "" : " (paging)", privacy: .public), \(self.confirmedCount, privacy: .public) of \(self.ledger.entries.count, privacy: .public) calendars confirmed")
            // Paged back to what was loaded while a full read was under way
            // for another page: this one is read again.
            if let browsing, !covers(browsing) { await load(all: false) }
        } catch {
            guard mine == generation else { return }
            settled = mine
            if Task.isCancelled, (error as? HAAuthError) != .signedOut {
                // Whoever asked has left (paged on): that says nothing about
                // the calendars. A full read is still wanted, at the next
                // tick; after a failure, when its retry is due.
                if all, !lastFailed { lastAttempt = .distantPast }
                Log.calendar.notice("loading events cut short")
                return
            }
            // Keep what is on screen; the next change, retry or day tries again.
            lastFailed = true
            Log.calendar.error("loading events failed: \(Self.kind(of: error), privacy: .public)")
            if (error as? HAAuthError) == .signedOut { onSignedOut?() }
        }
    }

    /// The calendars read for all that is loaded.
    private var confirmedCount: Int {
        ledger.entries.filter { entry in
            loadedRanges.allSatisfy { range in
                CalendarLedger.missing(range, from: entry.spans.filter(\.isWhole).map(\.range)).isEmpty
            }
        }.count
    }

    /// What Home's load covers: the agenda days, yesterday (a short drag of
    /// Home's time scale away), and the Calendar's current week and month pages
    /// (their whole weeks), one range from the earliest start to the latest end.
    static func homeRange(now: Date, calendar: Calendar) -> DateInterval {
        let ranges = [
            Agenda.range(now: now, count: dayCount, calendar: calendar),
            Agenda.range(now: calendar.date(byAdding: .day, value: -1, to: now)!, count: 1, calendar: calendar),
            CalendarPage.current(.week, now: now, calendar: calendar).range(calendar: calendar),
            CalendarPage.current(.month, now: now, calendar: calendar).range(calendar: calendar),
        ]
        return DateInterval(start: ranges.map(\.start).min()!, end: ranges.map(\.end).max()!)
    }

    /// Also loads `range` (a Calendar page) and `around` it (the page with
    /// its neighbours) until called with nil. Waits only while `range` itself
    /// isn't loaded; its events stay on screen while the neighbours load.
    /// `screen` names the caller: a screen still fading out can't drop the
    /// page the one replacing it asked for.
    func browse(_ range: DateInterval?, around: DateInterval? = nil, by screen: UUID? = nil) async {
        if range != nil {
            browser = screen
        } else if screen != browser {
            return
        }
        let wasBrowsing = browsing != nil
        browsing = range.map { range in
            guard let around else { return range }
            return DateInterval(start: min(range.start, around.start), end: max(range.end, around.end))
        }
        guard access == .granted else { return }
        guard let wanted = browsing else {
            // Back to Home's range, so nothing from the pages lingers
            // (Glance's next event); this also drops a page load in flight.
            // It is usually loaded already: keep it, with no fetch.
            if wasBrowsing, !keepHomeRangeOnly() { await reload() }
            return
        }
        if covers(wanted) {
            // Turned back before the next page's read is in: it isn't wanted
            // any more, and would take the place of this one.
            dropPagingLoad()
            return
        }
        await load(all: false)
    }

    /// Drops a paging load in flight; a full read goes on.
    private func dropPagingLoad() {
        guard generation > settled, fullLoad <= settled else { return }
        generation += 1
        settled = generation
    }

    private func covers(_ range: DateInterval) -> Bool {
        loadedRanges.contains { $0.start <= range.start && $0.end >= range.end }
    }

    /// Drops the pages' events when today's Home range is loaded and no full
    /// read is in flight, and says whether it could. A paging load in flight
    /// is dropped: it was for the pages.
    private func keepHomeRangeOnly() -> Bool {
        let home = Self.homeRange(now: now(), calendar: calendar)
        guard fullLoad <= settled, !lastFailed, let loadedDay, calendar.isDate(loadedDay, inSameDayAs: now()),
              covers(home)
        else { return false }
        generation += 1
        settled = generation
        events = events.filter { $0.falls(in: home) }
        ledger = ledger.clipped(to: [home])
        loadedRanges = [home]
        Log.calendar.notice("back to Home's range: \(self.events.count, privacy: .public) events, no fetch")
        return true
    }

    /// Home's range, and the pages being browsed: one range when they touch,
    /// otherwise two, so a page far from today loads only itself.
    private func wantedRanges() -> [DateInterval] {
        let home = Self.homeRange(now: now(), calendar: calendar)
        guard let browsing else { return [home] }
        guard browsing.start <= home.end, browsing.end >= home.start else { return [home, browsing] }
        return [DateInterval(start: min(home.start, browsing.start), end: max(home.end, browsing.end))]
    }

    /// Forgets what was read, and drops any reload still in flight.
    private func forget() {
        generation += 1
        events = []
        ledger = CalendarLedger()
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
