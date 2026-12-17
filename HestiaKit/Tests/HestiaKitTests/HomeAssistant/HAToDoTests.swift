import Foundation
import Testing
@testable import HestiaKit

/// The to-do half of `HAEntityClient`: lists, follows and ticks items of
/// Home Assistant's `todo` entities over the same WebSocket as the buttons.
@Suite(.timeLimit(.minutes(1)))
struct HAToDoTests {
    // MARK: Parsing

    @Test func readsItemsInHAsOrder() throws {
        let items = try HAToDoItem.list(from: JSONValue(text: """
            {"items": [
              {"uid": "u1", "summary": "Milk", "status": "needs_action"},
              {"uid": "u2", "summary": "Feed the cat", "status": "completed", "due": "2026-12-14", "description": "x"}
            ]}
            """)!)
        #expect(items == [
            HAToDoItem(uid: "u1", summary: "Milk", status: .needsAction),
            HAToDoItem(uid: "u2", summary: "Feed the cat", status: .completed),
        ])
    }

    /// A chore's schedule line is its description: it is never read, so no
    /// screen can show it.
    @Test(arguments: ["каждый день", "пн ср пт", "раз в неделю", "1 числа"])
    func neverReadsAChoresScheduleLine(_ line: String) throws {
        let json = JSONValue(text: """
            {"items": [{"uid": "u1", "summary": "Feed the cat", "status": "needs_action", "description": "\(line)"}]}
            """)!
        let items = try HAToDoItem.list(from: json)
        #expect(items == [HAToDoItem(uid: "u1", summary: "Feed the cat", status: .needsAction)])
        #expect(!String(describing: items).contains(line))
    }

    /// When an item was ticked: today's stars count from it (#65).
    @Test(arguments: ["2026-12-17T07:59:46.526081+00:00", "2026-12-17T07:59:46+00:00", "2026-12-17T08:59:46+01:00"])
    func readsWhenAnItemWasCompleted(_ time: String) throws {
        let items = try HAToDoItem.list(from: JSONValue(text: """
            {"items": [{"uid": "u1", "summary": "Feed the cat", "status": "completed", "completed": "\(time)"}]}
            """)!)
        let expected = Date(timeIntervalSince1970: 1_797_494_386)
        #expect(abs(try #require(items.first?.completed).timeIntervalSince(expected)) < 1)
    }

    /// A time that doesn't read is no time: the item still shows, without a star today.
    @Test(arguments: [#""garbage""#, "7", "null", #""""#])
    func ignoresACompletedTimeThatDoesntRead(_ value: String) throws {
        let items = try HAToDoItem.list(from: JSONValue(text: """
            {"items": [{"uid": "u1", "summary": "Feed the cat", "status": "completed", "completed": \(value)}]}
            """)!)
        #expect(items == [HAToDoItem(uid: "u1", summary: "Feed the cat", status: .completed)])
    }

    @Test(arguments: [
        #"{"items": {"uid": "u1"}}"#,
        #"{"items": null}"#,
        #"[]"#,
        #"{"items": [{"summary": "Milk", "status": "needs_action"}]}"#,
        #"{"items": [{"uid": "", "summary": "Milk", "status": "needs_action"}]}"#,
        #"{"items": [{"uid": 7, "summary": "Milk", "status": "needs_action"}]}"#,
        #"{"items": [{"uid": "u1", "status": "needs_action"}]}"#,
        #"{"items": [{"uid": "u1", "summary": "Milk", "status": "done"}]}"#,
        #"{"items": [{"uid": "u1", "summary": "Milk"}]}"#,
        #"{"items": [{"uid": "u1", "summary": "A", "status": "completed"}, {"uid": "u1", "summary": "B", "status": "completed"}]}"#,
        #"{"items": ["Milk"]}"#,
    ])
    func dropsAnAnswerWithTheWrongShape(_ text: String) {
        #expect(throws: HALinkError.malformed) { try HAToDoItem.list(from: JSONValue(text: text)!) }
    }

    // MARK: Over the socket

    @Test func listsAListsItems() async throws {
        let ha = FakeHAServer()
        ha.answer = answering("todo/item/list", with: milk)
        let client = makeClient(ha)

        #expect(try await client.toDoItems(in: "todo.family").map(\.summary) == ["Milk"])
        let sent = try #require(ha.latest?.sentMessages.first { $0["type"]?.string == "todo/item/list" })
        #expect(sent["entity_id"] == "todo.family")
        #expect(ha.latest?.isClosed == true)
    }

    @Test func refusesAListWithTheWrongShape() async throws {
        let ha = FakeHAServer()
        ha.answer = answering("todo/item/list", with: ["items": [["uid": "u1"]]])
        await #expect(throws: HALinkError.malformed) { try await makeClient(ha).toDoItems(in: "todo.family") }
    }

    @Test func listsTheToDoListsHAHas() async throws {
        let ha = FakeHAServer()
        ha.answer = answering("get_states", with: [
            ["entity_id": "light.kitchen", "state": "on", "attributes": ["friendly_name": "Kitchen"]],
            ["entity_id": "todo.shopping_list", "state": "2", "attributes": ["friendly_name": "Shopping List"]],
            ["entity_id": "todo.family", "state": "0", "attributes": ["friendly_name": "Family"]],
        ])
        let lists = try await makeClient(ha).toDoLists()
        #expect(lists.map(\.entityID) == ["todo.family", "todo.shopping_list"])
        #expect(lists.map(\.name) == ["Family", "Shopping List"])
    }

    @Test func followsAListAsItChanges() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)
        var feed = await client.subscribeToDo("todo.family").makeAsyncIterator()
        #expect(await feed.next() == .connecting)

        let (connection, id) = await subscription(on: ha)
        let subscribe = connection.sentMessages.first { $0["type"]?.string == "todo/item/subscribe" }
        #expect(subscribe?["entity_id"] == "todo.family")

        connection.push(event(id, milk))
        #expect(await feed.next() == .live([HAToDoItem(uid: "u1", summary: "Milk", status: .needsAction)]))

        connection.push(event(id, ["items": [
            ["uid": "u1", "summary": "Milk", "status": "completed"],
            ["uid": "u2", "summary": "Bread", "status": "needs_action"],
        ]]))
        #expect(await feed.next() == .live([
            HAToDoItem(uid: "u1", summary: "Milk", status: .completed),
            HAToDoItem(uid: "u2", summary: "Bread", status: .needsAction),
        ]))
    }

    @Test func failsClosedOnAMalformedUpdateAndConnectsAgain() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)
        var feed = await client.subscribeToDo("todo.family").makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        let (first, id) = await subscription(on: ha)
        first.push(event(id, milk))
        guard case .live = await feed.next() else { Issue.record("not live"); return }

        first.push(event(id, ["items": [["uid": "u1", "summary": "Milk", "status": "maybe"]]]))
        #expect(await feed.next() == .offline(.malformed))
        #expect(first.isClosed)
        #expect(await feed.next() == .connecting)

        let (second, again) = await subscription(on: ha, after: first)
        second.push(event(again, milk))
        guard case .live = await feed.next() else { Issue.record("not live"); return }
    }

    @Test func aMissingListDoesNotHoldUpOtherCommands() async throws {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            guard message["type"]?.string == "todo/item/subscribe" else { return FakeHAServer.standard(message, connection) }
            return [["id": message["id"] ?? nil, "type": "result", "success": false,
                     "error": ["code": "not_found", "message": "x"]]]
        }
        let gate = Gate()
        let client = makeClient(ha, sleep: { _ in await gate.wait() })
        var feed = await client.subscribeToDo("todo.dasha").makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.failed(code: "not_found")))

        // The connection works, so a tick on another list still goes through.
        try await client.setToDo("u1", in: "todo.family", to: .completed)
        await gate.open()
    }

    @Test func aMissingListAfterAnOutageNoLongerHoldsUpCommands() async throws {
        let ha = FakeHAServer()
        ha.refuseConnections(1)
        ha.answer = { message, connection in
            guard message["type"]?.string == "todo/item/subscribe" else { return FakeHAServer.standard(message, connection) }
            return [["id": message["id"] ?? nil, "type": "result", "success": false,
                     "error": ["code": "not_found", "message": "x"]]]
        }
        let gate = Gate()
        let tries = Counter()
        let client = makeClient(ha, sleep: { _ in
            // The first wait (after the outage) returns; the next holds.
            if await tries.next() > 1 { await gate.wait() }
        })
        var feed = await client.subscribeToDo("todo.dasha").makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.unreachable))
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.failed(code: "not_found")))

        try await client.setToDo("u1", in: "todo.family", to: .completed)
        await gate.open()
    }

    @Test func ticksAndUnticksAnItemByItsUID() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)

        try await client.setToDo("u1", in: "todo.family", to: .completed)
        try await client.setToDo("u1", in: "todo.family", to: .needsAction)

        let calls = ha.all.flatMap(\.sentMessages).filter { $0["type"]?.string == "call_service" }
        #expect(calls.map { $0["service_data"]?["status"] } == ["completed", "needs_action"])
        let last = try #require(calls.last)
        #expect(last["domain"] == "todo")
        #expect(last["service"] == "update_item")
        #expect(last["target"]?["entity_id"] == "todo.family")
        #expect(last["service_data"] == ["item": "u1", "status": "needs_action"])
    }

    @Test func reportsATickHARefuses() async throws {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            guard message["type"]?.string == "call_service" else { return FakeHAServer.standard(message, connection) }
            return [["id": message["id"] ?? nil, "type": "result", "success": false,
                     "error": ["code": "unauthorized", "message": "x"]]]
        }
        await #expect(throws: HALinkError.failed(code: "unauthorized")) {
            try await makeClient(ha).setToDo("u1", in: "todo.family", to: .completed)
        }
    }

    @Test func expiresARefusedTokenAndStopsAfterASecondRefusal() async throws {
        let ha = FakeHAServer()
        ha.token = "nobody"
        let client = makeClient(ha)
        var feed = await client.subscribeToDo("todo.family").makeAsyncIterator()

        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.refused))
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .refused)
        #expect(ha.connectionCount == 2)
    }
}

