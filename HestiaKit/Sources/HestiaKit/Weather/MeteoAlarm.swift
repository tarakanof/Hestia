import Foundation

public enum MeteoAlarmError: Error, Equatable {
    case malformed, tooLarge
    case server(Int)
}

/// One CAP message about an area. Kept between readings: its file never changes.
public struct MeteoAlarmMessage: Codable, Equatable, Sendable {
    public var id: String
    public var sent: Date
    /// The messages this one takes the place of.
    public var replaces: [String]
    /// Empty for a cancellation, and for one that brings the level down to green.
    public var warnings: [WeatherWarning]

    public init(id: String, sent: Date, replaces: [String] = [], warnings: [WeatherWarning]) {
        (self.id, self.sent, self.replaces, self.warnings) = (id, sent, replaces, warnings)
    }
}

/// What a reading of the feed gave.
public struct MeteoAlarmReading: Equatable, Sendable {
    /// By the address of their file.
    public var messages: [URL: MeteoAlarmMessage]
    /// Entries nothing sensible could be made of; reading again won't help.
    public var dropped: Int
    /// Entries whose file couldn't be had this time.
    public var missed: Int

    public init(messages: [URL: MeteoAlarmMessage], dropped: Int = 0, missed: Int = 0) {
        (self.messages, self.dropped, self.missed) = (messages, dropped, missed)
    }
}

/// Serbia's warnings from MeteoAlarm (#155, ADR 0010): the Atom feed names those
/// above green, each with a CAP 1.2 file. Anything unexpected is left out.
public struct MeteoAlarm: Sendable {
    public static let feed = URL(string: "https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-serbia")!
    private static let files = "/api/v1/warnings/feeds-serbia/"
    /// Each entry takes under 2 KB, a file about 5 KB.
    static let feedLimit = 1_000_000
    static let fileLimit = 128_000
    static let mostFiles = 60

    private let fetch: @Sendable (URL, Int) async throws -> Data

    /// `fetch` gets an address and the most bytes to take.
    public init(fetch: @escaping @Sendable (URL, Int) async throws -> Data) { self.fetch = fetch }

    /// The area's messages now. A file in `kept` isn't fetched again. While some
    /// can't be had, the kept warnings that still hold stay: one of the missing
    /// may be the update of a warning the feed no longer names.
    public func read(_ area: WarningArea, kept: [URL: MeteoAlarmMessage] = [:], now: Date = Date()) async throws -> MeteoAlarmReading {
        let (links, bad) = try Self.links(in: await fetch(Self.feed, Self.feedLimit), for: area)
        var reading = MeteoAlarmReading(messages: [:], dropped: bad + max(links.count - Self.mostFiles, 0))
        for link in links.prefix(Self.mostFiles) {
            try Task.checkCancellation()
            if let message = kept[link] {
                reading.messages[link] = message
                continue
            }
            do {
                reading.messages[link] = try Self.message(in: await fetch(link, Self.fileLimit), for: area)
            } catch let error as MeteoAlarmError {
                switch error {
                case .malformed, .tooLarge, .server(404), .server(410): reading.dropped += 1
                case .server: reading.missed += 1
                }
            } catch {
                try Task.checkCancellation()
                reading.missed += 1
            }
        }
        if reading.missed > 0 { reading.messages.merge(Self.holding(kept, beside: reading.messages, now: now)) { new, _ in new } }
        return reading
    }

    /// Of the kept messages the feed no longer names, those with a warning that
    /// holds. One already replaced goes for good, so what replaced it needn't be
    /// remembered; and never more than a reading takes, the latest first.
    private static func holding(_ kept: [URL: MeteoAlarmMessage], beside listed: [URL: MeteoAlarmMessage], now: Date) -> [URL: MeteoAlarmMessage] {
        let holding = Set(unreplaced(Array(listed.values) + kept.values).map(\.id))
        let left = kept.filter { url, message in
            listed[url] == nil && holding.contains(message.id) && message.warnings.contains { now < $0.end }
        }
        return Dictionary(uniqueKeysWithValues: left.sorted { ($0.value.sent, $0.value.id) > ($1.value.sent, $1.value.id) }.prefix(mostFiles).map { ($0.key, $0.value) })
    }

