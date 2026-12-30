import Foundation

/// Sends a request and returns the HTTP answer; URLSession in the app, a fake
/// in tests.
public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// What a signed-in panel keeps between launches (in the Keychain).
public struct HACredentials: Codable, Equatable, Sendable {
    public var server: HAServer
    public var refreshToken: String
    public var accessToken: String
    public var expiresAt: Date

    public init(server: HAServer, refreshToken: String, accessToken: String, expiresAt: Date) {
        self.server = server
        self.refreshToken = refreshToken
        self.accessToken = accessToken
        self.expiresAt = expiresAt
    }
}

public protocol HACredentialStore: Sendable {
    func load() throws -> HACredentials?
    func save(_ credentials: HACredentials) throws
    func clear() throws
}

/// The signed-in link to one Home Assistant server: keeps the tokens, renews
/// the access token before it runs out, and signs out when HA refuses the
/// refresh token.
public actor HASession {
    /// Renew this long before the access token expires.
    static let margin: TimeInterval = 60

    private let store: HACredentialStore
    private let transport: HTTPTransport
    private let config: HAAuthConfig
    private let now: @Sendable () -> Date
    private var credentials: HACredentials?
    /// The credentials couldn't be read (the Keychain before the iPad's first
    /// unlock): nobody knows yet whether the panel is signed in. Each look at
    /// `server` reads them again.
    public private(set) var isUnread = false
    private var refreshing: Task<String, Error>?

    public init(
        store: HACredentialStore,
        transport: HTTPTransport,
        config: HAAuthConfig = .hestia,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.transport = transport
        self.config = config
        self.now = now
        (credentials, isUnread) = Self.read(store)
    }

    /// The server this panel is signed in to, or nil.
    public var server: HAServer? {
        if isUnread { (credentials, isUnread) = Self.read(store) }
        return credentials?.server
    }

    /// A store that can't be read isn't an empty one; credentials that make
    /// no sense are as good as none.
    private static func read(_ store: HACredentialStore) -> (HACredentials?, isUnread: Bool) {
        do {
            return (try store.load(), false)
        } catch is DecodingError {
            return (nil, false)
        } catch {
            return (nil, true)
        }
    }

    /// Swaps the login page's code for tokens and keeps them.
    public func signIn(server: HAServer, code: String, verifier: String) async throws {
        let request = HAAuth.tokenRequest(server: server, grant: .code(code, verifier: verifier), config: config)
        let (data, http) = try await transport.data(for: request)
        let tokens = try HAAuth.tokens(from: data, response: http, now: now())
        guard let refreshToken = tokens.refreshToken else { throw HAAuthError.malformedResponse }
        let signedIn = HACredentials(
            server: server, refreshToken: refreshToken,
            accessToken: tokens.accessToken, expiresAt: tokens.expiresAt
        )
        do {
            try store.save(signedIn)
        } catch {
            // HA issued tokens nobody will keep: take them back.
            _ = try? await transport.data(for: HAAuth.revokeRequest(server: server, refreshToken: refreshToken))
            throw HAAuthError.storage
        }
        refreshing?.cancel()
        refreshing = nil
        credentials = signedIn
        isUnread = false
    }

    /// A valid access token, renewed first when it is about to run out.
    public func accessToken() async throws -> String {
        guard server != nil, let credentials else { throw HAAuthError.signedOut }
        if credentials.expiresAt.timeIntervalSince(now()) > Self.margin {
            return credentials.accessToken
        }
        return try await refresh()
    }

    /// A valid access token for `server` only: signed out, or signed in to
    /// another server meanwhile, it throws `signedOut`, so a connection made
    /// for one server never gets another server's token.
    public func accessToken(for server: HAServer) async throws -> String {
        guard self.server == server else { throw HAAuthError.signedOut }
        let token = try await accessToken()
        guard self.server == server else { throw HAAuthError.signedOut }
        return token
    }

    /// HA refused the access token (a WebSocket `auth_invalid`): the next
    /// `accessToken()` renews it rather than offering it again. HA counts
    /// each refusal as a failed login and may ban the address.
    public func expireAccessToken() {
        credentials?.expiresAt = .distantPast
    }

    /// `expireAccessToken()`, when `server` is the one signed in to: a
    /// connection to another server says nothing about this one's token.
    public func expireAccessToken(for server: HAServer) {
        guard credentials?.server == server else { return }
        expireAccessToken()
    }

    /// The access token and how long it has left, for the dashboard page of
    /// `server`; `renew` asks HA for a new one first. Throws `.signedOut` when
    /// the session belongs to another server, so a page left open after
    /// signing in elsewhere never gets the new server's token.
    public func accessGrant(for server: HAServer, renew: Bool) async throws -> (token: String, expiresIn: TimeInterval) {
        guard self.server == server else { throw HAAuthError.signedOut }
        let token = try await renew ? refresh() : accessToken()
        guard let credentials, credentials.server == server else { throw HAAuthError.signedOut }
        return (token, credentials.expiresAt.timeIntervalSince(now()))
    }

    /// Sends a request to an API path with the access token; after a 401 it
    /// renews the token once and tries again. Signed in to another server
    /// meanwhile, it throws `signedOut`: the request is for the first one.
    public func send(path: String, method: String = "GET", body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let server else { throw HAAuthError.signedOut }
        var request = URLRequest(url: server.url(path: path))
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue("Bearer \(try await accessToken(for: server))", forHTTPHeaderField: "Authorization")
        let answer = try await transport.data(for: request)
        guard answer.1.statusCode == 401 else { return answer }
        request.setValue("Bearer \(try await accessGrant(for: server, renew: true).token)", forHTTPHeaderField: "Authorization")
        return try await transport.data(for: request)
    }

    /// Deletes the stored credentials, then revokes them on the server when it
    /// can be reached, without waiting for its answer. Throws `.storage`, still signed in, when the Keychain
    /// keeps them: otherwise they'd come back on the next launch.
    public func signOut() async throws {
        let signedIn = credentials
        do {
            try store.clear()
        } catch {
            throw HAAuthError.storage
        }
        forget()
        if let signedIn {
            let request = HAAuth.revokeRequest(server: signedIn.server, refreshToken: signedIn.refreshToken)
            Task { _ = try? await transport.data(for: request) }
        }
    }

    /// One renewal at a time; callers arriving meanwhile wait for it.
    private func refresh() async throws -> String {
        if let refreshing { return try await refreshing.value }
        guard let used = credentials else { throw HAAuthError.signedOut }
        let request = HAAuth.tokenRequest(server: used.server, grant: .refresh(used.refreshToken), config: config)
        let transport = transport
        let now = now
        // The task runs on this actor, so the bookkeeping below needs no hop.
        let task = Task { () throws -> String in
            let (data, http) = try await transport.data(for: request)
            let tokens: HATokens
            do {
                tokens = try HAAuth.tokens(from: data, response: http, now: now())
            } catch HAAuthError.rejected {
                self.refused(used)
                throw HAAuthError.signedOut
            }
            self.renewed(used, with: tokens)
            return tokens.accessToken
        }
        refreshing = task
        defer { if refreshing == task { refreshing = nil } }
        return try await task.value
    }

    /// Keeps a renewed token, unless the panel signed out or in again meanwhile.
    private func renewed(_ used: HACredentials, with tokens: HATokens) {
        guard credentials?.refreshToken == used.refreshToken else { return }
        var updated = used
        updated.accessToken = tokens.accessToken
        updated.expiresAt = tokens.expiresAt
        updated.refreshToken = tokens.refreshToken ?? used.refreshToken
        credentials = updated
        try? store.save(updated)
    }

    /// HA no longer accepts the refresh token: the panel is signed out.
    private func refused(_ used: HACredentials) {
        guard credentials?.refreshToken == used.refreshToken else { return }
        forget()
    }

    private func forget() {
        refreshing?.cancel()
        refreshing = nil
        credentials = nil
        isUnread = false
        try? store.clear()
    }
}
