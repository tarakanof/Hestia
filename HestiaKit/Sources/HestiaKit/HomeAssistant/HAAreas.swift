import Foundation

public struct HAArea: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Home Assistant's areas, and which one each entity is in.
public struct HAAreas: Equatable, Sendable {
    /// In the order HA lists them.
    public let all: [HAArea]
    /// Entity ID to area ID; entities without an area are left out.
    public let byEntity: [String: String]

    public init(all: [HAArea], byEntity: [String: String]) {
        self.all = all
        self.byEntity = byEntity
    }

    /// The results of `config/area_registry/list`,
    /// `config/entity_registry/list_for_display` and
    /// `config/device_registry/list`, or `.malformed`. An entity's own area
    /// wins over its device's. A repeated ID is malformed too.
    static func read(areas: JSONValue, entities: JSONValue, devices: JSONValue) throws -> HAAreas {
        guard let areas = areas.array, let entities = entities["entities"]?.array, let devices = devices.array
        else { throw HALinkError.malformed }
        let all = try areas.map { item in
            guard let id = item["area_id"]?.string, let name = item["name"]?.string else { throw HALinkError.malformed }
            return HAArea(id: id, name: name)
        }
        guard Set(all.map(\.id)).count == all.count else { throw HALinkError.malformed }
        var devicesSeen: Set<String> = []
        var byDevice: [String: String] = [:]
        for item in devices {
            guard let id = item["id"]?.string, devicesSeen.insert(id).inserted else { throw HALinkError.malformed }
            byDevice[id] = try optional(item["area_id"])
        }
        var entitiesSeen: Set<String> = []
        var byEntity: [String: String] = [:]
        for item in entities {
            guard let id = item["ei"]?.string, entitiesSeen.insert(id).inserted else { throw HALinkError.malformed }
            let device = try optional(item["di"])
            byEntity[id] = try optional(item["ai"]) ?? device.flatMap { byDevice[$0] }
        }
        return HAAreas(all: all, byEntity: byEntity)
    }

    /// A string, or nil when absent or null.
    private static func optional(_ json: JSONValue?) throws -> String? {
        guard let json, json != .null else { return nil }
        guard let string = json.string else { throw HALinkError.malformed }
        return string
    }
}
