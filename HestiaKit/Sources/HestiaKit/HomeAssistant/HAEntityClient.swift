import Foundation

/// The Home Assistant screen's link, over the shared `HAWebSocket`: follows
/// the chosen entities with `subscribe_entities`, lists every entity with
/// `get_states`, and calls services.
///
/// - Each subscription follows its entities in its own loop and, when the
///   connection drops, tries again after 1, 2, 4 … 30 seconds.
/// - A malformed event closes the connection (fail closed); it then connects
///   again.
/// - When HA refuses the access token (`auth_invalid`) it calls
///   `tokenRejected`, so the next try signs in with a renewed token. HA counts
///   every refusal as a failed login and may ban the panel's address, so a
///   subscription stops trying after a second refusal in a row.
/// - It connects while anyone uses it and closes once nobody does.
public actor HAEntityClient: HAEntityLink {
    /// For the app's log: the link's condition, with no entity data.
    public enum Event: Sendable {
        case connecting
        case connected(entities: Int)
        case offline(HALinkError)
        case signedOut
        case closed
    }

    private let server: @Sendable () async -> HAServer?
    private let makeSocket: @Sendable (HAServer) -> HAWebSocket
    private let tokenRejected: @Sendable () async -> Void
    private let commandTimeout: TimeInterval
    private let backoff: HABackoff
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let onEvent: @Sendable (Event) -> Void

    private var socket: HAWebSocket?
    /// Subscriptions and commands in progress.
    private var users = 0
    private var followers: [UUID: Task<Void, Never>] = [:]
    /// Subscriptions waiting to try again: a command then fails at once, so a
    /// tap on a greyed button doesn't wait out a handshake.
    private var down: Set<UUID> = []

    /// - Parameters:
    ///   - server: the signed-in server; nil while signed out.
    ///   - makeSocket: a WebSocket client for a server, signing in with the
    ///     panel's token.
    ///   - tokenRejected: HA refused the token, such as
    ///     `HASession.expireAccessToken`, so the next try renews it.
    public init(
        server: @escaping @Sendable () async -> HAServer?,
        makeSocket: @escaping @Sendable (HAServer) -> HAWebSocket,
        tokenRejected: @escaping @Sendable () async -> Void,
        commandTimeout: TimeInterval = 10,
        backoff: HABackoff = HABackoff(first: 1, limit: 30),
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1e9)) },
        onEvent: @escaping @Sendable (Event) -> Void = { _ in }
    ) {
        self.server = server
        self.makeSocket = makeSocket
        self.tokenRejected = tokenRejected
        self.commandTimeout = commandTimeout
        self.backoff = backoff
        self.sleep = sleep
        self.onEvent = onEvent
    }

    // MARK: HAEntityLink

    public func states() async throws -> [HAEntityState] {
        try HAEntityState.list(from: await command("get_states"))
    }

    public func callService(_ call: HAServiceCall) async throws {
        _ = try await command("call_service", call.fields)
    }

    public func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        let (stream, feed) = AsyncStream<HAEntityFeed>.makeStream(bufferingPolicy: .bufferingNewest(8))
        let ids = HAButtonList(ids: entityIDs).ids
        // An empty `entity_ids` would follow every entity HA has.
        guard !ids.isEmpty else {
            feed.yield(.live([:]))
            return stream
        }
        let key = UUID()
        users += 1
        followers[key] = Task { await self.follow(ids, key: key, feed: feed) }
        feed.onTermination = { _ in Task { await self.unfollow(key) } }
        return stream
    }

    // MARK: Following

    private func follow(_ ids: [String], key: UUID, feed: AsyncStream<HAEntityFeed>.Continuation) async {
        var backoff = backoff
        var refusals = 0
        while !Task.isCancelled {
            guard let server = await server() else { return signedOut(feed) }
            let socket = socket(for: server)
            feed.yield(.connecting)
            onEvent(.connecting)
            var problem: HALinkError
            do {
                let events = try await socket.subscribe("subscribe_entities", ["entity_ids": .array(ids.map { .string($0) })])
                down.remove(key)
                refusals = 0
                backoff.reset()
                onEvent(.connected(entities: ids.count))
                var states = HAEntityStates()
                for try await event in events {
                    do {
                        try states.apply(event)
                    } catch {
                        // Nothing more on this connection can be trusted.
                        await socket.disconnect()
                        throw error
                    }
                    feed.yield(.live(states.all))
                }
                problem = .unreachable
            } catch {
                problem = await linkError(error)
            }
            if Task.isCancelled { return }
            switch problem {
            case .signedOut: return signedOut(feed)
            case .refused: refusals += 1
            case .offline: problem = .unreachable
            default: break
            }
            down.insert(key)
            onEvent(.offline(problem))
            // A renewed token refused as well: stop before HA bans the panel.
            if refusals >= 2 {
                feed.yield(.refused)
                return
            }
            feed.yield(.offline(problem))
            try? await sleep(backoff.next())
        }
    }

    private func signedOut(_ feed: AsyncStream<HAEntityFeed>.Continuation) {
        feed.yield(.signedOut)
        onEvent(.signedOut)
    }

    private func unfollow(_ key: UUID) async {
        guard let follower = followers.removeValue(forKey: key) else { return }
        follower.cancel()
        down.remove(key)
        users -= 1
        await closeIfUnused()
    }

    // MARK: Commands

    private func command(_ type: String, _ fields: [String: JSONValue] = [:]) async throws -> JSONValue {
        guard let server = await server() else { throw HALinkError.signedOut }
        guard down.isEmpty else { throw HALinkError.offline }
        let socket = socket(for: server)
        users += 1
        let outcome: Result<JSONValue, HALinkError>
        do {
            outcome = .success(try await withTimeout { try await socket.command(type, fields) })
        } catch {
            outcome = .failure(await linkError(error))
        }
        users -= 1
        await closeIfUnused()
        return try outcome.get()
    }

    private func withTimeout(_ work: @escaping @Sendable () async throws -> JSONValue) async throws -> JSONValue {
        let limit = commandTimeout
        return try await withThrowingTaskGroup(of: JSONValue.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(limit * 1e9))
                throw HALinkError.timeout
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    // MARK: Connection

    /// The client for the signed-in server; a new one after signing in elsewhere.
    private func socket(for server: HAServer) -> HAWebSocket {
        if let socket, socket.server == server { return socket }
        if let old = socket { Task { await old.disconnect() } }
        let made = makeSocket(server)
        socket = made
        return made
    }

    private func closeIfUnused() async {
        guard users == 0, let socket, await socket.isConnected, users == 0 else { return }
        await socket.disconnect()
        onEvent(.closed)
    }

    /// What went wrong, for the screen; a refused token is expired first.
    private func linkError(_ error: Error) async -> HALinkError {
        switch error {
        case let error as HALinkError:
            return error
        case let error as HAWebSocketError:
            switch error {
            case .authInvalid:
                await tokenRejected()
                return .refused
            case .malformed: return .malformed
            case .disconnected: return .offline
            case .failed(let code): return .failed(code: code)
            }
        case HAAuthError.signedOut:
            return .signedOut
        default:
            return .unreachable
        }
    }
}