    /// The warnings that hold: a later message about one takes its place.
    public static func warnings(in messages: some Sequence<MeteoAlarmMessage>) -> [WeatherWarning] {
        unreplaced(messages).sorted { $0.id < $1.id }.flatMap(\.warnings)
    }

    private static func unreplaced(_ messages: some Sequence<MeteoAlarmMessage>) -> [MeteoAlarmMessage] {
        let messages = Dictionary(messages.map { ($0.id, $0) }) { $0.sent >= $1.sent ? $0 : $1 }
        var replaced: Set<String> = []
        for message in messages.values {
            for id in message.replaces where id != message.id {
                if let old = messages[id], old.sent <= message.sent { replaced.insert(id) }
            }
        }
        return messages.values.filter { !replaced.contains($0.id) }
    }

    // MARK: The feed

    /// The area's files, each once, and how many entries were no good.
    static func links(in data: Data, for area: WarningArea) throws -> (links: [URL], bad: Int) {
        let feed = try MarkupNode.parse(data)
        guard feed.name == "feed", feed.namespace == "http://www.w3.org/2005/Atom" else { throw MeteoAlarmError.malformed }
        var (links, bad): ([URL], Int) = ([], 0)
        for entry in feed.all("entry") where names(area, in: entry) {
            let addresses = entry.all("link").filter { $0.attributes["type"] == "application/cap+xml" }.compactMap { $0.attributes["href"] }
            guard let link = addresses.first.flatMap(file) else {
                bad += 1
                continue
            }
            if !links.contains(link) { links.append(link) }
        }
        return (links, bad)
    }

    /// Only a file of this feed, on its own host.
    private static func file(_ address: String) -> URL? {
        guard let parts = URLComponents(string: address), parts.scheme == "https", parts.host == feed.host, parts.port == nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.hasPrefix(files), !parts.path.contains(".."), parts.path.count > files.count
        else { return nil }
        return parts.url
    }

    private static func names(_ area: WarningArea, in node: MarkupNode) -> Bool {
        node.all("geocode").contains { $0.value("valueName") == "EMMA_ID" && $0.value("value") == area.rawValue }
    }

    // MARK: A warning's file

    static func message(in data: Data, for area: WarningArea) throws -> MeteoAlarmMessage {
        let alert = try MarkupNode.parse(data)
        guard alert.name == "alert", alert.namespace == "urn:oasis:names:tc:emergency:cap:1.2",
              alert.value("status") == "Actual", alert.value("scope") == "Public", let type = alert.value("msgType"), ["Alert", "Update", "Cancel"].contains(type),
              let id = alert.value("identifier"), let sent = date(alert.value("sent"))
        else { throw MeteoAlarmError.malformed }
        // "sender,identifier,sent", several with spaces between. A list only half
        // understood may leave a warning that was replaced: refused whole.
        let references = type == "Alert" ? "" : alert.value("references") ?? ""
        let replaces: [String] = try references.split(whereSeparator: \.isWhitespace).map {
            let parts = $0.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 3, !parts[1].isEmpty, date(String(parts[2])) != nil else { throw MeteoAlarmError.malformed }
            return String(parts[1])
        }
        // A cancellation or an update of nothing in particular isn't understood.
        guard type == "Alert" || !replaces.isEmpty else { throw MeteoAlarmError.malformed }
        if type == "Cancel" { return MeteoAlarmMessage(id: id, sent: sent, replaces: replaces, warnings: []) }

        var (warnings, isGreen): ([WeatherWarning], Bool) = ([], false)
        for info in alert.all("info") where info.all("area").contains(where: { names(area, in: $0) }) {
            // A language that can't be read leaves the others.
            switch warning(in: info, id: "\(id) \(warnings.count)", issued: sent) {
            case .green: isGreen = true
            case .warning(let new):
                if let same = warnings.firstIndex(where: { $0.isSame(as: new) }) {
                    warnings[same].texts += new.texts
                } else {
                    warnings.append(new)
                }
            case nil: break
            }
        }
        guard isGreen || !warnings.isEmpty else { throw MeteoAlarmError.malformed }
        return MeteoAlarmMessage(id: id, sent: sent, replaces: replaces, warnings: warnings)
    }

