import Foundation

/// What the Home Assistant screen needs from HA: the list of entities, a live
/// feed of the chosen ones, and service calls. `HAEntityClient` implements it
/// over the shared `HAWebSocket`; tests and simulator checks use fakes.
public protocol HAEntityLink: Sendable {
    /// Every entity HA has (`get_states`).
    func states() async throws -> [HAEntityState]
    /// HA's areas and the entities in them.
    func areas() async throws -> HAAreas
    /// The chosen entities' states as they change, and the link's condition.
    /// Ends the subscription when the consumer stops iterating.
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed>
    func callService(_ call: HAServiceCall) async throws
}

/// One update of a subscription: the buttons' entities (`HAEntityFeed`) or a
/// to-do list's items (`HAToDoFeed`).
public enum HAFeed<Value: Equatable & Sendable>: Equatable, Sendable {
    /// Connecting, or waiting for the first update.
    case connecting
    /// What HA sent last.
    case live(Value)
    /// The link is down, or HA refused the subscription; it tries again by itself.
    case offline(HALinkError)
    /// HA refused a renewed access token too: the feed stopped, so the panel
    /// doesn't count up failed logins. Subscribe again to retry.
    case refused
    /// Not signed in; subscribe again after signing in.
    case signedOut
}

/// The subscribed entities HA knows, by entity ID.
public typealias HAEntityFeed = HAFeed<[String: HAEntityState]>

/// Why the link to Home Assistant can't do what was asked.
public enum HALinkError: Error, Equatable, Sendable {
    /// The panel isn't signed in to Home Assistant.
    case signedOut
    /// The link is down and trying again.
    case offline
    /// The connection was lost, or never made.
    case unreachable
    /// Home Assistant didn't accept the access token.
    case refused
    /// A message didn't have the shape the API documents.
    case malformed
    /// No answer in time.
    case timeout
    /// Home Assistant answered with an error code, such as `not_found`.
    case failed(code: String)
}

/// A service call on one entity, such as `light.toggle` on `light.kitchen`.
public struct HAServiceCall: Equatable, Sendable {
    public let domain: String
    public let service: String
    public let entityID: String
    /// The service's own fields (`service_data`), such as a to-do item's status.
    public let data: [String: JSONValue]

    public init(domain: String, service: String, entityID: String, data: [String: JSONValue] = [:]) {
        self.domain = domain
        self.service = service
        self.entityID = entityID
        self.data = data
    }

    /// The `call_service` command's fields.
    var fields: [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "domain": .string(domain), "service": .string(service), "target": ["entity_id": .string(entityID)],
        ]
        if !data.isEmpty { fields["service_data"] = .object(data) }
        return fields
    }
}
