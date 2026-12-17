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
        )]
    )

    @Test func readsBackWhatItKept() {
        let keep = FileCalendarKeep(url: url)

        keep.save(kept)

        #expect(FileCalendarKeep(url: url).load() == kept)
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
