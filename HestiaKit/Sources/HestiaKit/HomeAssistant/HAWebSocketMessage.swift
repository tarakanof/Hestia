import Foundation

/// Why the WebSocket link to Home Assistant can't do what was asked.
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

/// One message from Home Assistant's WebSocket API
/// (https://developers.home-assistant.io/docs/api/websocket).
enum HAInbound: Equatable {
    case authRequired
    case authOK
    case authInvalid
    case result(id: Int, Outcome)
    case event(id: Int, HAJSON)
    case pong(id: Int)
    /// A type this client doesn't use.
    case other

    enum Outcome: Equatable {
        case success(HAJSON)
        case failure(code: String)
    }

    /// Reads a message; throws `.malformed` unless it has the documented shape.
    init(_ text: String) throws {
        let json = try HAJSON.parse(text)
        guard let type = json["type"]?.string else { throw HALinkError.malformed }
        switch type {
        case "auth_required": self = .authRequired
        case "auth_ok": self = .authOK
        case "auth_invalid": self = .authInvalid
        case "result":
            let id = try Self.id(json)
            switch json["success"] {
            case .bool(true):
                self = .result(id: id, .success(json["result"] ?? .null))
            case .bool(false):
                guard let code = json["error"]?["code"]?.string else { throw HALinkError.malformed }
                self = .result(id: id, .failure(code: code))
            default:
                throw HALinkError.malformed
            }
        case "event":
            guard let event = json["event"] else { throw HALinkError.malformed }
            self = .event(id: try Self.id(json), event)
        case "pong":
            self = .pong(id: try Self.id(json))
        default:
            self = .other
        }
    }

    private static func id(_ json: HAJSON) throws -> Int {
        guard let id = json["id"]?.integer else { throw HALinkError.malformed }
        return id
    }
}

/// A service call on one entity, such as `light.toggle` on `light.kitchen`.
public struct HAServiceCall: Equatable, Sendable {
    public let domain: String
    public let service: String
    public let entityID: String

    public init(domain: String, service: String, entityID: String) {
        self.domain = domain
        self.service = service
        self.entityID = entityID
    }
}

/// The messages Hestia sends.
enum HAOutbound {
    /// `ws://` for an `http://` server, `wss://` for `https://`.
    static func url(for server: HAServer) -> URL {
        var parts = URLComponents(url: server.url, resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        parts.path = "/api/websocket"
        return parts.url!
    }

    static func auth(token: String) -> String {
        encode(["type": "auth", "access_token": token])
    }

    static func getStates(id: Int) -> String {
        encode(["id": id, "type": "get_states"])
    }

    static func subscribeEntities(id: Int, _ entityIDs: [String]) -> String {
        encode(["id": id, "type": "subscribe_entities", "entity_ids": entityIDs])
    }

    static func unsubscribe(id: Int, subscription: Int) -> String {
        encode(["id": id, "type": "unsubscribe_events", "subscription": subscription])
    }

    static func callService(id: Int, _ call: HAServiceCall) -> String {
        encode([
            "id": id, "type": "call_service", "domain": call.domain, "service": call.service,
            "target": ["entity_id": call.entityID],
        ])
    }

    static func ping(id: Int) -> String {
        encode(["id": id, "type": "ping"])
    }

    private static func encode(_ message: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}
