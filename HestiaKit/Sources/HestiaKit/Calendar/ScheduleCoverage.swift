import Foundation

/// How far some days on a screen can be trusted to show every plan there is:
/// one part per source of plans (a calendar, the school timetable), each
/// saying where it stands. A screen calls a day free only when `isConfirmed`,
/// and otherwise says what `notices` holds.
public struct ScheduleCoverage: Equatable, Sendable {
    public enum Standing: Equatable, Sendable {
        /// Everything it has for the days is on screen.
        case confirmed
        /// Not read yet; the first answer is on its way.
        case checking
        /// On screen as it was then (nil: some earlier time), not confirmed since.
        case old(asOf: Date?)
        /// Not read for some or all of the days, or only in part.
        case missing
    }

    public struct Part: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case calendar
            /// Anything known apart from the calendars, such as the school
            /// timetable, which is there when no calendar is.
            case other
        }

        public var kind: Kind
        /// Whose it is, for the notice; empty when there is no telling.
        public var name: String
        public var standing: Standing

        public init(kind: Kind = .calendar, name: String, standing: Standing) {
            self.kind = kind
            self.name = name
            self.standing = standing
        }
    }

    /// What a screen says when the days aren't confirmed.
    public enum Notice: Equatable, Sendable {
        /// Hestia may not read the calendars.
        case off
        case checking
        /// There is no calendar to read these plans from.
        case noCalendars
        /// No calendar could be read for these days.
        case unavailable
        /// Plans may be missing: whose, without names when there is no telling.
        case missing([String])
        /// Shown as of then (nil: not known when): whose, or no names for all.
        case old([String], asOf: Date?)
    }

    public var parts: [Part]
    /// Calendar access is turned off; other parts may still be there.
    public var isOff: Bool

    public init(parts: [Part], isOff: Bool = false) {
        self.parts = parts
        self.isOff = isOff
    }

    /// Everything there is, for previews and for plans that need no reading.
    public static let confirmed = ScheduleCoverage(parts: [Part(name: "", standing: .confirmed)])
    public static let checking = ScheduleCoverage(parts: [Part(name: "", standing: .checking)])
    public static let off = ScheduleCoverage(parts: [], isOff: true)

    /// With another source of plans for the same days.
    public func joined(with other: ScheduleCoverage) -> ScheduleCoverage {
        ScheduleCoverage(parts: parts + other.parts, isOff: isOff || other.isOff)
    }

    /// Every plan for the days is on screen, so an empty day is a free one.
    public var isConfirmed: Bool {
        !isOff && !parts.isEmpty && parts.allSatisfy { $0.standing == .confirmed }
    }

    public var isChecking: Bool { notices == [.checking] }

    /// What to say, worst first; empty when confirmed.
    public var notices: [Notice] {
        if isOff { return [.off] }
        if parts.isEmpty { return [.noCalendars] }
        let calendars = parts.filter { $0.kind == .calendar }
        var notices: [Notice] = []

        var missing = parts.filter { $0.standing == .missing }
        if !calendars.isEmpty, calendars.allSatisfy({ $0.standing == .missing }) {
            notices.append(.unavailable)
            missing.removeAll { $0.kind == .calendar }
        }
        if !missing.isEmpty { notices.append(.missing(Self.names(missing))) }

        let old = parts.compactMap { part -> (part: Part, asOf: Date?)? in
            guard case .old(let asOf) = part.standing else { return nil }
            return (part, asOf)
        }
        if !old.isEmpty {
            let times = old.compactMap(\.asOf)
            notices.append(.old(
                old.count == calendars.count && old.allSatisfy { $0.part.kind == .calendar } ? [] : Self.names(old.map(\.part)),
                // The oldest, so nothing is said to be newer than it is.
                asOf: times.count == old.count ? times.min() : nil
            ))
        }
        if notices.isEmpty, parts.contains(where: { $0.standing == .checking }) { return [.checking] }
        return notices
    }

    /// Each name once; none when one of them can't be told.
    private static func names(_ parts: [Part]) -> [String] {
        var seen = Set<String>()
        let names = parts.map(\.name)
        return names.contains("") ? [] : names.filter { seen.insert($0).inserted }
    }
}

extension CalendarLedger {
    /// Where the source's reads stand for the range a screen asks about.
    public enum Progress: Equatable, Sendable {
        /// The last read worked, and was for the range.
        case current
        /// The range hasn't been read yet.
        case pending
        /// The last read failed.
        case failed
    }

    /// How the calendars cover `range`: all of them with `ids` nil, otherwise
    /// only those. A calendar the family uses that the source doesn't have is
    /// missing: its owner's plans aren't here. `freshFor` is how long a read
    /// stays good; nil for a source that reports its own changes.
    public func coverage(
        of range: DateInterval, only ids: Set<String>? = nil, family: Family,
        progress: Progress, now: Date, freshFor: TimeInterval?
    ) -> ScheduleCoverage {
        let unread: ScheduleCoverage.Standing = progress == .pending ? .checking : .missing
        var parts = entries.filter { ids?.contains($0.id) ?? true }.map { entry in
            ScheduleCoverage.Part(
                name: family.owner(of: entry.id)?.name ?? entry.name,
                standing: standing(of: entry, in: range, unread: unread, progress: progress, now: now, freshFor: freshFor)
            )
        }
        let listed = Set(entries.map(\.id))
        for id in family.usedCalendars where !listed.contains(id) && ids?.contains(id) ?? true {
            // A shared calendar's name is only known from the source.
            parts.append(.init(name: family.owner(of: id)?.name ?? "", standing: unread))
        }
        if !isListWhole { parts.append(.init(name: "", standing: .missing)) }
        // Nothing listed yet isn't the same as nothing to list.
        if parts.isEmpty, entries.isEmpty, progress != .current { parts.append(.init(name: "", standing: unread)) }
        return ScheduleCoverage(parts: parts)
    }

    private func standing(
        of entry: Entry, in range: DateInterval, unread: ScheduleCoverage.Standing,
        progress: Progress, now: Date, freshFor: TimeInterval?
    ) -> ScheduleCoverage.Standing {
        let spans = entry.spans.filter { $0.clipped(to: range) != nil }
        guard !spans.isEmpty, Self.missing(range, from: spans.map(\.range)).isEmpty else { return unread }
        let times = spans.compactMap(\.readAt)
        let asOf = times.count == spans.count ? times.min() : nil
        guard progress != .failed, !spans.contains(where: \.isStandIn), let asOf else { return .old(asOf: asOf) }
        // Set back or forward, the clock can't vouch for the read either.
        if let freshFor, abs(now.timeIntervalSince(asOf)) >= freshFor { return .old(asOf: asOf) }
        return .confirmed
    }
}
