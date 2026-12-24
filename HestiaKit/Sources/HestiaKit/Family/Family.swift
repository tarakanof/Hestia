import Foundation

/// One person of the household (`CONTEXT.md` › Family member): a name, a
/// colour, a picture, the calendars that are theirs, a to-do list, a layout
/// for their page and the Home Assistant person that says where they are. Set in Settings › Family; kept with the panel
/// settings. Names are personal data: never logged.
public struct FamilyMember: Equatable, Identifiable, Sendable, Codable {
    /// An emoji or one of the SF Symbols Settings offers.
    public enum Picture: Equatable, Hashable, Sendable, Codable {
        case emoji(String)
        case symbol(String)

        public static let `default` = Picture.symbol("person.fill")

        /// The SF Symbols Settings offers (iPadOS 16 has them all).
        public static let symbols = [
            "person.fill", "figure.child", "figure.and.child.holdinghands", "heart.fill",
            "star.fill", "sun.max.fill", "moon.fill", "leaf.fill",
            "pawprint.fill", "bicycle", "music.note", "book.fill",
            "paintpalette.fill", "gamecontroller.fill", "graduationcap.fill", "briefcase.fill",
        ]

        /// What a field for one emoji holds after typing: the last character,
        /// so a new emoji replaces the old one. Nil for blank text.
        public static func typedEmoji(_ text: String) -> String? {
            text.last { !$0.isWhitespace }.map(String.init)
        }

        /// One character of an emoji, or a known symbol; otherwise the default.
        func validated() -> Picture {
            switch self {
            case .emoji(let text):
                guard let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first,
                      !first.isWhitespace
                else { return .default }
                return .emoji(String(first))
            case .symbol(let name):
                return Self.symbols.contains(name) ? self : .default
            }
        }
    }

    /// How their person page is laid out.
    public enum Layout: String, CaseIterable, Sendable, Codable {
        case standard
        /// For a child: larger type, today first, fewer details.
        case bigAndSimple
    }

    public static let maxNameLength = 24

    public var id: UUID
    public var name: String
    /// A `CalendarPalette` index; their calendars take this colour.
    public var color: Int
    public var picture: Picture
    /// Calendar IDs (HA `calendar.*` entities, or the iPad's calendars).
    public var calendars: [String]
    /// An HA `todo.*` entity.
    public var toDoList: String?
    public var layout: Layout
    /// An HA `person.*` entity, for Home's People column.
    public var person: String?

    public init(
        id: UUID = UUID(), name: String, color: Int, picture: Picture,
        calendars: [String] = [], toDoList: String? = nil, layout: Layout = .standard, person: String? = nil
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.picture = picture
        self.calendars = calendars
        self.toDoList = toDoList
        self.layout = layout
        self.person = person
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, color, picture, calendars, toDoList, layout, person
    }

    /// A field this version doesn't have or know (from a later one) gets its
    /// default, so one odd field doesn't lose the member.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        color = (try? values.decodeIfPresent(Int.self, forKey: .color)) ?? 0
        picture = (try? values.decodeIfPresent(Picture.self, forKey: .picture)) ?? .default
        calendars = (try? values.decodeIfPresent([String].self, forKey: .calendars)) ?? []
        toDoList = try? values.decodeIfPresent(String.self, forKey: .toDoList)
        layout = (try? values.decodeIfPresent(Layout.self, forKey: .layout)) ?? .standard
        person = try? values.decodeIfPresent(String.self, forKey: .person)
    }
}

/// The household: its members, in chip order, and the calendars everyone
/// shares (Семья, Дом), which stay visible, dimmed, in a member's filter.
public struct Family: Equatable, Sendable, Codable {
    public var members: [FamilyMember]
    public var sharedCalendars: [String]
    /// School timetables by member ID, so a new name, colour or order never
    /// moves one; `validated()` drops those whose member is gone.
    public private(set) var timetables: [UUID: SchoolTimetable] = [:]

    /// As many chips as fit beside the legend on the Calendar screen.
    public static let maxMembers = 8

    public init(members: [FamilyMember] = [], sharedCalendars: [String] = []) {
        self.members = members
        self.sharedCalendars = sharedCalendars
    }

    public func member(_ id: UUID?) -> FamilyMember? {
        guard let id else { return nil }
        return members.first { $0.id == id }
    }

    /// The first member who has the calendar.
    public func owner(of calendarID: String) -> FamilyMember? {
        members.first { $0.calendars.contains(calendarID) }
    }

    /// Every calendar the household set up: the members' and the shared ones,
    /// each once.
    public var usedCalendars: [String] {
        Self.unique(members.flatMap(\.calendars) + sharedCalendars)
    }

    // MARK: School

