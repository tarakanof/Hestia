import Foundation
import HestiaKit

/// Whether Hestia may read the iPad's calendars.
enum CalendarAccess: Equatable {
    case unknown, granted, denied
}

/// Loads the events the agenda shows (today and tomorrow) and keeps them
/// current: on calendar changes and when a new day starts. Events stay on the
/// iPad; only counts are logged.
@MainActor
final class CalendarModel: ObservableObject {
    @Published private(set) var access: CalendarAccess = .unknown
    @Published private(set) var events: [CalendarEvent] = []

    /// Days the agenda shows, from today.
    static let dayCount = 2

    let calendar: Calendar
    private let source: CalendarSource
    private let requestAccess: () async -> Bool
    private let now: () -> Date
    private var loadedRange: DateInterval?
    private var observer: ObserverToken?
    private var pendingReload: Task<Void, Never>?
    /// Counts reloads started; only the latest one may publish what it read,
    /// so an older fetch that finishes last can't bring back stale events.
    private var generation = 0

    init(
        source: CalendarSource,
        requestAccess: @escaping () async -> Bool,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { Date() },
        changes: (center: NotificationCenter, name: Notification.Name)? = nil
    ) {
        self.source = source
        self.requestAccess = requestAccess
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

    /// Asks for access (iPadOS prompts only the first time), then loads. Run again
    /// whenever the app comes back, so a change made in Settings takes effect.
    func start() async {
        let granted = await requestAccess()
        access = granted ? .granted : .denied
        Log.calendar.notice("access \(granted ? "granted" : "denied", privacy: .public)")
        if granted {
            await reload()
        } else {
            // Forget what was read, and drop any reload still in flight.
            generation += 1
            events = []
            loadedRange = nil
        }
    }

    /// Reloads when the day has changed since the last load.
    func tick() async {
        guard access == .granted, let loadedRange else { return }
        if !calendar.isDate(loadedRange.start, inSameDayAs: now()) {
            await reload()
        }
    }

    func reload() async {
        guard access == .granted else { return }
        generation += 1
        let mine = generation
        let range = Agenda.range(now: now(), count: Self.dayCount, calendar: calendar)
        do {
            let loaded = try await source.events(in: range)
            guard mine == generation else { return }
            events = loaded
            loadedRange = range
            Log.calendar.notice("loaded \(self.events.count, privacy: .public) events")
        } catch {
            guard mine == generation else { return }
            // Keep what is on screen; the next change or day retries.
            Log.calendar.error("loading events failed")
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
