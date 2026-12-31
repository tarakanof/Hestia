import Foundation
import Testing
@testable import HestiaKit

/// The panel's sign-in as the client sees it: the server, and the token
/// `HAWebSocket` signs in with. `expire` stands for `HASession.expireAccessToken`:
/// the next token is a new one.
private actor FakeSignIn {
    var server: HAServer? = HAServer("http://192.168.1.10:8123")
    private(set) var token = "a1"
    private(set) var expired = 0
    var revoked = false

    func accessToken() throws -> String {
        guard server != nil, !revoked else { throw HAAuthError.signedOut }
        return token
    }

    func expire() {
        expired += 1
        token = "a\(expired + 1)"
    }

    func signOut() { server = nil }
    func revoke() { revoked = true }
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
    _ ha: FakeHAServer, _ signIn: FakeSignIn = FakeSignIn(), _ waits: Waits = Waits(),
    commandTimeout: TimeInterval = 30, sleep: (@Sendable (TimeInterval) async throws -> Void)? = nil
) -> HAEntityClient {
    HAEntityClient(
        server: { await signIn.server },
        makeSocket: { server in
            HAWebSocket(server: server, connector: ha, keepAlive: nil) { try await signIn.accessToken() }
        },
        tokenRejected: { await signIn.expire() },
        commandTimeout: commandTimeout,
        sleep: sleep ?? { try await waits.sleep($0) }
    )
}

