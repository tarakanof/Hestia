import Foundation
import Testing
@testable import HestiaKit

/// Answers requests by path from a queue, and records what was sent.
private final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: [Result<(Data, HTTPURLResponse), Error>]] = [:]
    private(set) var sent: [URLRequest] = []

    func answer(_ path: String, _ status: Int, _ json: String) {
        lock.withLock { answers[path, default: []].append(.success(response(status, json))) }
    }

    func fail(_ path: String) {
        lock.withLock { answers[path, default: []].append(.failure(URLError(.notConnectedToInternet))) }
    }

    func sent(to path: String) -> [URLRequest] {
        lock.withLock { sent.filter { Self.path($0) == path } }
    }

    /// The path as sent, trailing slash included (`URL.path` drops it).
    private static func path(_ request: URLRequest) -> String {
        request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.path } ?? ""
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let next = lock.withLock { () -> Result<(Data, HTTPURLResponse), Error>? in
            sent.append(request)
            let path = Self.path(request)
            guard var queue = answers[path], !queue.isEmpty else { return nil }
            let first = queue.removeFirst()
            answers[path] = queue
            return first
        }
        guard let next else { throw URLError(.badServerResponse) }
        return try next.get()
    }
}

private final class MemoryStore: HACredentialStore, @unchecked Sendable {
    var saved: HACredentials?
    func load() throws -> HACredentials? { saved }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws { saved = nil }
}

/// Fails every save, like a Keychain that refuses the item.
private final class BrokenStore: HACredentialStore, @unchecked Sendable {
    struct Refused: Error {}
    func load() throws -> HACredentials? { nil }
    func save(_ credentials: HACredentials) throws { throw Refused() }
    func clear() throws {}
}

/// Saves, but can't delete.
private final class StuckStore: HACredentialStore, @unchecked Sendable {
    struct Refused: Error {}
    var saved: HACredentials?
    func load() throws -> HACredentials? { saved }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws { throw Refused() }
}

private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)
}

private let fresh = #"{"access_token":"a2","expires_in":1800,"token_type":"Bearer"}"#
private let signedIn = """
    {"access_token":"a1","expires_in":1800,"refresh_token":"r1","token_type":"Bearer"}
    """

private func session(
    _ transport: FakeTransport, _ store: MemoryStore, _ clock: Clock
) -> HASession {
    HASession(store: store, transport: transport, config: testConfig, now: { clock.now })
}

private func signedInSession() async throws -> (HASession, FakeTransport, MemoryStore, Clock) {
    let transport = FakeTransport()
    let store = MemoryStore()
    let clock = Clock()
    let s = session(transport, store, clock)
    transport.answer("/auth/token", 200, signedIn)
    try await s.signIn(server: testServer, code: "abc123", verifier: "v1")
    return (s, transport, store, clock)
}

