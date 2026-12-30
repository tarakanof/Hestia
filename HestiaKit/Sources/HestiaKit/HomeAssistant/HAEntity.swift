import Foundation

/// One Home Assistant entity as a button shows it: its state and attributes.
public struct HAEntityState: Equatable, Sendable, Identifiable {
    public let entityID: String
    public var state: String
    public var attributes: [String: JSONValue]

    public init(entityID: String, state: String, attributes: [String: JSONValue] = [:]) {
        self.entityID = entityID
        self.state = state
        self.attributes = attributes
    }

    public var id: String { entityID }

    /// `light` for `light.kitchen`.
    public var domain: String {
        String(entityID.prefix { $0 != "." })
    }

    /// The friendly name, or the entity ID when it has none.
    public var name: String {
        if let name = attributes["friendly_name"]?.string?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
            return name
        }
        return entityID
    }

    public var unit: String? { attributes["unit_of_measurement"]?.string }
    public var deviceClass: String? { attributes["device_class"]?.string }

    public var isAvailable: Bool { state != "unavailable" && state != "unknown" }

    static let toggled: Set = ["light", "switch", "fan", "input_boolean"]

    /// Whether the button shows as switched on (or open, or running).
    public var isOn: Bool {
        switch domain {
        case _ where Self.toggled.contains(domain), "script": state == "on"
        case "cover": state == "open" || state == "opening"
        default: false
        }
    }

    /// Whether the card's fill turns warm: switched on, open, running,
    /// detecting, or a climate that isn't off.
    public var showsOn: Bool {
        switch domain {
        case "binary_sensor": state == "on"
        case "climate": isAvailable && state != "off"
        default: isOn
        }
    }

    /// The big number a climate or sensor card shows, or nil when there is none.
    public var reading: HAReading? {
        guard isAvailable else { return nil }
        switch domain {
        case "sensor":
            guard let value = Double(state), value.isFinite else { return nil }
            let fraction = state.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first
            return HAReading(value: value, decimals: min(2, fraction?.count ?? 0), unit: unit)
        case "climate":
            // HA sends no unit with it: a bare degree sign.
            guard let value = attributes["current_temperature"]?.double else { return nil }
            return HAReading(value: value, decimals: 1, unit: "°")
        default:
            return nil
        }
    }

    /// What a tap does, or nil when the button only shows the state.
    public var tapAction: HAServiceCall? {
        // `unknown` is a scene never started, or a switch HA hasn't heard from.
        guard state != "unavailable" else { return nil }
        let service: String
        switch domain {
        case _ where Self.toggled.contains(domain): service = "toggle"
        case "scene", "script": service = "turn_on"
        // Which way an unknown cover would go can't be told.
        case "cover" where state != "unknown": service = isOn ? "close_cover" : "open_cover"
        default: return nil
        }
        return HAServiceCall(domain: domain, service: service, entityID: entityID)
    }

    /// `domain.object_id`, lower-case letters, digits and underscores.
    public static func isValidID(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_") }
        }
    }

    /// The `get_states` result: every entity, or `.malformed`.
    static func list(from json: JSONValue) throws -> [HAEntityState] {
        guard let items = json.array else { throw HALinkError.malformed }
        return try items.map { item in
            guard let id = item["entity_id"]?.string, isValidID(id),
                  let state = item["state"]?.string,
                  let attributes = item["attributes"]?.object
            else { throw HALinkError.malformed }
            return HAEntityState(entityID: id, state: state, attributes: attributes)
        }
    }
}

/// A measured number with how HA wrote it.
public struct HAReading: Equatable, Sendable {
    public let value: Double
    /// Digits after the point, two at most.
    public let decimals: Int
    public let unit: String?

    public init(value: Double, decimals: Int, unit: String?) {
        self.value = value
        self.decimals = decimals
        self.unit = unit
    }
}

/// The entities one `subscribe_entities` follows, kept up to date from its
/// compressed events: `a` adds whole states, `c` changes (`+` sets the state and
/// attributes, `-` removes attributes), `r` removes entities.
public struct HAEntityStates: Equatable, Sendable {
    public private(set) var all: [String: HAEntityState] = [:]

