import Foundation

/// Home Assistant's to-do lists (`todo` entities) over the WebSocket API
/// (https://developers.home-assistant.io/docs/core/entity/todo):
/// `todo/item/list`, `todo/item/subscribe`, and the `todo.update_item` action
/// to tick an item done or open it again. `HAEntityClient` implements it on
/// the socket it shares with the buttons; tests use fakes.
public protocol HAToDoLink: Sendable {
    /// The `todo` entities HA has, by name.
    func toDoLists() async throws -> [HAToDoList]
    /// One list's items, in HA's order.
    func toDoItems(in list: String) async throws -> [HAToDoItem]
    /// One list's items as they change, and the link's condition. Ends the
    /// subscription when the consumer stops iterating.
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed>
    /// Ticks an item done (`.completed`) or opens it again (`.needsAction`).
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws
}

/// A to-do list's items as HA last sent them.
public typealias HAToDoFeed = HAFeed<[HAToDoItem]>

/// A `todo` entity, such as `todo.family`.
public struct HAToDoList: Equatable, Sendable, Identifiable {
    public let entityID: String
    public let name: String
    public var id: String { entityID }

    public init(entityID: String, name: String) {
        self.entityID = entityID
        self.name = name
    }
}

/// One item of a to-do list. Its text is personal: never logged.
public struct HAToDoItem: Equatable, Sendable, Identifiable {
    public enum Status: String, Equatable, Sendable {
        case needsAction = "needs_action"
        case completed
    }

    /// HA's ID for the item, stable while the item lives.
    public let uid: String
    public let summary: String
    public var status: Status
    /// When HA last saw it ticked (Local To-do keeps it, also after an
    /// untick); nil when HA sent none or it didn't read. Today's stars count
    /// from it (#65).
    public var completed: Date?
    public var id: String { uid }

    public init(uid: String, summary: String, status: Status, completed: Date? = nil) {
        self.uid = uid
        self.summary = summary
        self.status = status
        self.completed = completed
    }

    public var isDone: Bool { status == .completed }

    /// `{"items": [{"uid", "summary", "status", …}]}`, the answer of
    /// `todo/item/list` and each `todo/item/subscribe` event. All or nothing:
    /// one bad item drops the whole answer. A `completed` time that doesn't read
    /// is left out, not the item. Other fields (due, description) are ignored.
    static func list(from json: JSONValue) throws -> [HAToDoItem] {
        guard let items = json["items"]?.array else { throw HALinkError.malformed }
        var seen: Set<String> = []
        return try items.map { item in
            guard let uid = item["uid"]?.string, !uid.isEmpty, seen.insert(uid).inserted,
                  let summary = item["summary"]?.string,
                  let status = item["status"]?.string.flatMap(Status.init(rawValue:))
            else { throw HALinkError.malformed }
            return HAToDoItem(uid: uid, summary: summary, status: status, completed: item["completed"]?.string.flatMap(time))
        }
    }

    /// An ISO 8601 date-time with its offset, with or without fractions.
    private static func time(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}

/// Reads `todo/item/subscribe` events: each carries the whole list.
struct HAToDoReader: HAEventReader {
    func read(_ event: JSONValue) throws -> [HAToDoItem] {
        try HAToDoItem.list(from: event)
    }
}

extension HAEntityClient: HAToDoLink {
    public func toDoLists() async throws -> [HAToDoList] {
        try await states()
            .filter { $0.domain == "todo" }
            .map { HAToDoList(entityID: $0.entityID, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func toDoItems(in list: String) async throws -> [HAToDoItem] {
        try HAToDoItem.list(from: await command("todo/item/list", ["entity_id": .string(list)]))
    }

    public func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> {
        start(Subscription<HAToDoReader>("todo/item/subscribe", ["entity_id": .string(list)], connected: .connectedToList))
    }

    public func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {
        try await callService(HAServiceCall(
            domain: "todo", service: "update_item", entityID: list,
            data: ["item": .string(uid), "status": .string(status.rawValue)]
        ))
    }
}
