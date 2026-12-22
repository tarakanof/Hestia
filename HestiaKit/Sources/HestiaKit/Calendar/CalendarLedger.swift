import Foundation

/// One read of a range: the events, and what became of each calendar.
public struct CalendarRead: Equatable, Sendable {
    /// A calendar the source has, and how this read of it went.
    public struct Source: Equatable, Sendable {
        public enum Outcome: Equatable, Sendable {
            /// Its events for the range are all there.
            case read
            /// It answered, but something in the answer couldn't be read and
            /// was dropped: its events show, a gap between them may not be one.
            case partly
            /// It didn't answer. The events from `standIn` are its last good
            /// ones, for the parts of the range they were read for.
            case failed(standIn: [CalendarLedger.Span])
        }

        public var id: String
        public var name: String
        public var outcome: Outcome

        public init(id: String, name: String, outcome: Outcome = .read) {
            self.id = id
            self.name = name
            self.outcome = outcome
        }
    }

    public var events: [CalendarEvent]
    public var calendars: [Source]
    /// False when the source's list of calendars had an entry that couldn't be
    /// read: there may be one more calendar than these.
    public var isListWhole: Bool

    public init(events: [CalendarEvent], calendars: [Source], isListWhole: Bool = true) {
        self.events = events
        self.calendars = calendars
        self.isListWhole = isListWhole
    }
}

/// Which calendars there are, and for which days and when each was last read.
/// It says how old what is on screen is; the events themselves are apart.
public struct CalendarLedger: Equatable, Codable, Sendable {
    /// A range a calendar was read for.
    public struct Span: Equatable, Codable, Sendable {
        public var range: DateInterval
        /// When the source confirmed it; nil when that isn't known.
        public var readAt: Date?
        /// The newest try didn't confirm it: these are earlier events.
        public var isStandIn: Bool
        /// Something in the answer couldn't be read and was dropped: the
        /// events are good, a gap between them may not be one.
        public var isPartial: Bool

        public init(range: DateInterval, readAt: Date?, isStandIn: Bool = false, isPartial: Bool = false) {
            self.range = range
            self.readAt = readAt
            self.isStandIn = isStandIn
            self.isPartial = isPartial
        }

        /// All there was for the range, from the newest try.
        public var isWhole: Bool { !isStandIn && !isPartial }

        /// The part of it in `range`; nil when they only touch, or don't.
        func clipped(to range: DateInterval) -> Span? {
            guard let part = self.range.intersection(with: range), part.duration > 0 else { return nil }
            var clipped = self
            clipped.range = part
            return clipped
        }
    }

    public struct Entry: Equatable, Codable, Sendable {
        public var id: String
        public var name: String
        public var spans: [Span]

        public init(id: String, name: String, spans: [Span]) {
            self.id = id
            self.name = name
            self.spans = spans
        }
    }

    /// In the source's order.
    public var entries: [Entry]
    /// See `CalendarRead.isListWhole`.
    public var isListWhole: Bool

    public init(entries: [Entry] = [], isListWhole: Bool = true) {
        self.entries = entries
        self.isListWhole = isListWhole
    }

    /// Only what it says about `ranges`; calendars with nothing there stay
    /// listed, with nothing read.
    public func clipped(to ranges: [DateInterval]) -> CalendarLedger {
        var clipped = self
        for index in clipped.entries.indices {
            clipped.entries[index].spans = entries[index].spans.flatMap { span in
                ranges.compactMap { span.clipped(to: $0) }
            }
        }
        return clipped
    }

    /// The same, as shown from an earlier launch: nothing in it is a read of
    /// this one. A time after `savedAt` can't be right and counts as unknown.
    public func restored(savedAt: Date) -> CalendarLedger {
        var restored = self
        for index in restored.entries.indices {
            for span in restored.entries[index].spans.indices {
                restored.entries[index].spans[span].isStandIn = true
                if let readAt = restored.entries[index].spans[span].readAt, readAt > savedAt {
                    restored.entries[index].spans[span].readAt = nil
                }
            }
        }
        return restored
    }