    /// Keeps `timetable` for a member, or removes theirs (nil). False, and
    /// nothing changes, when it has a problem or there is no such member.
    @discardableResult
    public mutating func setTimetable(_ timetable: SchoolTimetable?, for member: UUID) -> Bool {
        guard let timetable else {
            timetables[member] = nil
            return true
        }
        guard members.contains(where: { $0.id == member }), let valid = timetable.validated() else { return false }
        timetables[member] = valid
        return true
    }

    /// The member's timetable, unless it is turned off.
    public func activeTimetable(of member: UUID) -> SchoolTimetable? {
        timetables[member].flatMap { $0.isOn ? $0 : nil }
    }

    // MARK: Filter

    /// The calendars `events(_:for:shared:)` shows, so a screen can tell
    /// whether they were all read; nil for all of them.
    public func calendars(for member: UUID?, shared: SharedInPersonalView = .dimmed) -> Set<String>? {
        self.member(member).map { Set($0.calendars + (shared == .hidden ? [] : sharedCalendars)) }
    }

    /// What a screen shows with `member` picked: their calendars, and the
    /// shared ones dimmed or not at all. Everyone's events, unchanged, when no
    /// member (or one no longer there) is chosen.
    public func events(
        _ events: [CalendarEvent], for member: UUID?, shared visibility: SharedInPersonalView = .dimmed
    ) -> [CalendarEvent] {
        guard let member = self.member(member) else { return events }
        let own = Set(member.calendars)
        let shared = visibility == .hidden ? [] : Set(sharedCalendars)
        return events.compactMap { event in
            if own.contains(event.calendarID) { return event }
            guard shared.contains(event.calendarID) else { return nil }
            var dimmed = event
            dimmed.isDimmed = true
            return dimmed
        }
    }

    // MARK: Colours

    /// Palette indexes by calendar: a member's calendars take their colour
    /// (the first member's, when two claim one); the others keep `chosen`.
    public func calendarColors(over chosen: [String: Int]) -> [String: Int] {
        var colors = chosen
        for member in members.reversed() {
            for calendar in member.calendars { colors[calendar] = member.color }
        }
        return colors
    }

    // MARK: Validation

    /// Fit to show: names trimmed and capped (members without one dropped),
    /// colours in the palette, a known picture, a `todo.*` list, a
    /// `person.*` entity, nothing repeated, no more members than there are
    /// chips, and only sound timetables of those members.
    public func validated() -> Family {
        var seen = Set<UUID>()
        var valid: [FamilyMember] = []
        for var member in members where seen.insert(member.id).inserted {
            member.name = String(member.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(FamilyMember.maxNameLength))
            guard !member.name.isEmpty else { continue }
            if !CalendarPalette.swatches.indices.contains(member.color) { member.color = 0 }
            member.picture = member.picture.validated()
            member.calendars = Self.unique(member.calendars)
            if let list = member.toDoList, !(list.hasPrefix("todo.") && list.count > 5) { member.toDoList = nil }
            if let person = member.person, !FamilyMember.isPersonID(person) { member.person = nil }
            valid.append(member)
            if valid.count == Self.maxMembers { break }
        }
        var family = Family(members: valid, sharedCalendars: Self.unique(sharedCalendars))
        for member in valid {
            if let timetable = timetables[member.id] { family.setTimetable(timetable, for: member.id) }
        }
        return family
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private enum CodingKeys: String, CodingKey {
        case members, sharedCalendars, timetables
    }

    /// A timetable that may not decode, so a damaged one loses only itself.
    private struct Lenient: Decodable {
        let timetable: SchoolTimetable?

        init(from decoder: Decoder) throws {
            timetable = try? SchoolTimetable(from: decoder)
        }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        members = try values.decodeIfPresent([FamilyMember].self, forKey: .members) ?? []
        sharedCalendars = (try? values.decodeIfPresent([String].self, forKey: .sharedCalendars)) ?? []
        for (key, saved) in (try? values.decodeIfPresent([String: Lenient].self, forKey: .timetables)) ?? [:] {
            if let id = UUID(uuidString: key) { timetables[id] = saved.timetable }
        }
    }

    /// Timetables are keyed by the ID as text: a dictionary with `UUID` keys
    /// would be saved as a flat array.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(members, forKey: .members)
        try values.encode(sharedCalendars, forKey: .sharedCalendars)
        let keyed = Dictionary(uniqueKeysWithValues: timetables.map { ($0.key.uuidString, $0.value) })
        try values.encode(keyed, forKey: .timetables)
    }
}

/// Whose a calendar is, as Settings asks: one answer per calendar.
public enum CalendarAssignment: Hashable, Sendable {
    /// Shown under Everyone, in nobody's own view.
    case nobody
    case everyone
    case member(UUID)
    /// More than one member has it, as earlier versions let them. Shown until
    /// someone chooses; never a choice.
    case several
}