// MARK: Helpers

private let milk: JSONValue = ["items": [["uid": "u1", "summary": "Milk", "status": "needs_action"]]]

private actor TokenSource {
    private var number = 1
    var token: String { "a\(number)" }
    func expire() { number += 1 }
}

private actor Counter {
    private var count = 0
    func next() -> Int {
        count += 1
        return count
    }
}

/// Holds a reconnect wait until the test is done with the feed.
private actor Gate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}

private func makeClient(
    _ ha: FakeHAServer, sleep: (@Sendable (TimeInterval) async throws -> Void)? = nil
) -> HAEntityClient {
    let tokens = TokenSource()
    return HAEntityClient(
        server: { HAServer("http://192.168.1.10:8123") },
        makeSocket: { server in
            HAWebSocket(server: server, connector: ha, keepAlive: nil) { await tokens.token }
        },
        tokenRejected: { await tokens.expire() },
        commandTimeout: 30,
        sleep: sleep ?? { _ in await Task.yield() }
    )
}

private func answering(_ type: String, with result: JSONValue) -> @Sendable (JSONValue, FakeConnection) -> [JSONValue] {
    { message, connection in
        guard message["type"]?.string == type else { return FakeHAServer.standard(message, connection) }
        return [["id": message["id"] ?? nil, "type": "result", "success": true, "result": result]]
    }
}

/// The latest connection's `todo/item/subscribe` ID, once sent on a
/// connection other than `old`.
private func subscription(on ha: FakeHAServer, after old: FakeConnection? = nil) async -> (FakeConnection, Int) {
    while true {
        if let connection = ha.latest, connection !== old,
           let id = connection.sentMessages.first(where: { $0["type"]?.string == "todo/item/subscribe" })?["id"]?.int {
            return (connection, id)
        }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
}

private func event(_ id: Int, _ body: JSONValue) -> JSONValue {
    ["id": .number(Double(id)), "type": "event", "event": body]
}