/// Waits for something another task does.
private func until(_ condition: @Sendable () async -> Bool) async {
    for _ in 0..<2500 {
        if await condition() { return }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    Issue.record("condition never held")
}

/// The ID of the latest connection's `subscribe_entities`, once sent.
private func subscription(on ha: FakeHAServer, number: Int = 1) async -> (FakeConnection, Int) {
    var found: (FakeConnection, Int)?
    while found == nil {
        if let connection = ha.latest {
            let ids = connection.sentMessages.filter { $0["type"]?.string == "subscribe_entities" }.compactMap { $0["id"]?.int }
            if ids.count >= number { found = (connection, ids[number - 1]) }
        }
        if found == nil { try? await Task.sleep(nanoseconds: 2_000_000) }
    }
    return found!
}

private func event(_ id: Int, _ body: String) -> JSONValue {
    ["id": .number(Double(id)), "type": "event", "event": JSONValue(text: body)!]
}

private let kitchenOn = #"{"a":{"light.kitchen":{"s":"on","a":{"friendly_name":"Kitchen"},"c":"01H","lc":1.0}}}"#
private let toggle = HAServiceCall(domain: "light", service: "toggle", entityID: "light.kitchen")

@Suite(.timeLimit(.minutes(1)))
struct HAEntityClientTests {
    @Test func followsTheChosenEntitiesOverTheSharedWebSocket() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)

        let (connection, id) = await subscription(on: ha)
        #expect(ha.urls.first?.absoluteString == "ws://192.168.1.10:8123/api/websocket")
        let subscribe = connection.sentMessages.first { $0["type"]?.string == "subscribe_entities" }
        #expect(subscribe?["entity_ids"] == ["light.kitchen"])

        connection.push(event(id, kitchenOn))
        guard case .live(let first) = await feed.next() else { Issue.record("not live"); return }
        #expect(first["light.kitchen"]?.state == "on")

        connection.push(event(id, #"{"c":{"light.kitchen":{"+":{"s":"off"}}}}"#))
        guard case .live(let second) = await feed.next() else { Issue.record("not live"); return }
        #expect(second["light.kitchen"]?.state == "off")
        #expect(second["light.kitchen"]?.name == "Kitchen")
    }

    @Test func callsServicesAndReportsTheErrorCodeHAAnswers() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)

        try await client.callService(toggle)
        let first = try #require(ha.latest)
        let sent = first.sentMessages.first { $0["type"]?.string == "call_service" }
        #expect(sent?["domain"] == "light")
        #expect(sent?["service"] == "toggle")
        #expect(sent?["target"]?["entity_id"] == "light.kitchen")
        // Nobody else uses the link, so it closes.
        #expect(first.isClosed)

        ha.answer = { message, connection in
            guard message["type"]?.string == "call_service" else { return FakeHAServer.standard(message, connection) }
            return [["id": message["id"] ?? nil, "type": "result", "success": false,
                     "error": ["code": "not_found", "message": "x"]]]
        }
        await #expect(throws: HALinkError.failed(code: "not_found")) { try await client.callService(toggle) }
        #expect(ha.connectionCount == 2)
    }

    @Test func listsAllStatesAndClosesTheSocketWhenNobodyNeedsIt() async throws {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            guard message["type"]?.string == "get_states" else { return FakeHAServer.standard(message, connection) }
            return [["id": message["id"] ?? nil, "type": "result", "success": true, "result": [
                ["entity_id": "light.kitchen", "state": "on", "attributes": ["friendly_name": "Kitchen"]],
            ]]]
        }
        let client = makeClient(ha)

        #expect(try await client.states().map(\.entityID) == ["light.kitchen"])
        #expect(ha.latest?.isClosed == true)
    }

    @Test func readsTheAreasFromHAsRegistries() async throws {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            let result: JSONValue
            switch message["type"]?.string {
            case "config/area_registry/list": result = [["area_id": "kitchen", "name": "Kitchen"]]
            case "config/entity_registry/list_for_display": result = ["entities": [["ei": "light.kitchen", "di": "d1"]]]
            case "config/device_registry/list": result = [["id": "d1", "area_id": "kitchen"]]
            default: return FakeHAServer.standard(message, connection)
            }
            return [["id": message["id"] ?? nil, "type": "result", "success": true, "result": result]]
        }
        let areas = try await makeClient(ha).areas()
        #expect(areas == HAAreas(all: [HAArea(id: "kitchen", name: "Kitchen")], byEntity: ["light.kitchen": "kitchen"]))
    }

    @Test func refusesAStatesListWithTheWrongShape() async throws {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            guard message["type"]?.string == "get_states" else { return FakeHAServer.standard(message, connection) }
            return [["id": message["id"] ?? nil, "type": "result", "success": true, "result": ["entity_id": "x"]]]
        }
        await #expect(throws: HALinkError.malformed) { try await makeClient(ha).states() }
    }

    @Test func failsClosedOnAMalformedEventAndConnectsAgain() async throws {
        let ha = FakeHAServer()
        let waits = Waits()
        let client = makeClient(ha, FakeSignIn(), waits)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        let (first, id) = await subscription(on: ha)
        first.push(event(id, kitchenOn))
        guard case .live = await feed.next() else { Issue.record("not live"); return }

        first.push(event(id, #"{"a":{"light.kitchen":{"s":42}}}"#))
        #expect(await feed.next() == .offline(.malformed))
        #expect(first.isClosed)
        #expect(await feed.next() == .connecting)

        await until { ha.connectionCount == 2 }
        let (second, again) = await subscription(on: ha)
        #expect(second !== first)
        second.push(event(again, kitchenOn))
        guard case .live = await feed.next() else { Issue.record("not live"); return }
        #expect(waits.all == [1])
    }

    @Test func waitsLongerAfterEachFailedTryAndStartsOverOnceConnected() async throws {
        let ha = FakeHAServer()
        ha.refuseConnections(4)
        let waits = Waits()
        let client = makeClient(ha, FakeSignIn(), waits)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()

        for _ in 1...4 {
            #expect(await feed.next() == .connecting)
            #expect(await feed.next() == .offline(.unreachable))
        }
        #expect(await feed.next() == .connecting)
        let (connection, _) = await subscription(on: ha)
        connection.drop()
        #expect(await feed.next() == .offline(.unreachable))
        #expect(await feed.next() == .connecting)
        #expect(waits.all == [1, 2, 4, 8, 1])
    }

    @Test func expiresARefusedTokenSoTheNextTryRenewsIt() async throws {
        let ha = FakeHAServer()
        ha.token = "a2"
        let signIn = FakeSignIn()
        let client = makeClient(ha, signIn)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()

        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.refused))
        #expect(await signIn.expired == 1)
        #expect(await feed.next() == .connecting)
        let (connection, id) = await subscription(on: ha)
        #expect(connection.sentMessages.first?["access_token"] == "a2")
        connection.push(event(id, kitchenOn))
        guard case .live = await feed.next() else { Issue.record("not live"); return }
    }

    @Test func stopsTryingWhenARenewedTokenIsRefusedToo() async throws {
        // HA counts every refusal as a failed login and may ban the panel's
        // address: two in a row, and the feed stops until it is opened again.
        let ha = FakeHAServer()
        ha.token = "never"
        let signIn = FakeSignIn()
        let client = makeClient(ha, signIn)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()

        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.refused))
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .refused)
        for _ in 1...20 { await Task.yield() }
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(ha.connectionCount == 2)
        #expect(await signIn.expired == 2)
    }

    @Test func aRefusedCommandExpiresTheTokenSoTheNextRenewsIt() async throws {
        let ha = FakeHAServer()
        ha.token = "a2"
        let signIn = FakeSignIn()
        let client = makeClient(ha, signIn)

        await #expect(throws: HALinkError.refused) { try await client.callService(toggle) }
        #expect(await signIn.expired == 1)
        try await client.callService(toggle)
        #expect(ha.latest?.sentMessages.first?["access_token"] == "a2")
    }

    @Test func stopsWhenThePanelIsSignedOut() async throws {
        let ha = FakeHAServer()
        let signIn = FakeSignIn()
        await signIn.signOut()
        let client = makeClient(ha, signIn)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .signedOut)
        await #expect(throws: HALinkError.signedOut) { try await client.callService(toggle) }
        #expect(ha.connectionCount == 0)
    }

    @Test func aLaterSubscriptionAlsoHearsItIsSignedOut() async throws {
        let signIn = FakeSignIn()
        await signIn.signOut()
        let client = makeClient(FakeHAServer(), signIn)
        var first = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await first.next() == .signedOut)
        var second = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await second.next() == .signedOut)
    }

    @Test func reportsSignedOutWhenHARevokedTheSignIn() async throws {
        let signIn = FakeSignIn()
        await signIn.revoke()
        let client = makeClient(FakeHAServer(), signIn)
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .signedOut)
        await #expect(throws: HALinkError.signedOut) { try await client.states() }
    }

    @Test func aCommandFailsAtOnceWhileTheFeedIsDown() async throws {
        let ha = FakeHAServer()
        ha.refuseConnections(1)
        let gate = AsyncStream<Void>.makeStream()
        // Holds the feed in its wait before the next try.
        let client = makeClient(ha, sleep: { _ in for await _ in gate.stream { return } })
        var feed = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await feed.next() == .connecting)
        #expect(await feed.next() == .offline(.unreachable))

        await #expect(throws: HALinkError.offline) { try await client.callService(toggle) }
        #expect(ha.connectionCount == 0)
        gate.continuation.finish()
    }

    @Test func aWaitingFeedDoesNotBlockCommandsOnALinkThatIsBack() async throws {
        let ha = FakeHAServer()
        ha.refuseConnections(1)
        let gate = AsyncStream<Void>.makeStream()
        let client = makeClient(ha, sleep: { _ in for await _ in gate.stream { return } })
        var people = await client.subscribe(["person.anna"]).makeAsyncIterator()
        #expect(await people.next() == .connecting)
        #expect(await people.next() == .offline(.unreachable))

        var house = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await house.next() == .connecting)
        let (connection, id) = await subscription(on: ha)
        connection.push(event(id, kitchenOn))
        guard case .live = await house.next() else { Issue.record("not live"); return }

        try await client.callService(toggle)
        #expect(connection.sentTypes.contains("call_service"))
        gate.continuation.finish()
    }

    @Test func aRefusedFeedBlocksCommandsOnlyWhileTheLinkIsDown() async throws {
        let ha = FakeHAServer()
        ha.token = "a3"
        let signIn = FakeSignIn()
        let client = makeClient(ha, signIn)
        var people = await client.subscribe(["person.anna"]).makeAsyncIterator()
        #expect(await people.next() == .connecting)
        #expect(await people.next() == .offline(.refused))
        #expect(await people.next() == .connecting)
        #expect(await people.next() == .refused)
        // No login of its own: HA counts the refused ones.
        await #expect(throws: HALinkError.offline) { try await client.callService(toggle) }
        #expect(ha.connectionCount == 2)

        var house = await client.subscribe(["light.kitchen"]).makeAsyncIterator()
        #expect(await house.next() == .connecting)
        let (connection, id) = await subscription(on: ha)
        connection.push(event(id, kitchenOn))
        guard case .live = await house.next() else { Issue.record("not live"); return }
        try await client.callService(toggle)
        #expect(ha.connectionCount == 3)
    }

    /// Holds the server's answer to `auth`, for tests of a slow handshake.
    private func slowToSignIn() -> FakeHAServer {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            message["type"]?.string == "auth" ? [] : FakeHAServer.standard(message, connection)
        }
        return ha
    }

    @Test func closesWhenTheLastFeedEndsDuringTheHandshake() async throws {
        let ha = slowToSignIn()
        let client = makeClient(ha)
        let following = Task { for await _ in await client.subscribe(["light.kitchen"]) {} }
        await until { ha.latest?.sentTypes == ["auth"] }
        following.cancel()
        await following.value
        try await Task.sleep(nanoseconds: 20_000_000)

        let connection = try #require(ha.latest)
        connection.push(["type": "auth_ok"])
        await until { connection.isClosed }
        #expect(connection.sentTypes == ["auth"])
    }

    @Test func aCommandTimesOutWhileConnectingAndIsNeverSent() async throws {
        let ha = slowToSignIn()
        let client = makeClient(ha, commandTimeout: 0.05)
        await #expect(throws: HALinkError.timeout) { try await client.callService(toggle) }
        let connection = try #require(ha.latest)
        // The handshake goes on, for whoever else waits for it.
        #expect(!connection.isClosed)

        // A tap that was reported as failed mustn't switch the light later.
        connection.push(["type": "auth_ok"])
        await until { connection.isClosed }
        #expect(connection.sentTypes == ["auth"])
    }

    /// HA counts each refused login: one that comes after the command gave up
    /// must still renew the token, or the next try sends the same one again.
    @Test func aRefusalAfterTheTimeoutStillExpiresTheToken() async throws {
        let ha = slowToSignIn()
        let signIn = FakeSignIn()
        let client = makeClient(ha, signIn, commandTimeout: 0.05)
        await #expect(throws: HALinkError.timeout) { try await client.callService(toggle) }
        ha.latest?.push(["type": "auth_invalid"])
        await until { await signIn.expired == 1 }
    }

    @Test func aCommandThatGetsNoAnswerTimesOut() async throws {
        let ha = FakeHAServer()
        ha.answer = { message, connection in
            message["type"]?.string == "call_service" ? [] : FakeHAServer.standard(message, connection)
        }
        let client = makeClient(ha, commandTimeout: 0.05)
        await #expect(throws: HALinkError.timeout) { try await client.callService(toggle) }
    }

    @Test func unsubscribesAndClosesWhenTheLastFeedEnds() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)
        let kitchen = Task { for await _ in await client.subscribe(["light.kitchen"]) {} }
        let (connection, kitchenID) = await subscription(on: ha)
        let kettle = Task { for await _ in await client.subscribe(["switch.kettle"]) {} }
        _ = await subscription(on: ha, number: 2)
        #expect(ha.connectionCount == 1)

        kitchen.cancel()
        await until { connection.sentTypes.contains("unsubscribe_events") }
        let unsubscribe = connection.sentMessages.first { $0["type"]?.string == "unsubscribe_events" }
        #expect(unsubscribe?["subscription"]?.int == kitchenID)
        #expect(!connection.isClosed)

        kettle.cancel()
        await until { connection.isClosed }
    }

    @Test func neverSubscribesToEverythingForAnEmptyList() async throws {
        let ha = FakeHAServer()
        let client = makeClient(ha)
        var feed = await client.subscribe([]).makeAsyncIterator()
        #expect(await feed.next() == .live([:]))
        #expect(ha.connectionCount == 0)
    }
}
