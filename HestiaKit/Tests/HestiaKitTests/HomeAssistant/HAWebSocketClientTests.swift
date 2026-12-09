import Foundation
import Testing
@testable import HestiaKit

/// A first-in, first-out queue whose `take` waits for the next item.
private actor Mailbox<Item: Sendable> {
    private var items: [Item] = []
    private var takers: [CheckedContinuation<Item, Never>] = []

    func put(_ item: Item) {
        if takers.isEmpty { items.append(item) } else { takers.removeFirst().resume(returning: item) }
    }

    func take() async -> Item {
        if !items.isEmpty { return items.removeFirst() }
        return await withCheckedContinuation { takers.append($0) }
    }
}

/// One fake socket: the test plays Home Assistant on the other end.
private final class FakeSocket: HAWebSocketConnection, @unchecked Sendable {
    struct Closed: Error {}
    let url: URL
    private let toClient = Mailbox<String?>()
    private let fromClient = Mailbox<String>()
    private let lock = NSLock()
    private var isClosed = false

    init(url: URL) { self.url = url }

    var closed: Bool { lock.withLock { isClosed } }

    // Client side.
    func send(_ text: String) async throws {
        if closed { throw Closed() }
        await fromClient.put(text)
    }

    func receive() async throws -> String {
        guard let text = await toClient.take() else { throw Closed() }
        return text
    }

    func close() {
        lock.withLock { isClosed = true }
        Task { await toClient.put(nil) }
    }

    // Server side.
    func serve(_ text: String) async { await toClient.put(text) }
    func drop() async { await toClient.put(nil) }
    func sent() async -> String { await fromClient.take() }

