import Foundation
import Testing
@testable import HestiaKit

/// Made-up warnings in the feed's real structure.
private enum Sample {
    static let host = "https://feeds.meteoalarm.org/api/v1/warnings/feeds-serbia/"

    static func url(_ name: String) -> URL { URL(string: host + name)! }

    static func entry(_ name: String, area: String = "RS011", link: String? = nil) -> String {
        """
        <entry>
          <cap:geocode><valueName>EMMA_ID</valueName><value>\(area)</value></cap:geocode>
          <link title="Somewhere" href="https://meteoalarm.org?geocode=EMMA_ID:\(area)" hreflang="en"/>
          <cap:event>Wind yellow</cap:event>
          <cap:message_type>Alert</cap:message_type>
          <cap:status>Actual</cap:status>
          <link type="application/cap+xml" href="\(link ?? host + name)"/>
          <title>Yellow Wind Warning</title>
        </entry>
        """
    }

    static func feed(_ entries: [String]) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
          <link rel="self" type="application/atom+xml" href="https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-serbia"/>
          <title>MeteoAlarm</title>
          \(entries.joined())
        </feed>
        """.utf8)
    }

    static func info(
        _ language: String, _ words: String, area: String = "RS011", level: String = "2; yellow; Moderate", kind: String = "1; wind",
        onset: String? = "2027-01-10T17:00:00+01:00", expires: String? = "2027-01-10T23:59:59+01:00"
    ) -> String {
        """
        <info>
          <language>\(language)</language><category>Met</category><event>\(words) event</event>
          \(onset.map { "<onset>\($0)</onset>" } ?? "")\(expires.map { "<expires>\($0)</expires>" } ?? "")
          <senderName>\(words) sender</senderName><headline>\(words) headline</headline>
          <description>\(words) &lt;60 km/h</description><instruction>\(words) instruction</instruction>
          <parameter><valueName>awareness_level</valueName><value>\(level)</value></parameter>
          <parameter><valueName>awareness_type</valueName><value>\(kind)</value></parameter>
          <area><areaDesc>Somewhere</areaDesc><geocode><valueName>EMMA_ID</valueName><value>\(area)</value></geocode></area>
        </info>
        """
    }

    static func reference(_ id: String) -> String { "office@example.com,\(id),2027-01-08T09:30:00+01:00" }

    static func alert(
        _ id: String = "a1", type: String = "Alert", sent: String? = "2027-01-09T09:30:00+01:00", status: String = "Actual", scope: String = "Public",
        replaces: String? = nil, references: String? = nil, infos: [String] = [info("en-GB", "English"), info("sr", "Ћирилица"), info("sr-Latn", "Latinica")]
    ) -> Data {
        Data("""
        <?xml version="1.0" encoding="utf-8" standalone="yes" ?>
        <alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
          <identifier>\(id)</identifier><sender>office@example.com</sender>\(sent.map { "<sent>\($0)</sent>" } ?? "")
          <status>\(status)</status><msgType>\(type)</msgType><scope>\(scope)</scope>
          \((references ?? replaces.map(reference)).map { "<references>\($0)</references>" } ?? "")
          \(infos.joined())
        </alert>
        """.utf8)
    }
}

/// Answers by address, and remembers what was asked.
private actor Server {
    var answers: [URL: Result<Data, Error>]
    private(set) var asked: [URL] = []

    init(_ answers: [URL: Result<Data, Error>]) { self.answers = answers }

    func set(_ url: URL, _ answer: Result<Data, Error>) { answers[url] = answer }

    func get(_ url: URL, _ limit: Int) throws -> Data {
        asked.append(url)
        let data = try (answers[url] ?? .failure(MeteoAlarmError.server(404))).get()
        if data.count > limit { throw MeteoAlarmError.tooLarge }
        return data
    }

    nonisolated var source: MeteoAlarm { MeteoAlarm { try await self.get($0, $1) } }
}

private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

struct MeteoAlarmTests {
    @Test func readsAWarningInItsLanguages() throws {
        let message = try MeteoAlarm.message(in: Sample.alert(), for: .west)
        let warning = try #require(message.warnings.first)
        #expect(message.warnings.count == 1)
        #expect(warning.level == .yellow && warning.kind == .wind)
        #expect(warning.onset == date("2027-01-10T17:00:00+01:00") && warning.end == date("2027-01-11T00:00:00+01:00"))
        #expect(warning.issued == date("2027-01-09T09:30:00+01:00"))
        #expect(warning.texts.map(\.language) == ["en-GB", "sr", "sr-Latn"])
        #expect(warning.text(inRussian: false)?.description == "English <60 km/h")
        #expect(warning.text(inRussian: true)?.instruction == "Latinica instruction")
        #expect(warning.text(inRussian: true)?.sender == "Latinica sender")
    }

    @Test func onlyTheChosenAreasFilesAreFetchedEachOnce() async throws {
        let feed = Sample.feed([Sample.entry("one"), Sample.entry("one"), Sample.entry("other", area: "RS005")])
        let server = Server([MeteoAlarm.feed: .success(feed), Sample.url("one"): .success(Sample.alert())])
        let first = try await server.source.read(.west)
        #expect(first.messages.count == 1 && first.dropped == 0 && first.missed == 0)
        #expect(await server.asked == [MeteoAlarm.feed, Sample.url("one")])
        // Its file doesn't change: only the feed is read again.
        let second = try await server.source.read(.west, kept: first.messages)
        #expect(second == first)
        #expect(await server.asked.count == 3)
    }

    @Test func nothingAboveGreenIsAReadingToo() async throws {
        let server = Server([MeteoAlarm.feed: .success(Sample.feed([]))])
        #expect(try await server.source.read(.west) == MeteoAlarmReading(messages: [:]))
    }

    @Test(arguments: [
        "", "no markup", "<feed>", "<html><body>Maintenance</body></html>", "<feed><entry/></feed>",
        "<!DOCTYPE feed [<!ENTITY a \"b\">]><feed xmlns=\"http://www.w3.org/2005/Atom\">&a;</feed>",
    ])
    func aFeedThatIsNoFeedIsRefused(text: String) async {
        let server = Server([MeteoAlarm.feed: .success(Data(text.utf8))])
        await #expect(throws: MeteoAlarmError.malformed) { try await server.source.read(.west) }
    }

    @Test func aFeedTooLargeIsRefused() async {
        let server = Server([MeteoAlarm.feed: .success(Data(count: MeteoAlarm.feedLimit + 1))])
        await #expect(throws: MeteoAlarmError.tooLarge) { try await server.source.read(.west) }
    }

    @Test(arguments: [
        "https://example.com/api/v1/warnings/feeds-serbia/one", "http://feeds.meteoalarm.org/api/v1/warnings/feeds-serbia/one",
        "https://feeds.meteoalarm.org.example.com/api/v1/warnings/feeds-serbia/one", "https://feeds.meteoalarm.org/elsewhere/one",
        "https://feeds.meteoalarm.org:8443/api/v1/warnings/feeds-serbia/one", "https://a@feeds.meteoalarm.org/api/v1/warnings/feeds-serbia/one",
        "https://feeds.meteoalarm.org/api/v1/warnings/feeds-serbia/../../one", "file:///etc/hosts", "",
    ])
    func aFileElsewhereIsNeverFetched(link: String) async throws {
        let feed = Sample.feed([Sample.entry("bad", link: link), Sample.entry("one")])
        let server = Server([MeteoAlarm.feed: .success(feed), Sample.url("one"): .success(Sample.alert())])
        let reading = try await server.source.read(.west)
        #expect(reading.messages.count == 1 && reading.dropped == 1)
        #expect(await server.asked == [MeteoAlarm.feed, Sample.url("one")])
    }

    static let bad: [(String, Data)] = [
        ("no markup", Data("oops".utf8)),
        ("cut short", Sample.alert().prefix(600)),
        ("too large", Data(count: MeteoAlarm.fileLimit + 1)),
        ("an exercise", Sample.alert(status: "Exercise")),
        ("no time of issue", Sample.alert(sent: nil)),
        ("unknown type", Sample.alert(type: "Error")),
        ("an update of nothing", Sample.alert(type: "Update")),
        ("a reference without a time", Sample.alert(type: "Cancel", references: "office@example.com,old,yesterday")),
        ("one good reference and a bad one", Sample.alert(type: "Update", references: Sample.reference("old") + " office@example.com,older")),
        ("not for the public", Sample.alert(scope: "Restricted")),
        ("no languages", Sample.alert(infos: [])),
        ("unknown level", Sample.alert(infos: [Sample.info("en", "E", level: "5; violet; Extreme")])),
        ("level and word differ", Sample.alert(infos: [Sample.info("en", "E", level: "2; red; Extreme")])),
        ("unknown kind", Sample.alert(infos: [Sample.info("en", "E", kind: "99; frogs")])),
        ("no start", Sample.alert(infos: [Sample.info("en", "E", onset: nil)])),
        ("no end", Sample.alert(infos: [Sample.info("en", "E", expires: nil)])),
        ("no such time", Sample.alert(infos: [Sample.info("en", "E", onset: "tomorrow")])),
        ("reversed", Sample.alert(infos: [Sample.info("en", "E", expires: "2027-01-10T12:00:00+01:00")])),
        ("another area", Sample.alert(infos: [Sample.info("en", "E", area: "RS005")])),
        ("a novel", Sample.alert(infos: [Sample.info("en", String(repeating: "a", count: 4001))])),
    ]

    @Test(arguments: bad)
    func aBadFileIsDroppedAndTheGoodOnesStay(name: String, data: Data) async throws {
        let feed = Sample.feed([Sample.entry("bad"), Sample.entry("one")])
        let server = Server([
            MeteoAlarm.feed: .success(feed), Sample.url("bad"): .success(data), Sample.url("one"): .success(Sample.alert("good")),
        ])
        let reading = try await server.source.read(.west)
        #expect(reading.messages.values.map(\.id) == ["good"])
        #expect(reading.dropped == 1 && reading.missed == 0)
    }

    @Test func aBadLanguageLeavesTheOthers() throws {
        let data = Sample.alert(infos: [Sample.info("en", "English", level: "?"), Sample.info("sr-Latn", "Latinica")])
        #expect(try MeteoAlarm.message(in: data, for: .west).warnings.first?.texts.map(\.language) == ["sr-Latn"])
    }

    @Test func aFileThatCantBeHadKeepsWhatWasKnown() async throws {
        // The update of `old` is there, but not its file: `old` stays.
        let old = [Sample.url("old"): try MeteoAlarm.message(in: Sample.alert("old"), for: .west)]
        let server = Server([MeteoAlarm.feed: .success(Sample.feed([Sample.entry("new")])), Sample.url("new"): .failure(URLError(.timedOut))])
        let reading = try await server.source.read(.west, kept: old, now: date("2027-01-10T18:00:00+01:00"))
        #expect(reading.missed == 1 && reading.messages == old)

        await server.set(Sample.url("new"), .success(Sample.alert("new", type: "Update", sent: "2027-01-09T12:00:00+01:00", replaces: "old")))
        let next = try await server.source.read(.west, kept: reading.messages)
        #expect(next.missed == 0 && next.messages.values.map(\.id) == ["new"])
    }

    /// One file missed for weeks: what is over, or was replaced, doesn't pile up,
    /// and a cancelled warning never comes back.
    @Test func whileAFileIsMissedOnlyWarningsThatHoldAreKept() async throws {
        let now = date("2027-01-10T18:00:00+01:00")
        func message(_ data: Data) throws -> MeteoAlarmMessage { try MeteoAlarm.message(in: data, for: .west) }
        let over = Sample.info("en", "E", onset: "2027-01-09T10:00:00+01:00", expires: "2027-01-09T20:00:00+01:00")
        var kept = [
            Sample.url("a"): try message(Sample.alert("a")),
            Sample.url("cancel-a"): try message(Sample.alert("cancel-a", type: "Cancel", replaces: "a", infos: [])),
            Sample.url("over"): try message(Sample.alert("over", infos: [over])),
            Sample.url("b"): try message(Sample.alert("b")),
            Sample.url("holds"): try message(Sample.alert("holds")),
        ]
        let green = Sample.info("en", "E", level: "1; green; Minor")
        let server = Server([
            MeteoAlarm.feed: .success(Sample.feed([Sample.entry("green-b"), Sample.entry("missed")])),
            Sample.url("green-b"): .success(Sample.alert("green-b", type: "Update", replaces: "b", infos: [green])),
            Sample.url("missed"): .failure(URLError(.timedOut)),
        ])
        let reading = try await server.source.read(.west, kept: kept, now: now)
        #expect(Set(reading.messages.values.map(\.id)) == ["green-b", "holds"])
        #expect(MeteoAlarm.warnings(in: reading.messages.values).map(\.id) == ["holds 0"])

        for number in 0..<200 { kept[Sample.url("\(number)")] = try message(Sample.alert("\(number)")) }
        #expect(try await server.source.read(.west, kept: kept, now: now).messages.count == MeteoAlarm.mostFiles + 1)
    }

    // MARK: Updates and cancellations

    private func warnings(_ files: [Data]) throws -> [String] {
        MeteoAlarm.warnings(in: try files.map { try MeteoAlarm.message(in: $0, for: .west) }).map(\.id)
    }

    @Test func aLaterMessageTakesTheEarlierOnesPlace() throws {
        let (first, later) = (Sample.alert("a"), "2027-01-09T12:00:00+01:00")
        #expect(try warnings([first, Sample.alert("b")]) == ["a 0", "b 0"])
        #expect(try warnings([first, Sample.alert("b", type: "Update", sent: later, replaces: "a")]) == ["b 0"])
        #expect(try warnings([Sample.alert("b", type: "Cancel", sent: later, replaces: "a", infos: []), first]) == [])
        let green = Sample.info("en", "E", level: "1; green; Minor")
        #expect(try warnings([first, Sample.alert("b", type: "Update", sent: later, replaces: "a", infos: [green])]) == [])
        // Never an earlier one a later one's.
        #expect(try warnings([first, Sample.alert("b", type: "Cancel", sent: "2027-01-01T00:00:00+01:00", replaces: "a", infos: [])]) == ["a 0"])
    }
}

struct WeatherWarningTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Belgrade")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute, second: second))!
    }

    private func warning(_ id: String, _ level: WeatherWarning.Level, _ from: Date, _ to: Date) -> WeatherWarning {
        WeatherWarning(id: id, level: level, kind: .wind, onset: from, expires: to, issued: at(1, 0), texts: [])
    }

    @Test func homeHasItsSignFromThreeHoursBeforeUntilTheEnd() {
        let list = [warning("a", .yellow, at(10, 17), at(10, 23))]
        #expect(list.sign(at: at(10, 13, 59)) == nil)
        #expect(list.sign(at: at(10, 14))?.id == "a")
        #expect(list.sign(at: at(10, 22, 59))?.id == "a")
        #expect(list.sign(at: at(10, 23)) == nil)
    }

    @Test func theWorstComesFirstThenTheSoonest() {
        let list = [
            warning("late", .yellow, at(10, 18), at(10, 23)), warning("soon", .yellow, at(10, 16), at(10, 23)),
            warning("red", .red, at(12, 0), at(12, 12)), warning("over", .red, at(9, 0), at(9, 12)),
        ]
        #expect(list.upcoming(at: at(10, 15)).map(\.id) == ["red", "soon", "late"])
        // The red one is two days away.
        #expect(list.sign(at: at(10, 15))?.id == "soon")
    }

    @Test func aDayHasTheWarningsThatTouchWhatIsLeftOfIt() {
        let list = [warning("night", .yellow, at(10, 0), at(10, 23, 59, 59)), warning("long", .orange, at(10, 17), at(12, 6))]
        func ids(_ day: Int, now: Date) -> [String] { list.on(at(day, 12), now: now, calendar: calendar).map(\.id) }
        #expect(ids(10, now: at(10, 9)) == ["long", "night"])
        // 23:59:59 is that day's end, not the next day's start.
        #expect(ids(11, now: at(10, 9)) == ["long"])
        #expect(ids(12, now: at(10, 9)) == ["long"])
        #expect(ids(12, now: at(12, 7)) == [])
        #expect(ids(13, now: at(10, 9)) == [])
    }

    @Test func theChoiceLetsLevelsThrough() {
        #expect(WeatherWarning.Level.allCases.filter(WarningChoice.all.allows) == [.yellow, .orange, .red])
        #expect(WeatherWarning.Level.allCases.filter(WarningChoice.orangeAndRed.allows) == [.orange, .red])
        #expect(WeatherWarning.Level.allCases.filter(WarningChoice.off.allows) == [])
    }

    @Test func failuresInARowWaitLonger() {
        let policy = WeatherRefresh()
        #expect([0, 1, 2, 3, 9].map { policy.backingOff(after: $0).retry / 60 } == [5, 5, 10, 20, 20])
        #expect([1, 3, 9].map { policy.backingOff(after: $0).firstRetry / 60 } == [1, 4, 20])
    }
}