struct HASessionTests {
    @Test func signingInKeepsTheCredentials() async throws {
        let (s, _, store, clock) = try await signedInSession()

        #expect(store.saved == HACredentials(
            server: testServer, refreshToken: "r1", accessToken: "a1", expiresAt: clock.now + 1800
        ))
        #expect(await s.server == testServer)
    }

    @Test func aCodeExchangeWithoutARefreshTokenFails() async {
        let transport = FakeTransport()
        let store = MemoryStore()
        let s = session(transport, store, Clock())
        transport.answer("/auth/token", 200, fresh)

        await #expect(throws: HAAuthError.malformedResponse) {
            try await s.signIn(server: testServer, code: "abc123", verifier: "v1")
        }
        #expect(store.saved == nil)
    }

    @Test func picksUpCredentialsSavedEarlier() async throws {
        let store = MemoryStore()
        let clock = Clock()
        store.saved = HACredentials(
            server: testServer, refreshToken: "r1", accessToken: "a1", expiresAt: clock.now + 600
        )
        let s = session(FakeTransport(), store, clock)

        #expect(await s.server == testServer)
        #expect(try await s.accessToken() == "a1")
    }

    @Test func usesTheAccessTokenUntilAMinuteBeforeItExpires() async throws {
        let (s, transport, _, clock) = try await signedInSession()
        clock.now += 1800 - 61

        #expect(try await s.accessToken() == "a1")
        #expect(transport.sent(to: "/auth/token").count == 1)
    }

    @Test func refreshesNearExpiryAndKeepsTheRefreshToken() async throws {
        let (s, transport, store, clock) = try await signedInSession()
        clock.now += 1800 - 30
        transport.answer("/auth/token", 200, fresh)

        #expect(try await s.accessToken() == "a2")
        #expect(store.saved?.refreshToken == "r1")
        #expect(store.saved?.accessToken == "a2")
        #expect(store.saved?.expiresAt == clock.now + 1800)
    }

    @Test func givesATokenOnlyForTheSignedInServer() async throws {
        let (s, _, _, _) = try await signedInSession()
        #expect(try await s.accessToken(for: testServer) == "a1")
        let other = try #require(HAServer("http://192.168.1.99:8123"))
        await #expect(throws: HAAuthError.signedOut) { try await s.accessToken(for: other) }
    }

    @Test func refreshesATokenHomeAssistantRejected() async throws {
        let (s, transport, store, _) = try await signedInSession()
        transport.answer("/auth/token", 200, fresh)

        await s.expireAccessToken()

        #expect(try await s.accessToken() == "a2")
        #expect(store.saved?.accessToken == "a2")
    }

    @Test func grantsTheTokenWithTheTimeItHasLeft() async throws {
        let (s, transport, _, clock) = try await signedInSession()
        clock.now += 600

        let grant = try await s.accessGrant(for: testServer, renew: false)
        #expect(grant.token == "a1")
        #expect(grant.expiresIn == 1200)

        transport.answer("/auth/token", 200, fresh)
        let renewed = try await s.accessGrant(for: testServer, renew: true)
        #expect(renewed.token == "a2")
        #expect(renewed.expiresIn == 1800)
    }

    @Test func neverGrantsTheTokenToAnotherServersPage() async throws {
        let (s, _, _, _) = try await signedInSession()
        let other = try #require(HAServer("http://192.168.1.99:8123"))
        await #expect(throws: HAAuthError.signedOut) { try await s.accessGrant(for: other, renew: false) }
    }

    @Test func refreshesOnceForCallersWaitingTogether() async throws {
        let (s, transport, _, clock) = try await signedInSession()
        clock.now += 3600
        transport.answer("/auth/token", 200, fresh)

        async let a = s.accessToken()
        async let b = s.accessToken()
        let tokens = try await [a, b]

        #expect(tokens == ["a2", "a2"])
        #expect(transport.sent(to: "/auth/token").count == 2)  // sign-in + one refresh
    }

    @Test func signsOutWhenHomeAssistantRefusesTheRefreshToken() async throws {
        let (s, transport, store, clock) = try await signedInSession()
        clock.now += 3600
        transport.answer("/auth/token", 400, #"{"error":"invalid_grant"}"#)

        await #expect(throws: HAAuthError.signedOut) { try await s.accessToken() }
        #expect(store.saved == nil)
        #expect(await s.server == nil)
    }

    @Test func keepsTheCredentialsWhenSomethingInFrontOfHomeAssistantRefuses() async throws {
        let (s, transport, store, clock) = try await signedInSession()
        clock.now += 3600
        transport.answer("/auth/token", 403, "<html>Forbidden</html>")

        await #expect(throws: HAAuthError.server(403)) { try await s.accessToken() }
        #expect(store.saved?.refreshToken == "r1")
    }

    @Test func revokesTheNewTokensWhenTheyCannotBeKept() async {
        let transport = FakeTransport()
        let s = HASession(store: BrokenStore(), transport: transport, config: testConfig)
        transport.answer("/auth/token", 200, signedIn)
        transport.answer("/auth/revoke", 200, "")

        await #expect(throws: HAAuthError.storage) {
            try await s.signIn(server: testServer, code: "abc123", verifier: "v1")
        }
        #expect(transport.sent(to: "/auth/revoke").count == 1)
        #expect(await s.server == nil)
    }

    @Test func keepsTheCredentialsWhenHomeAssistantIsUnreachable() async throws {
        let (s, transport, store, clock) = try await signedInSession()
        clock.now += 3600
        transport.fail("/auth/token")

        await #expect(throws: URLError.self) { try await s.accessToken() }
        #expect(store.saved?.refreshToken == "r1")
        #expect(await s.server == testServer)
    }

    @Test func needsASignInFirst() async {
        let s = session(FakeTransport(), MemoryStore(), Clock())
        await #expect(throws: HAAuthError.signedOut) { try await s.accessToken() }
    }

    @Test func signingOutRevokesAndForgets() async throws {
        let (s, transport, store, _) = try await signedInSession()
        transport.answer("/auth/revoke", 200, "")

        try await s.signOut()

        #expect(transport.sent(to: "/auth/revoke").count == 1)
        #expect(store.saved == nil)
        #expect(await s.server == nil)
    }

    @Test func staysSignedInWhenTheCredentialsCannotBeDeleted() async throws {
        let transport = FakeTransport()
        let store = StuckStore()
        let s = HASession(store: store, transport: transport, config: testConfig)
        transport.answer("/auth/token", 200, signedIn)
        try await s.signIn(server: testServer, code: "abc123", verifier: "v1")

        await #expect(throws: HAAuthError.storage) { try await s.signOut() }

        #expect(await s.server == testServer)
        #expect(transport.sent(to: "/auth/revoke").isEmpty)
    }

    @Test func signingOutForgetsEvenWhenTheRevokeFails() async throws {
        let (s, transport, store, _) = try await signedInSession()
        transport.fail("/auth/revoke")

        try await s.signOut()

        #expect(store.saved == nil)
    }
}

struct HASessionRequestTests {
    @Test func sendsTheAccessTokenWithARequest() async throws {
        let (s, transport, _, _) = try await signedInSession()
        transport.answer("/api/", 200, #"{"message":"API running."}"#)

        let (data, http) = try await s.send(path: "/api/")

        #expect(http.statusCode == 200)
        #expect(String(decoding: data, as: UTF8.self).contains("API running"))
        #expect(transport.sent(to: "/api/").first?.value(forHTTPHeaderField: "Authorization") == "Bearer a1")
    }

    @Test func refreshesAndRetriesOnceAfterA401() async throws {
        let (s, transport, _, _) = try await signedInSession()
        transport.answer("/api/", 401, "")
        transport.answer("/auth/token", 200, fresh)
        transport.answer("/api/", 200, #"{"message":"API running."}"#)

        let (_, http) = try await s.send(path: "/api/")

        #expect(http.statusCode == 200)
        #expect(transport.sent(to: "/api/").map { $0.value(forHTTPHeaderField: "Authorization") } == [
            "Bearer a1", "Bearer a2",
        ])
    }
}