extension Family {
    /// As in `whose(_:)`, a member's calendar is theirs even when it is also
    /// shared.
    public func assignment(of calendarID: String) -> CalendarAssignment {
        let owners = members.filter { $0.calendars.contains(calendarID) }
        if owners.count > 1 { return .several }
        if let owner = owners.first { return .member(owner.id) }
        return sharedCalendars.contains(calendarID) ? .everyone : .nobody
    }

    /// Gives a calendar to one member, everyone or nobody, and takes it from
    /// whoever had it. Someone not in the family changes nothing.
    public mutating func assign(_ calendarID: String, to assignment: CalendarAssignment) {
        guard assignment != .several, self.assignment(of: calendarID) != assignment else { return }
        if case .member(let id) = assignment, member(id) == nil { return }
        for index in members.indices { members[index].calendars.removeAll { $0 == calendarID } }
        sharedCalendars.removeAll { $0 == calendarID }
        switch assignment {
        case .nobody, .several: break
        case .everyone: sharedCalendars.append(calendarID)
        case .member(let id):
            if let index = members.firstIndex(where: { $0.id == id }) { members[index].calendars.append(calendarID) }
        }
    }
}

/// What a member's own view does with the calendars everyone shares.
public enum SharedInPersonalView: Sendable {
    case dimmed
    /// Left out: a shared calendar can't say who takes part.
    case hidden
}

/// The member whose chip is on: a tap chooses them, a second tap shows
/// everyone again, and the filter ends when Active ends.
public struct FamilyFilter: Equatable, Sendable {
    public private(set) var member: UUID?

    public init(member: UUID? = nil) {
        self.member = member
    }

    public mutating func tap(_ id: UUID) {
        member = member == id ? nil : id
    }

    public mutating func clear() {
        member = nil
    }

    public mutating func displayChanged(to state: DisplayState) {
        if state != .active { member = nil }
    }
}

/// What a member's person page shows: today and the next days from their
/// calendars. The big & simple layout shows fewer days, only their own
/// events, and nothing already over.
public enum PersonAgenda {
    public static func dayCount(for layout: FamilyMember.Layout) -> Int {
        switch layout {
        case .standard: 4
        case .bigAndSimple: 2
        }
    }

    /// The calendars whose events `days` shows.
    public static func calendars(
        of member: FamilyMember, family: Family, shared: SharedInPersonalView = .dimmed
    ) -> Set<String> {
        // Big & simple leaves out the shared ones, and someone no longer in
        // the family has only their own.
        guard member.layout != .bigAndSimple, let shown = family.calendars(for: member.id, shared: shared) else {
            return Set(member.calendars)
        }
        return shown
    }

    /// The days the page shows, from the start of today: load this.
    public static func range(for layout: FamilyMember.Layout, now: Date, calendar: Calendar) -> DateInterval {
        Agenda.range(now: now, count: dayCount(for: layout), calendar: calendar)
    }

    /// With `school`, their lessons are among them.
    public static func days(
        _ events: [CalendarEvent], member: FamilyMember, family: Family,
        shared: SharedInPersonalView = .dimmed, school: Bool = false, now: Date, calendar: Calendar
    ) -> [AgendaDay] {
        var shown = family.events(events, for: member.id, shared: shared)
        // A member no longer in the family still sees their own calendars.
        if family.member(member.id) == nil {
            shown = events.filter { member.calendars.contains($0.calendarID) }
        }
        let count = dayCount(for: member.layout)
        if school {
            shown += (0..<count).flatMap { offset in
                family.lessons(
                    on: calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!,
                    for: member.id, calendar: calendar
                )
            }
        }
        guard member.layout == .bigAndSimple else {
            return Agenda.days(shown, now: now, count: count, calendar: calendar)
        }
        let own = shown.filter { !$0.isDimmed }
        return Agenda.days(own, now: now, count: count, calendar: calendar).map { day in
            var simple = day
            simple.timed.removeAll(where: \.isOver)
            return simple
        }
    }
}

/// Whose an event is, on Home's card and rows.
public enum EventOwner: Equatable, Sendable {
    /// A shared calendar's: the whole family's.
    case everyone
    /// A member's, by their calendar; else the calendar's own name (which may
    /// be empty).
    case named(String)

    /// The name's first letter, upper-cased; nil for everyone and for no name.
    public var initial: String? {
        guard case .named(let name) = self, let first = name.first else { return nil }
        return String(first).uppercased()
    }
}

extension Family {
    /// A member's calendar is theirs, even when it is also shared (as in
    /// `events(_:for:)`); a shared one is everyone's; any other goes by its name.
    /// A lesson is its student's.
    public func whose(_ event: CalendarEvent) -> EventOwner {
        if let student = member(event.school?.student) { return .named(student.name) }
        if let member = owner(of: event.calendarID) { return .named(member.name) }
        if sharedCalendars.contains(event.calendarID) { return .everyone }
        return .named(event.calendarTitle)
    }
}
