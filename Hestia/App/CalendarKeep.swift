import Foundation
import HestiaKit

/// Home's events as last read from a Home Assistant server, kept so the next
/// launch shows them at once (and while that server can't be reached).
struct KeptEvents: Codable, Equatable {
    /// The server they came from; another server's are never shown.
    var owner: String
    /// When this was written, for how long it is kept. It says nothing about
    /// how current the events are: `calendars` does.
    var savedAt: Date
    /// The range they were read for.
    var range: DateInterval
    var events: [CalendarEvent]
    /// Each calendar, and when it was last confirmed. Nil in a file from
    /// before this was kept (#111).
    var calendars: CalendarLedger?
}

/// Keeps Home's events across launches.
protocol CalendarKeep: AnyObject {
    func load() -> KeptEvents?
    func save(_ kept: KeptEvents)
    func clear()
}

/// Kept events as a JSON file in Application Support: protected until the
/// iPad is first unlocked, and left out of backups, so calendar data never
/// leaves the iPad.
final class FileCalendarKeep: CalendarKeep {
    private let url: URL?

    init(url: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("calendar.json")) {
        self.url = url
    }

    func load() -> KeptEvents? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(KeptEvents.self, from: data)
    }

    func save(_ kept: KeptEvents) {
        guard var url, let data = try? JSONEncoder().encode(kept) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            // An atomic write replaces the file, so mark the new one each time.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            // Not kept: the next launch waits for a read, as before.
            try? FileManager.default.removeItem(at: url)
            Log.calendar.error("events not kept: file")
        }
    }

    func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
