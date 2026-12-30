import Foundation
import Testing
@testable import HestiaKit

struct PanelCommandTests {
    @Test(arguments: [
        (#"{"message":"wake"}"#, PanelCommand.wake(nil)),
        (#"{"message":"wake","data":{"screen":"calendar"}}"#, .wake(.calendar)),
        (#"{"message":" sleep\n"}"#, .sleep),
        (#"{"message":"night","title":"ignored"}"#, .night),
        (#"{"message":"day","data":null}"#, .day),
        (#"{"message":"brightness","data":{"level":40}}"#, .brightness(0.4)),
        (#"{"message":"brightness","data":{"level":0}}"#, .brightness(0)),
        (#"{"message":"reload","data":{"other":"kept out"}}"#, .reload),
        (#"{"message":"Dinner is ready","title":"Kitchen"}"#, .banner(title: "Kitchen", message: "Dinner is ready")),
        (#"{"message":"Wake","hass_confirm_id":"x"}"#, .banner(title: nil, message: "Wake")),
        // The companion apps' tag: a later message with it replaces the card,
        // clear_notification takes it away (#90).
        (#"{"message":"Bins out","data":{"tag":" bins "}}"#, .banner(title: nil, message: "Bins out", tag: "bins")),
        (#"{"message":"clear_notification","data":{"tag":"bins"}}"#, .clear(tag: "bins")),
    ])
    func readsCommands(json: String, expected: PanelCommand) {
        #expect(PanelCommand(event: JSONValue(text: json)!) == expected)
    }

    @Test(arguments: [
        #"{"title":"no message"}"#,
        #"{"message":42}"#,
        #"{"message":"   "}"#,
        #"{"message":"wake","data":{"screen":"settings"}}"#,
        #"{"message":"wake","data":{"screen":3}}"#,
        #"{"message":"wake","data":"calendar"}"#,
        #"{"message":"brightness"}"#,
        #"{"message":"brightness","data":{"level":101}}"#,
        #"{"message":"brightness","data":{"level":-1}}"#,
        #"{"message":"brightness","data":{"level":"50"}}"#,
        #"{"message":"hello","title":["x"]}"#,
        #"{"message":"hello","data":{"tag":5}}"#,
        #"{"message":"hello","data":{"tag":"  "}}"#,
        #"{"message":"clear_notification"}"#,
        #"{"message":"clear_notification","data":{"tag":["bins"]}}"#,
        "[]",
    ])
    func dropsMalformedOnes(json: String) {
        #expect(PanelCommand(event: JSONValue(text: json)!) == nil)
    }

    /// Fail closed (#90): far past what a notification holds, it is dropped,
    /// not cut; a tag longer than an id is malformed.
    @Test func dropsOversizedMessages() {
        let huge = String(repeating: "a", count: PanelCommand.dropLimit + 1)
        #expect(PanelCommand(event: ["message": .string(huge)]) == nil)
        #expect(PanelCommand(event: ["message": "Hi", "title": .string(String(huge.prefix(PanelCommand.titleDropLimit + 1)))]) == nil)
        #expect(PanelCommand(event: ["message": "Hi", "data": ["tag": .string(String(repeating: "t", count: PanelCommand.tagLimit + 1))]]) == nil)
        #expect(PanelCommand(event: ["message": .string(String(huge.prefix(PanelCommand.dropLimit)))]) != nil)
        // One character of a letter and thousands of accents is still too big.
        let heavy = "e" + String(repeating: "\u{301}", count: PanelCommand.dropLimit)
        #expect(heavy.count == 1)
        #expect(PanelCommand(event: ["message": .string(heavy)]) == nil)
        #expect(PanelCommand(event: ["message": "Hi", "title": .string(heavy)]) == nil)
        #expect(PanelCommand(event: ["message": "Hi", "data": ["tag": .string(heavy)]]) == nil)
    }

    @Test func bannerTextIsPlainAndShort() {
        let long = String(repeating: "a", count: 400)
        guard case .banner(let title, let message, _)? = PanelCommand(
            event: ["message": .string("Line\u{0}one\n\ttwo  " + long), "title": "  T\u{7}itle "]
        ) else {
            Issue.record("not a banner")
            return
        }
        #expect(title == "T itle")
        #expect(message.hasPrefix("Line one two aaa"))
        #expect(message.count == PanelCommand.messageLimit)
        #expect(message.hasSuffix("…"))
    }

    @Test(arguments: [
        ("👨\u{200D}🍳 Dinner", "👨\u{200D}🍳 Dinner"),
        ("👩\u{200D}👩\u{200D}👧 home", "👩\u{200D}👩\u{200D}👧 home"),
        ("🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F} flag", "🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F} flag"),
        ("❤\u{FE0F} you", "❤\u{FE0F} you"),
        ("open \u{202E}txt.exe\u{202C} now", "open txt.exe now"),
        ("a\u{2066}b\u{2069}c", "abc"),
    ])
    func bannerTextKeepsFormatCharactersButNotBidiOverrides(text: String, expected: String) {
        #expect(PanelCommand(event: ["message": .string(text)]) == .banner(title: nil, message: expected))
    }

    @Test func logNameNeverHoldsTheText() {
        #expect(PanelCommand.banner(title: "Secret", message: "Door code 1234").logName == "banner")
        #expect(PanelCommand.clear(tag: "door-1234").logName == "clear")
        #expect(PanelCommand.wake(.weather).logName == "wake weather")
    }
}

/// Events the listener reports, in order.
private final class Events: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [HAPushListener.Event] = []
    func append(_ event: HAPushListener.Event) { lock.withLock { items.append(event) } }
    var all: [HAPushListener.Event] { lock.withLock { items } }
}

private final class Sleeps: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var backoffs: [TimeInterval] = []
    func record(_ seconds: TimeInterval) { lock.withLock { backoffs.append(seconds) } }
    var all: [TimeInterval] { lock.withLock { backoffs } }
}

private let home = HAServer("http://192.168.1.10:8123")!

struct HAPushListenerTests {
    /// Backoff waits are recorded and short.
    private func listener(_ fake: FakeHAServer, sleeps: Sleeps, registration: HARegistration? = HARegistration(server: home, webhookID: "hook1")) -> HAPushListener {
        HAPushListener(
            registration: { registration },
            makeSocket: { HAWebSocket(server: $0, connector: fake, keepAlive: nil, token: { "a1" }) },
            sleep: { seconds in
                sleeps.record(seconds)
                try await Task.sleep(nanoseconds: 1_000_000)
            }
        )
    }

    private func eventually(_ condition: () -> Bool) async throws {
        for _ in 0..<400 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        Issue.record("condition never held")
    }

    @Test func opensTheChannelAndDeliversCommands() async throws {
        let fake = FakeHAServer()
        let events = Events()
        let running = Task { await listener(fake, sleeps: Sleeps()).run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all == [.connected] }
        let subscribe = try #require(fake.latest?.sentMessages.last)
        #expect(subscribe["type"] == "mobile_app/push_notification_channel")
        #expect(subscribe["webhook_id"] == "hook1")
        #expect(subscribe["support_confirm"] == true)

        let id = try #require(subscribe["id"])
        fake.latest?.push(["id": id, "type": "event", "event": ["message": "wake", "data": ["screen": "weather"]]])
        fake.latest?.push(["id": id, "type": "event", "event": ["message": "brightness", "data": ["level": "high"]]])
        fake.latest?.push(["id": id, "type": "event", "event": ["message": "Hello", "title": "Hi"]])
        try await eventually { events.all.count == 4 }
        #expect(events.all == [.connected, .command(.wake(.weather)), .ignored, .command(.banner(title: "Hi", message: "Hello"))])
    }

    @Test func confirmsEachNotification() async throws {
        let fake = FakeHAServer()
        let events = Events()
        let running = Task { await listener(fake, sleeps: Sleeps()).run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all == [.connected] }
        let id = try #require(fake.latest?.sentMessages.last?["id"])
        fake.latest?.push(["id": id, "type": "event", "event": ["message": "sleep", "hass_confirm_id": "c1"]])
        try await eventually {
            fake.latest?.sentMessages.contains {
                $0["type"] == "mobile_app/push_notification_confirm" && $0["confirm_id"] == "c1" && $0["webhook_id"] == "hook1"
            } ?? false
        }
        try await eventually { events.all.last == .command(.sleep) }
    }

    @Test func subscribesAgainAfterTheConnectionDrops() async throws {
        let fake = FakeHAServer()
        let events = Events()
        let sleeps = Sleeps()
        let running = Task { await listener(fake, sleeps: sleeps).run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all == [.connected] }
        fake.latest?.drop()
        try await eventually { events.all == [.connected, .dropped, .connected] }
        #expect(fake.connectionCount == 2)
        #expect(sleeps.all == [1])
    }

    @Test func backsOffWhileHAIsUnreachable() async throws {
        let fake = FakeHAServer()
        fake.refuseConnections(3)
        let events = Events()
        let sleeps = Sleeps()
        let running = Task { await listener(fake, sleeps: sleeps).run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all.last == .connected }
        #expect(events.all == [.dropped, .dropped, .dropped, .connected])
        #expect(sleeps.all == [1, 2, 4])
    }

    @Test func anUnknownWebhookAsksForANewRegistration() async throws {
        let fake = FakeHAServer()
        fake.answer = { message, connection in
            if message["type"] == "mobile_app/push_notification_channel" {
                return [["id": message["id"] ?? nil, "type": "result", "success": false,
                         "error": ["code": "not_found", "message": "Webhook ID not found"]]]
            }
            return FakeHAServer.standard(message, connection)
        }
        let events = Events()
        let running = Task { await listener(fake, sleeps: Sleeps()).run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all.first == .rejected }
    }

    /// HA counts each refused token as a failed login and may ban the
    /// address, so a rejected token is renewed before the next try.
    @Test func aRejectedTokenIsRenewedBeforeTryingAgain() async throws {
        let fake = FakeHAServer()
        fake.token = "a2"
        let current = Locked("a1")
        let rejections = Locked(0)
        let events = Events()
        let listener = HAPushListener(
            registration: { HARegistration(server: home, webhookID: "hook1") },
            makeSocket: { HAWebSocket(server: $0, connector: fake, keepAlive: nil, token: { current.value }) },
            tokenRejected: { _ in
                rejections.value += 1
                current.value = "a2"
            },
            sleep: { _ in try await Task.sleep(nanoseconds: 1_000_000) }
        )
        let running = Task { await listener.run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all.contains(.connected) }
        #expect(rejections.value == 1)
        #expect(fake.connectionCount == 2)
    }

    /// A renewed token refused as well: trying on would get the panel's
    /// address banned.
    @Test func stopsAfterTwoRefusedTokensInARow() async throws {
        let fake = FakeHAServer()
        fake.token = "none of ours"
        let events = Events()
        let sleeps = Sleeps()
        let running = Task { await listener(fake, sleeps: sleeps).run { events.append($0) } }
        defer { running.cancel() }
        try await eventually { events.all.contains(.refused) || sleeps.all.count > 3 }
        #expect(events.all == [.dropped, .refused])
        #expect(fake.connectionCount == 2)
    }

    @Test func aChannelThatOpenedStartsTheCountOfRefusalsAgain() async throws {
        let fake = FakeHAServer()
        let events = Events()
        let running = Task { await listener(fake, sleeps: Sleeps()).run { events.append($0) } }
        defer { running.cancel() }
        for round in 1...2 {
            try await eventually { events.all.filter { $0 == .connected }.count == round }
            // Refused once, then taken again.
            fake.answer = { message, connection in
                guard message["type"] == "auth" else { return FakeHAServer.standard(message, connection) }
                connection.server.answer = FakeHAServer.standard
                return [["type": "auth_invalid"]]
            }
            fake.latest?.drop()
        }
        try await eventually { events.all.filter { $0 == .connected }.count == 3 }
        #expect(!events.all.contains(.refused))
    }

    @Test func waitsWhileThereIsNoRegistration() async throws {
        let fake = FakeHAServer()
        let sleeps = Sleeps()
        let running = Task { await listener(fake, sleeps: sleeps, registration: nil).run { _ in } }
        try await eventually { sleeps.all.count >= 2 }
        running.cancel()
        #expect(fake.connectionCount == 0)
    }

    @Test func stoppingClosesTheSocket() async throws {
        let fake = FakeHAServer()
        let events = Events()
        let running = Task { await listener(fake, sleeps: Sleeps()).run { events.append($0) } }
        try await eventually { events.all == [.connected] }
        running.cancel()
        await running.value
        #expect(fake.latest?.isClosed == true)
        #expect(events.all == [.connected])
    }
}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