    /// The next message the client sent, as JSON.
    func sentJSON() async throws -> [String: Any] {
        let text = await sent()
        return try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    /// Plays the auth phase and checks the token the client sent.
    func accept(token: String) async throws {
        await serve(#"{"type":"auth_required","ha_version":"2026.12.0"}"#)
        let auth = try await sentJSON()
        #expect(auth["type"] as? String == "auth")
        #expect(auth["access_token"] as? String == token)
        await serve(#"{"type":"auth_ok","ha_version":"2026.12.0"}"#)
    }
}

private final class FakeConnector: HAWebSocketConnector, @unchecked Sendable {
    private let sockets = Mailbox<FakeSocket>()
    private let lock = NSLock()
    private var made = 0

    var count: Int { lock.withLock { made } }

    func connect(to url: URL) -> HAWebSocketConnection {
        let socket = FakeSocket(url: url)
        lock.withLock { made += 1 }
        Task { await sockets.put(socket) }
        return socket
    }

    func next() async -> FakeSocket { await sockets.take() }
}

private actor FakeAccess: HATokenProvider {
    var server: HAServer? = HAServer("http://192.168.1.10:8123")
    var token = "t1"
    private(set) var renewals = 0

    func accessToken() async throws -> String {
        guard server != nil else { throw HAAuthError.signedOut }
        return token
    }

    func renewAccessToken() async throws -> String {
        guard server != nil else { throw HAAuthError.signedOut }
        renewals += 1
        token = "t\(renewals + 1)"
        return token
    }

    func signOut() { server = nil }
}

/// Records each wait and returns at once.
private final class Waits: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: [TimeInterval] = []
    var all: [TimeInterval] { lock.withLock { seconds } }

    func sleep(_ interval: TimeInterval) async throws {
        lock.withLock { seconds.append(interval) }
        try Task.checkCancellation()
        await Task.yield()
    }
}

private func makeClient(
    _ access: FakeAccess, _ connector: FakeConnector, _ waits: Waits = Waits(),
    pingInterval: TimeInterval? = nil, sleep: (@Sendable (TimeInterval) async throws -> Void)? = nil
) -> HAWebSocketClient {
    HAWebSocketClient(
        access: access, connector: connector,
        options: .init(pingInterval: pingInterval, commandTimeout: 30),
        sleep: sleep ?? { try await waits.sleep($0) }
    )
}

private let kitchenOn = #"{"a":{"light.kitchen":{"s":"on","a":{"friendly_name":"Kitchen"},"c":"01H","lc":1.0}}}"#

@Suite(.timeLimit(.minutes(1)))
struct HAWebSocketClientTests {
    @Test func signsInWithTheAccessTokenAndFollowsTheChosenEntities() async throws {
        let access = FakeAccess()
        let connector = FakeConnector()
        let client = makeClient(access, connector)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)

        let socket = await connector.next()
        #expect(socket.url.absoluteString == "ws://192.168.1.10:8123/api/websocket")
        try await socket.accept(token: "t1")
        let subscribe = try await socket.sentJSON()
        #expect(subscribe["type"] as? String == "subscribe_entities")
        #expect(subscribe["entity_ids"] as? [String] == ["light.kitchen"])
        let id = try #require(subscribe["id"] as? Int)
        await socket.serve(#"{"id":\#(id),"type":"result","success":true,"result":null}"#)

        await socket.serve(#"{"id":\#(id),"type":"event","event":\#(kitchenOn)}"#)
        guard case .live(let first) = await feed.next() else { Issue.record("not live"); return }
        #expect(first["light.kitchen"]?.state == "on")

        await socket.serve(#"{"id":\#(id),"type":"event","event":{"c":{"light.kitchen":{"+":{"s":"off"}}}}}"#)
        guard case .live(let second) = await feed.next() else { Issue.record("not live"); return }
        #expect(second["light.kitchen"]?.state == "off")
        #expect(second["light.kitchen"]?.name == "Kitchen")
    }

    @Test func callsServicesAndReportsTheErrorCodeHAAnswers() async throws {
        let connector = FakeConnector()
        let client = makeClient(FakeAccess(), connector)
        let call = HAServiceCall(domain: "light", service: "toggle", entityID: "light.kitchen")

        async let first: Void = client.callService(call)
        let socket = await connector.next()
        try await socket.accept(token: "t1")
        let sent = try await socket.sentJSON()
        #expect(sent["type"] as? String == "call_service")
        #expect(sent["domain"] as? String == "light")
        #expect(sent["service"] as? String == "toggle")
        #expect((sent["target"] as? [String: String])?["entity_id"] == "light.kitchen")
        await socket.serve(#"{"id":\#(sent["id"] as! Int),"type":"result","success":true,"result":{"context":{}}}"#)
        try await first

        #expect(socket.closed)

        // Nobody else used the link, so the next call connects again.
        let second = Task { try await client.callService(call) }
        let reconnected = await connector.next()
        try await reconnected.accept(token: "t1")
        let again = try await reconnected.sentJSON()
        await reconnected.serve(#"{"id":\#(again["id"] as! Int),"type":"result","success":false,"error":{"code":"not_found","message":"x"}}"#)
        await #expect(throws: HALinkError.failed(code: "not_found")) { try await second.value }
    }

    @Test func listsAllStatesAndClosesTheSocketWhenNobodyNeedsIt() async throws {
        let connector = FakeConnector()
        let client = makeClient(FakeAccess(), connector)

        async let list = client.states()
        let socket = await connector.next()
        try await socket.accept(token: "t1")
        let sent = try await socket.sentJSON()
        #expect(sent["type"] as? String == "get_states")
        await socket.serve("""
            {"id":\(sent["id"] as! Int),"type":"result","success":true,"result":[
              {"entity_id":"light.kitchen","state":"on","attributes":{"friendly_name":"Kitchen"}}]}
            """)
        #expect(try await list.map(\.entityID) == ["light.kitchen"])
        #expect(socket.closed)
    }

    @Test func failsClosedOnAMalformedMessageAndConnectsAgain() async throws {
        let connector = FakeConnector()
        let waits = Waits()
        let client = makeClient(FakeAccess(), connector, waits)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)

        let socket = await connector.next()
        try await socket.accept(token: "t1")
        let id = try #require(try await socket.sentJSON()["id"] as? Int)
        await socket.serve(#"{"id":\#(id),"type":"event","event":\#(kitchenOn)}"#)
        guard case .live = await feed.next() else { Issue.record("not live"); return }

        await socket.serve(#"{"id":\#(id),"type":"event","event":{"a":{"light.kitchen":{"s":42}}}}"#)
        #expect(await feed.next() == .offline(.malformed))
        #expect(socket.closed)
        #expect(await feed.next() == .connecting)

        let second = await connector.next()
        try await second.accept(token: "t1")
        let resubscribe = try await second.sentJSON()
        #expect(resubscribe["type"] as? String == "subscribe_entities")
        await second.serve(#"{"id":\#(resubscribe["id"] as! Int),"type":"event","event":\#(kitchenOn)}"#)
        guard case .live = await feed.next() else { Issue.record("not live"); return }
        #expect(waits.all == [1])
    }

    @Test func waitsLongerAfterEachFailedTryAndStartsOverOnceConnected() async throws {
        let connector = FakeConnector()
        let waits = Waits()
        let client = makeClient(FakeAccess(), connector, waits)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)

        for _ in 1...4 {
            await connector.next().drop()
            #expect(await feed.next() == .offline(.unreachable))
            #expect(await feed.next() == .connecting)
        }
        let socket = await connector.next()
        try await socket.accept(token: "t1")
        _ = try await socket.sentJSON()
        await socket.drop()
        #expect(await feed.next() == .offline(.unreachable))
        #expect(await feed.next() == .connecting)
        _ = await connector.next()
        #expect(waits.all == [1, 2, 4, 8, 1])
    }

    @Test func renewsTheTokenWhenHARefusesIt() async throws {
        let access = FakeAccess()
        let connector = FakeConnector()
        let client = makeClient(access, connector)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)

        let socket = await connector.next()
        await socket.serve(#"{"type":"auth_required"}"#)
        _ = await socket.sent()
        await socket.serve(#"{"type":"auth_invalid","message":"Invalid access token or password"}"#)
        #expect(await feed.next() == .offline(.refused))
        #expect(await feed.next() == .connecting)

        try await connector.next().accept(token: "t2")
        #expect(await access.renewals == 1)
    }

    @Test func aOneOffCommandAfterARefusedTokenRenewsItNextTime() async throws {
        let access = FakeAccess()
        let connector = FakeConnector()
        let client = makeClient(access, connector)

        let first = Task { try await client.states() }
        let socket = await connector.next()
        await socket.serve(#"{"type":"auth_required"}"#)
        _ = await socket.sent()
        await socket.serve(#"{"type":"auth_invalid","message":"Invalid access token or password"}"#)
        await #expect(throws: HALinkError.self) { try await first.value }

        let second = Task { try await client.states() }
        var next = await connector.next()
        // The client may still be in its own retry; play until it signs in.
        while true {
            await next.serve(#"{"type":"auth_required"}"#)
            let auth = try await next.sentJSON()
            if auth["access_token"] as? String == "t2" { break }
            await next.serve(#"{"type":"auth_invalid"}"#)
            next = await connector.next()
        }
        await next.serve(#"{"type":"auth_ok"}"#)
        let sent = try await next.sentJSON()
        await next.serve(#"{"id":\#(sent["id"] as! Int),"type":"result","success":true,"result":[]}"#)
        #expect(try await second.value.isEmpty)
        #expect(await access.renewals == 1)
    }

    @Test func stopsWhenThePanelIsSignedOut() async throws {
        let access = FakeAccess()
        await access.signOut()
        let connector = FakeConnector()
        let client = makeClient(access, connector)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .signedOut)
        await #expect(throws: HALinkError.signedOut) {
            try await client.callService(HAServiceCall(domain: "light", service: "toggle", entityID: "light.kitchen"))
        }
        #expect(connector.count == 0)
    }

    @Test func aLaterSubscriptionAlsoHearsItIsSignedOut() async throws {
        let access = FakeAccess()
        await access.signOut()
        let client = makeClient(access, FakeConnector())
        var first = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await first.next() == .signedOut)
        var second = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await second.next() == .signedOut)
    }

    @Test func aCommandFailsAtOnceWhileTheConnectionIsDown() async throws {
        let connector = FakeConnector()
        let gate = Mailbox<Void>()
        // Hold the client in its wait before the next try.
        let client = makeClient(FakeAccess(), connector, sleep: { _ in await gate.take() })
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        await connector.next().drop()
        #expect(await feed.next() == .offline(.unreachable))

        await #expect(throws: HALinkError.offline) {
            try await client.callService(HAServiceCall(domain: "light", service: "toggle", entityID: "light.kitchen"))
        }
    }

    @Test func unsubscribesAndClosesWhenTheLastFeedEnds() async throws {
        let connector = FakeConnector()
        let client = makeClient(FakeAccess(), connector)
        let kitchen = Task { for await _ in await client.subscribe(["light.kitchen"]) {} }
        let kettle = Task { for await _ in await client.subscribe(["switch.kettle"]) {} }
        let socket = await connector.next()
        try await socket.accept(token: "t1")
        var ids: [String: Int] = [:]
        for _ in 1...2 {
            let sent = try await socket.sentJSON()
            let entity = try #require((sent["entity_ids"] as? [String])?.first)
            ids[entity] = sent["id"] as? Int
        }

        kitchen.cancel()
        let unsubscribe = try await socket.sentJSON()
        #expect(unsubscribe["type"] as? String == "unsubscribe_events")
        #expect(unsubscribe["subscription"] as? Int == ids["light.kitchen"])
        #expect(!socket.closed)

        kettle.cancel()
        while !socket.closed { await Task.yield() }
    }

    @Test func neverSubscribesToEverythingForAnEmptyList() async throws {
        let connector = FakeConnector()
        let client = makeClient(FakeAccess(), connector)
        var feed = await client.subscribe([]).makeAsyncIterator()
        #expect(await feed.next() == .live([:]))
        #expect(connector.count == 0)
    }

    @Test func pingsAQuietConnectionAndDropsADeadOne() async throws {
        let connector = FakeConnector()
        let ticks = Mailbox<Void>()
        let client = makeClient(FakeAccess(), connector, pingInterval: 30, sleep: { interval in
            if interval == 30 { await ticks.take() }
        })
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        let socket = await connector.next()
        try await socket.accept(token: "t1")
        let id = try #require(try await socket.sentJSON()["id"] as? Int)
        await socket.serve(#"{"id":\#(id),"type":"event","event":\#(kitchenOn)}"#)
        guard case .live = await feed.next() else { Issue.record("not live"); return }

        // Heard from HA in the first interval; quiet in the second: ping.
        await ticks.put(())
        await ticks.put(())
        let ping = try await socket.sentJSON()
        #expect(ping["type"] as? String == "ping")
        await socket.serve(#"{"id":\#(ping["id"] as! Int),"type":"pong"}"#)
        await socket.serve(#"{"id":\#(id),"type":"event","event":{"c":{"light.kitchen":{"+":{"s":"off"}}}}}"#)
        guard case .live = await feed.next() else { Issue.record("not live"); return }

        // The pong kept it alive; the next quiet interval pings again.
        await ticks.put(())
        await ticks.put(())
        #expect(try await socket.sentJSON()["type"] as? String == "ping")
        // No pong for a whole interval: the connection is dead.
        await ticks.put(())
        #expect(await feed.next() == .offline(.unreachable))
        #expect(socket.closed)
    }
}
