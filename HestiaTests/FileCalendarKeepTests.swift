import Foundation
import HestiaKit
import Testing
@testable import Hestia

struct FileCalendarKeepTests {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("FileCalendarKeepTests-\(UUID().uuidString)")
        .appendingPathComponent("calendar.json")

    private let kept = KeptEvents(
        owner: "http://ha.local:8123", savedAt: Date(timeIntervalSince1970: 1_797_000_000),
        range: DateInterval(start: Date(timeIntervalSince1970: 1_796_900_000), duration: 86400 * 35),
        events: [CalendarEvent(
            id: "1", title: "Swimming", start: Date(timeIntervalSince1970: 1_797_010_000),
            end: Date(timeIntervalSince1970: 1_797_013_600), isAllDay: false, calendarID: "calendar.mila",
            calendarTitle: "Mila", color: EventColor(red: 0, green: 0.6, blue: 0.4), location: "Pool"
        )],
        calendars: CalendarLedger(entries: [.init(
            id: "calendar.mila", name: "Mila",
            spans: [.init(range: DateInterval(start: Date(timeIntervalSince1970: 1_796_900_000), duration: 86400 * 35),
                          readAt: Date(timeIntervalSince1970: 1_796_990_000), isStandIn: true)]
        )])
    )

    @Test func readsBackWhatItKept() {
        let keep = FileCalendarKeep(url: url)

        keep.save(kept)

        #expect(FileCalendarKeep(url: url).load() == kept)
    }

    /// A file from before #111 has no times of confirmation.
    @Test func readsAFileFromAnEarlierVersion() throws {
        var old = kept
        old.calendars = nil
        FileCalendarKeep(url: url).save(old)
        #expect(!(try String(contentsOf: url, encoding: .utf8)).contains("\"calendars\""))

        #expect(FileCalendarKeep(url: url).load() == old)
    }

    @Test func readsNothingFromAFileThatIsMalformed() throws {
        FileCalendarKeep(url: url).save(kept)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("\"isStandIn\":true"))
        try text.replacingOccurrences(of: "\"isStandIn\":true", with: "\"isStandIn\":7").write(to: url, atomically: true, encoding: .utf8)

        #expect(FileCalendarKeep(url: url).load() == nil)
    }

    @Test func leavesTheFileOutOfBackups() throws {
        let keep = FileCalendarKeep(url: url)
        keep.save(kept)
        keep.save(kept)

        let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func clearsTheFile() {
        let keep = FileCalendarKeep(url: url)
        keep.save(kept)

        keep.clear()

        #expect(keep.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