    /// The ranges last confirmed before `date`, by calendar.
    public func expired(before date: Date) -> [String: [DateInterval]] {
        Dictionary(entries.map { entry in
            (entry.id, entry.spans.filter { ($0.readAt ?? date) < date }.map(\.range))
        }, uniquingKeysWith: +)
    }

    /// Without those ranges: their calendars stay listed.
    public func dropping(before date: Date) -> CalendarLedger {
        var left = self
        for index in left.entries.indices {
            left.entries[index].spans.removeAll { ($0.readAt ?? date) < date }
        }
        return left
    }

    /// The parts of `range` none of `covers` covers, earliest first.
    public static func missing(_ range: DateInterval, from covers: [DateInterval]) -> [DateInterval] {
        var parts = [range]
        for cover in covers {
            parts = parts.flatMap { part -> [DateInterval] in
                guard cover.start < part.end, cover.end > part.start else { return [part] }
                var left: [DateInterval] = []
                if part.start < cover.start { left.append(DateInterval(start: part.start, end: cover.start)) }
                if cover.end < part.end { left.append(DateInterval(start: cover.end, end: part.end)) }
                return left
            }
        }
        return parts
    }
}

/// Events with the ledger that says how current they are. What the screens
/// have shown so far (`shown`) fills in for a calendar that failed.
public struct CalendarReadout: Equatable, Sendable {
    public private(set) var events: [CalendarEvent] = []
    public private(set) var ledger = CalendarLedger()
    private var seen = Set<String>()
    private let shown: [CalendarEvent]
    private let known: CalendarLedger

    /// Starts empty, over what is on screen now.
    public init(over shown: [CalendarEvent] = [], ledger known: CalendarLedger = CalendarLedger()) {
        self.shown = shown
        self.known = known
    }

    /// Keeps what is on screen for `range`, read or not.
    public mutating func keep(_ range: DateInterval) {
        let kept = known.clipped(to: [range])
        for entry in kept.entries { add(entry.spans, id: entry.id, name: entry.name) }
        ledger.isListWhole = ledger.isListWhole && kept.isListWhole
        add(shown.filter { $0.falls(in: range) })
    }

    /// Takes in a read of `range` that started at `startedAt`.
    public mutating func add(_ read: CalendarRead, of range: DateInterval, startedAt: Date) {
        add(read.events)
        ledger.isListWhole = ledger.isListWhole && read.isListWhole
        for calendar in read.calendars {
            switch calendar.outcome {
            case .read:
                add([.init(range: range, readAt: startedAt)], id: calendar.id, name: calendar.name)
            case .partly:
                add([.init(range: range, readAt: startedAt, isPartial: true)], id: calendar.id, name: calendar.name)
            case .failed(let standIn):
                var spans = standIn.compactMap { $0.clipped(to: range) }
                // What the source has no stand-in for may still be on screen,
                // from an earlier launch say: it stays, as old as it is.
                let gaps = CalendarLedger.missing(range, from: spans.map(\.range))
                let earlier = known.entries.filter { $0.id == calendar.id }.flatMap(\.spans)
                    .flatMap { span in gaps.compactMap { span.clipped(to: $0) } }
                add(shown.filter { event in
                    event.calendarID == calendar.id && earlier.contains { event.falls(in: $0.range) }
                })
                spans += earlier
                for index in spans.indices { spans[index].isStandIn = true }
                add(spans, id: calendar.id, name: calendar.name)
            }
        }
    }

    /// An event spanning two ranges or parts comes back twice; keep one.
    private mutating func add(_ more: [CalendarEvent]) {
        for event in more where seen.insert(event.id).inserted { events.append(event) }
    }

    private mutating func add(_ spans: [CalendarLedger.Span], id: String, name: String) {
        if let index = ledger.entries.firstIndex(where: { $0.id == id }) {
            ledger.entries[index].spans += spans
            ledger.entries[index].name = name
        } else {
            ledger.entries.append(.init(id: id, name: name, spans: spans))
        }
    }
}