    private enum Info {
        case green
        case warning(WeatherWarning)
    }

    private static func warning(in info: MarkupNode, id: String, issued: Date) -> Info? {
        func parameter(_ name: String) -> [String] {
            let found = info.all("parameter").first { $0.value("valueName") == name }
            return (found?.value("value") ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        // "2; yellow; Moderate": the number and the word must agree.
        let level = parameter("awareness_level")
        if level.count > 1, level[0] == "1", level[1].lowercased() == "green" { return .green }
        let levels: [String: WeatherWarning.Level] = ["2 yellow": .yellow, "3 orange": .orange, "4 red": .red]
        guard level.count > 1, let level = levels["\(level[0]) \(level[1].lowercased())"],
              let kind = parameter("awareness_type").first.flatMap(Int.init).flatMap(WeatherWarning.Kind.init),
              let onset = date(info.value("onset") ?? info.value("effective")), let expires = date(info.value("expires")),
              onset < expires, let sender = info.value("senderName")
        else { return nil }
        let text = WeatherWarning.Text(
            language: info.value("language") ?? "en-US", headline: info.value("headline"), description: info.value("description"),
            instruction: info.value("instruction"), sender: sender
        )
        // Nothing to say, or far more than a warning says.
        let words = [text.headline, text.description, text.instruction, sender].compactMap { $0 }
        guard text.description != nil || text.instruction != nil, words.allSatisfy({ $0.count <= 4000 }) else { return nil }
        return .warning(WeatherWarning(id: id, level: level, kind: kind, onset: onset, expires: expires, issued: issued, texts: [text]))
    }

    /// With its offset, as CAP asks: "2026-12-26T00:00:00+01:00".
    private static func date(_ text: String?) -> Date? { text.flatMap(ISO8601DateFormatter().date) }
}

private extension WeatherWarning {
    /// The same warning in another language.
    func isSame(as other: WeatherWarning) -> Bool {
        level == other.level && kind == other.kind && onset == other.onset && expires == other.expires
    }
}

/// A small XML tree; `XMLDocument` isn't on iPadOS. No document type, so no
/// entities of its own, and the answer's size bounds the rest.
final class MarkupNode {
    let name: String
    let namespace: String?
    let attributes: [String: String]
    private(set) var children: [MarkupNode] = []
    private var text = ""

    private init(name: String, namespace: String?, attributes: [String: String]) {
        (self.name, self.namespace, self.attributes) = (name, namespace, attributes)
    }

    /// By local name: in the Atom feed CAP's elements have their own prefix.
    func all(_ name: String) -> [MarkupNode] { children.filter { $0.name == name } }

    /// The first such child's words; nil when there are none.
    func value(_ name: String) -> String? {
        let text = all(name).first?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    static func parse(_ data: Data) throws -> MarkupNode {
        guard let text = String(data: data, encoding: .utf8), !text.contains("<!DOCTYPE") else { throw MeteoAlarmError.malformed }
        let (parser, builder) = (XMLParser(data: data), Builder())
        parser.shouldProcessNamespaces = true
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else { throw MeteoAlarmError.malformed }
        return root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: MarkupNode?
        private var open: [MarkupNode] = []

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]
        ) {
            guard open.count < 16 else { return parser.abortParsing() }
            let node = MarkupNode(name: name, namespace: namespaceURI, attributes: attributes)
            if let parent = open.last { parent.children.append(node) } else { root = node }
            open.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { open.removeLast() }

        func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.text += string }

        func parser(_ parser: XMLParser, foundCDATA block: Data) { open.last?.text += String(data: block, encoding: .utf8) ?? "" }
    }
}
