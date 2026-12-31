import Foundation
import Testing
@testable import HestiaKit

private let server = HAServer("http://192.168.1.10:8123")!

private func socket(_ fake: FakeHAServer, token: String = "a1") -> HAWebSocket {
    HAWebSocket(server: server, connector: fake, token: { token })
}

/// Waits until `condition` holds, for what another task does.
func eventually(_ condition: () async -> Bool) async throws {
    for _ in 0..<400 {
        if await condition() { return }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    Issue.record("condition never held")
}

struct JSONValueTests {
    @Test func tellsBooleansFromNumbers() {
        let value = JSONValue(text: #"{"id":1,"ok":true,"level":0.5,"name":"x","none":null,"list":[1,false]}"#)
        #expect(value?["id"] == .number(1))
        #expect(value?["id"]?.int == 1)
        #expect(value?["ok"] == .bool(true))
        #expect(value?["level"]?.double == 0.5)
        #expect(value?["name"]?.string == "x")
        #expect(value?["none"] == .null)
        #expect(value?["list"] == [1, false])
    }

    @Test func writesWholeNumbersAsIntegersWithSortedKeys() {
        let value: JSONValue = ["type": "ping", "id": 3, "level": 0.25]
        #expect(value.text == #"{"id":3,"level":0.25,"type":"ping"}"#)
    }

    @Test func refusesText() {
        #expect(JSONValue(text: "not json {") == nil)
    }
}

struct HAWebSocketTests {
    @Test func connectsToTheWebSocketPathAndAuthenticates() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        try await ws.connect()
        #expect(fake.urls == [URL(string: "ws://192.168.1.10:8123/api/websocket")!])
        #expect(fake.latest?.sentMessages.first == ["type": "auth", "access_token": "a1"])
        #expect(await ws.isConnected)
    }

    @Test func usesSecureWebSocketsForHTTPS() async throws {
        let fake = FakeHAServer()
        let ws = HAWebSocket(server: HAServer("https://ha.example.com")!, connector: fake, token: { "a1" })
        try await ws.connect()
        #expect(fake.urls.first?.absoluteString == "wss://ha.example.com/api/websocket")
    }

    @Test func refusedTokenFailsAndClosesTheConnection() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake, token: "wrong")
        await #expect(throws: HAWebSocketError.authInvalid) { try await ws.connect() }
        #expect(fake.latest?.isClosed == true)
        #expect(await !ws.isConnected)
    }

    @Test func unexpectedGreetingFailsClosed() async throws {
        let fake = FakeHAServer()
        fake.answer = { _, _ in [["type": "something_else"]] }
        await #expect(throws: HAWebSocketError.malformed) { try await socket(fake).connect() }
        #expect(fake.latest?.isClosed == true)
    }

    @Test func connectsOnceForConcurrentCallers() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        async let first: Void = ws.connect()
        async let second: Void = ws.connect()
        _ = try await (first, second)
        #expect(fake.connectionCount == 1)
    }

    @Test func commandAwaitsItsOwnResult() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            if message["type"]?.string == "get_states" {
                return [["id": message["id"] ?? nil, "type": "result", "success": true, "result": [["entity_id": "light.kitchen"]]]]
            }
            return FakeHAServer.standard(message, connection)
        }
        let ws = socket(fake)
        let result = try await ws.command("get_states")
        #expect(result == [["entity_id": "light.kitchen"]])
        let sent = try #require(fake.latest?.sentMessages.last)
        #expect(sent["type"] == "get_states")
        #expect(sent["id"] == 1)
    }

    @Test func idsIncreaseAndFieldsAreSent() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        _ = try await ws.command("call_service", ["domain": "light", "service": "turn_on"])
        _ = try await ws.command("ping")
        let sent = fake.latest?.sentMessages.dropFirst() ?? []
        #expect(sent.map { $0["id"] } == [1, 2])
        #expect(sent.first?["domain"] == "light")
    }

    /// HA refuses a command whose ID is lower than one it already had.
    @Test func concurrentCommandsReachHAInTheOrderOfTheirIDs() async throws {
        let fake = FakeHAServer()
        fake.sendTime = { $0["id"]?.int == 1 ? 0.05 : 0 }
        let ws = socket(fake)
        try await ws.connect()
        async let first = ws.command("one")
        async let second = ws.command("two")
        async let third = ws.command("three")
        _ = try await (first, second, third)
        #expect(fake.latest?.sentMessages.compactMap { $0["id"]?.int } == [1, 2, 3])
    }

    @Test func aDropFailsTheCommandsStillWaitingToBeSent() async throws {
        let fake = FakeHAServer()
        // Whichever goes first holds up the rest.
        fake.sendTime = { $0["id"]?.int == 1 ? 3 : 0 }
        let ws = socket(fake)
        try await ws.connect()
        let commands = ["one", "two", "three"].map { type in Task { try await ws.command(type) } }
        // Nothing outside shows that the other two are queued.
        try await Task.sleep(nanoseconds: 200_000_000)
        fake.latest?.drop()
        for command in commands {
            await #expect(throws: HAWebSocketError.disconnected) { try await command.value }
        }
        #expect(await !ws.isConnected)
    }

    @Test func failedCommandThrowsHAsErrorCode() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            if message["type"]?.string == "nope" {
                return [["id": message["id"] ?? nil, "type": "result", "success": false,
                         "error": ["code": "unknown_command", "message": "Unknown command."]]]
            }
            return FakeHAServer.standard(message, connection)
        }
        await #expect(throws: HAWebSocketError.failed(code: "unknown_command")) {
            try await socket(fake).command("nope")
        }
    }

    @Test(.timeLimit(.minutes(1))) func coalescedMessagesAreEachHandled() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            if message["type"]?.string == "two" {
                let id = message["id"]?.int ?? 0
                connection.pushText(#"[{"id":99,"type":"event","event":{}},{"id":\#(id),"type":"result","success":true,"result":"ok"}]"#)
                return []
            }
            return FakeHAServer.standard(message, connection)
        }
        #expect(try await socket(fake).command("two") == "ok")
    }

    @Test func subscriptionDeliversItsEvents() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        let events = try await ws.subscribe("subscribe_events", ["event_type": "state_changed"])
        let id = try #require(fake.latest?.sentMessages.last?["id"])
        fake.latest?.push(["id": id, "type": "event", "event": ["n": 1]])
        fake.latest?.push(["id": 99, "type": "event", "event": ["n": 99]])
        fake.latest?.push(["id": id, "type": "event", "event": ["n": 2]])
        var received: [JSONValue] = []
        for try await event in events {
            received.append(event)
            if received.count == 2 { break }
        }
        #expect(received == [["n": 1], ["n": 2]])
    }

    @Test func refusedSubscriptionThrows() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            if message["type"]?.string == "subscribe_events" {
                return [["id": message["id"] ?? nil, "type": "result", "success": false,
                         "error": ["code": "unauthorized", "message": "Unauthorized."]]]
            }
            return FakeHAServer.standard(message, connection)
        }
        await #expect(throws: HAWebSocketError.failed(code: "unauthorized")) {
            _ = try await socket(fake).subscribe("subscribe_events")
        }
    }

    @Test func endingASubscriptionUnsubscribes() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        let events = try await ws.subscribe("subscribe_events")
        let id = try #require(fake.latest?.sentMessages.last?["id"])
        let listener = Task { for try await _ in events {} }
        listener.cancel()
        try await eventually {
            fake.latest?.sentMessages.contains { $0["type"] == "unsubscribe_events" && $0["subscription"] == id } ?? false
        }
    }

    @Test func droppedConnectionFailsWaitersAndEndsSubscriptions() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            // Never answers `slow`.
            message["type"]?.string == "slow" ? [] : FakeHAServer.standard(message, connection)
        }
        let ws = socket(fake)
        let events = try await ws.subscribe("subscribe_events")
        let slow = Task { try await ws.command("slow") }
        try await eventually { fake.latest?.sentTypes.contains("slow") ?? false }
        fake.latest?.drop()
        await #expect(throws: HAWebSocketError.disconnected) { try await slow.value }
        await #expect(throws: HAWebSocketError.disconnected) {
            for try await _ in events {}
        }
        #expect(await !ws.isConnected)
    }

    @Test func connectsAgainAfterADrop() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        try await ws.connect()
        fake.latest?.drop()
        try await eventually { await !ws.isConnected }
        _ = try await ws.command("ping")
        #expect(fake.connectionCount == 2)
        // A new connection starts its ids again at 1.
        #expect(fake.latest?.sentMessages.last?["id"] == 1)
    }

    @Test func keepsTheConnectionAliveWithPings() async throws {
        let fake = FakeHAServer()
        let ws = HAWebSocket(server: server, connector: fake, keepAlive: 0.02, token: { "a1" })
        try await ws.connect()
        try await eventually { (fake.latest?.sentTypes.filter { $0 == "ping" }.count ?? 0) >= 2 }
        #expect(await ws.isConnected)
    }

    @Test func aMissingPongClosesTheConnection() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            message["type"]?.string == "ping" ? [] : FakeHAServer.standard(message, connection)
        }
        let ws = HAWebSocket(server: server, connector: fake, keepAlive: 0.02, pingTimeout: 0.05, token: { "a1" })
        let events = try await ws.subscribe("subscribe_events")
        await #expect(throws: HAWebSocketError.disconnected) {
            for try await _ in events {}
        }
        #expect(fake.latest?.isClosed == true)
        #expect(await !ws.isConnected)
    }

    @Test func disconnectClosesTheConnection() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        try await ws.connect()
        await ws.disconnect()
        #expect(fake.latest?.isClosed == true)
        #expect(await !ws.isConnected)
    }

    @Test func messagesOfUnknownShapeAreIgnored() async throws {
        let fake = FakeHAServer()
        let ws = socket(fake)
        try await ws.connect()
        fake.latest?.push(["type": "result"])
        fake.latest?.push(["id": "x", "type": "result", "success": true])
        fake.latest?.push(["id": 50, "type": "something_new"])
        #expect(try await ws.command("ping") == .null)
    }

    @Test func aFrameThatIsNotJSONClosesTheConnection() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            if message["type"]?.string == "get_states" {
                connection.pushText("<html>proxy error</html>")
                return []
            }
            return FakeHAServer.standard(message, connection)
        }
        let ws = socket(fake)
        await #expect(throws: HAWebSocketError.disconnected) { try await ws.command("get_states") }
        #expect(fake.latest?.isClosed == true)
        #expect(await !ws.isConnected)
    }
}

struct HABackoffTests {
    @Test func doublesUpToTheLimitAndStartsOverAfterReset() {
        var backoff = HABackoff(first: 1, limit: 60)
        #expect((0..<8).map { _ in backoff.next() } == [1, 2, 4, 8, 16, 32, 60, 60])
        backoff.reset()
        #expect(backoff.next() == 1)
    }
}
