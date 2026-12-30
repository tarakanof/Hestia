import Foundation

/// Where a family member is, from their Home Assistant `person.*` entity:
/// home, away, or in one of HA's zones (HA's state is then the zone's
/// friendly name). Names and zones are personal data: never logged.
public enum PersonPlace: Equatable, Sendable {
    case home
    case away
    /// The zone's name, as HA sends it.
    case zone(String)
    /// HA hasn't sent the person, doesn't know where they are, or sent
    /// something that isn't a place: the row shows a dash.
    case unknown

    /// Longer zone names are cut; the column truncates them further.
    public static let maxZoneLength = 32

    /// Reads a person's state, failing closed: anything but a `person.*`
    /// entity with a one-line state is unknown.
    public init(_ entity: HAEntityState?) {
        guard let entity, entity.domain == "person" else {
            self = .unknown
            return
        }
        let state = entity.state.trimmingCharacters(in: .whitespaces)
        switch state {
        case "home": self = .home
        case "not_home": self = .away
        case "", "unknown", "unavailable": self = .unknown
        case _ where state.unicodeScalars.contains(where: Self.isControl): self = .unknown
        default: self = .zone(String(state.prefix(Self.maxZoneLength)))
        }
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        // Emoji need the joiner and tags; only what reorders text is refused.
        default: PanelCommand.bidiControls.contains(scalar.value)
        }
    }

    /// HA's `person.*` entities, to choose from in Settings, by name.
    public static func persons(in entities: [HAEntityState]) -> [HAEntityState] {
        entities
            .filter { $0.domain == "person" && HAEntityState.isValidID($0.entityID) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// How many people are where, for the log: no names, no zones.
    public struct Counts: Equatable, Sendable {
        public var home = 0, away = 0, zone = 0, unknown = 0

        public init(home: Int = 0, away: Int = 0, zone: Int = 0, unknown: Int = 0) {
            self.home = home
            self.away = away
            self.zone = zone
            self.unknown = unknown
        }
    }

    public static func counts(_ places: [PersonPlace]) -> Counts {
        var counts = Counts()
        for place in places {
            switch place {
            case .home: counts.home += 1
            case .away: counts.away += 1
            case .zone: counts.zone += 1
            case .unknown: counts.unknown += 1
            }
        }
        return counts
    }
}

/// One row of Home's People column: a member linked to an HA person, and
/// where they are.
public struct PersonRow: Equatable, Identifiable, Sendable {
    public let member: FamilyMember
    public let place: PersonPlace

    public init(member: FamilyMember, place: PersonPlace) {
        self.member = member
        self.place = place
    }

    public var id: UUID { member.id }
}

extension FamilyMember {
    /// Whether `id` can be a member's HA person.
    static func isPersonID(_ id: String) -> Bool {
        id.hasPrefix("person.") && HAEntityState.isValidID(id)
    }
}

extension Family {
    /// The `person.*` entities members are linked to, each once: what the
    /// People column follows.
    public var personIDs: [String] {
        var seen = Set<String>()
        return members.compactMap(\.person).filter { seen.insert($0).inserted }
    }

    /// The People column: the members linked to a person, in family order,
    /// with where HA says they are. A member without a person is left out.
    public func people(_ states: [String: HAEntityState]) -> [PersonRow] {
        members.compactMap { member in
            guard let person = member.person else { return nil }
            return PersonRow(member: member, place: PersonPlace(states[person]))
        }
    }
}