    public init() {}

    /// Applies one event, all or nothing: a malformed event changes nothing.
    public mutating func apply(_ event: JSONValue) throws {
        guard let event = event.object else { throw HALinkError.malformed }
        var next = all
        if let added = event["a"] {
            for (id, compressed) in try Self.entities(added) {
                guard let state = compressed["s"]?.string else { throw HALinkError.malformed }
                next[id] = HAEntityState(entityID: id, state: state, attributes: try Self.attributes(compressed["a"]))
            }
        }
        if let changed = event["c"] {
            for (id, diff) in try Self.entities(changed) {
                var entity = next[id]
                if let plus = diff["+"] {
                    guard plus.object != nil else { throw HALinkError.malformed }
                    if let state = plus["s"] {
                        guard let state = state.string else { throw HALinkError.malformed }
                        entity?.state = state
                    }
                    for (key, value) in try Self.attributes(plus["a"]) { entity?.attributes[key] = value }
                }
                if let minus = diff["-"] {
                    guard minus.object != nil else { throw HALinkError.malformed }
                    if let removed = minus["a"] {
                        guard let keys = removed.array?.compactMap(\.string), keys.count == removed.array?.count
                        else { throw HALinkError.malformed }
                        for key in keys { entity?.attributes[key] = nil }
                    }
                }
                // A change for an entity never added is ignored.
                if let entity { next[id] = entity }
            }
        }
        if let removed = event["r"] {
            guard let ids = removed.array?.compactMap(\.string), ids.count == removed.array?.count,
                  ids.allSatisfy(HAEntityState.isValidID)
            else { throw HALinkError.malformed }
            for id in ids { next[id] = nil }
        }
        all = next
    }

    private static func entities(_ json: JSONValue) throws -> [(String, JSONValue)] {
        guard let object = json.object else { throw HALinkError.malformed }
        return try object.map { id, value in
            guard HAEntityState.isValidID(id), value.object != nil else { throw HALinkError.malformed }
            return (id, value)
        }
    }

    private static func attributes(_ json: JSONValue?) throws -> [String: JSONValue] {
        guard let json else { return [:] }
        guard let object = json.object else { throw HALinkError.malformed }
        return object
    }
}

/// The entities chosen for the Home Assistant screen, in order: up to 12,
/// entity IDs only.
public struct HAButtonList: Equatable, Sendable {
    public static let limit = 12

    public private(set) var ids: [String] = []

    /// Keeps the well-formed IDs, each once, up to the limit.
    public init(ids: [String] = []) {
        for id in ids { add(id) }
    }

    public var isFull: Bool { ids.count >= Self.limit }

    @discardableResult
    public mutating func add(_ id: String) -> Bool {
        guard !isFull, HAEntityState.isValidID(id), !ids.contains(id) else { return false }
        ids.append(id)
        return true
    }

    public mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
    }

    public mutating func remove(at offsets: IndexSet) {
        ids = ids.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    /// Moves the rows at `offsets` to before the row at `destination`, as a
    /// SwiftUI list reorders.
    public mutating func move(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.filter { $0 < ids.count }.map { ids[$0] }
        var rest = ids.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let index = destination - offsets.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: max(0, min(index, rest.count)))
        ids = rest
    }

    /// The entities whose name or ID contains `query`, sorted by name.
    public static func search(_ entities: [HAEntityState], for query: String) -> [HAEntityState] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let found = query.isEmpty ? entities : entities.filter {
            $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || $0.entityID.range(of: query, options: .caseInsensitive) != nil
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Turns a subscription's events into the updates its feed shows. One reader
/// lives as long as one connection's subscription.
protocol HAEventReader {
    associatedtype Value: Equatable & Sendable
    init()
    /// The update after this event; throws when the event is malformed.
    mutating func read(_ event: JSONValue) throws -> Value
}

extension HAEntityStates: HAEventReader {
    mutating func read(_ event: JSONValue) throws -> [String: HAEntityState] {
        try apply(event)
        return all
    }
}
