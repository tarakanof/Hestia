import Foundation

/// The panel's link to Home Assistant over the shared `HAWebSocket`: follows
/// the chosen entities with `subscribe_entities`, lists every entity with
/// `get_states`, and calls services. Its to-do half (`HAToDoLink`, in
/// `HAToDoAPI.swift`) follows and ticks to-do lists on the same socket.
///
/// - Each subscription follows its entities in its own loop and, when the
///   connection drops, tries again after 1, 2, 4 … 30 seconds.
/// - A malformed event closes the connection (fail closed); it then connects
///   again. HA refusing a subscription (a list that doesn't exist) also tries
///   again, but doesn't hold up commands: the connection itself works.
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
        /// Following one to-do list.
        case connectedToList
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
    /// Subscriptions waiting to try again, or refused: while the socket is
    /// closed a command then fails at once, so a tap on a greyed button doesn't
    /// wait out a handshake or send a refused token again.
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

    public func areas() async throws -> HAAreas {
        // Together, so they share one connection.
        async let areas = command("config/area_registry/list")
        async let entities = command("config/entity_registry/list_for_display")
        async let devices = command("config/device_registry/list")
        return try HAAreas.read(areas: await areas, entities: await entities, devices: await devices)
    }

    public func callService(_ call: HAServiceCall) async throws {
        _ = try await command("call_service", call.fields)
    }

    public func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        let ids = HAButtonList(ids: entityIDs).ids
        // An empty `entity_ids` would follow every entity HA has.
        guard !ids.isEmpty else {
            let (stream, feed) = AsyncStream<HAEntityFeed>.makeStream()
            feed.yield(.live([:]))
            return stream
        }
        return start(Subscription<HAEntityStates>(
            "subscribe_entities", ["entity_ids": .array(ids.map { .string($0) })],
            connected: .connected(entities: ids.count)
        ))
    }

    // MARK: Following

    /// A subscribing command, and the reader that turns its events into
    /// updates (a fresh one for each connection).
    struct Subscription<Reader: HAEventReader>: Sendable {
        let type: String
        let fields: [String: JSONValue]
        /// For the log once HA accepted it.
        let connected: Event

        init(_ type: String, _ fields: [String: JSONValue], connected: Event) {
            self.type = type
            self.fields = fields
            self.connected = connected
        }
    }

    /// Follows a subscription in its own loop until the consumer stops iterating.
    func start<Reader: HAEventReader>(_ subscription: Subscription<Reader>) -> AsyncStream<HAFeed<Reader.Value>> {
        let (stream, feed) = AsyncStream<HAFeed<Reader.Value>>.makeStream(bufferingPolicy: .bufferingNewest(8))
        let key = UUID()
        users += 1
        followers[key] = Task { await self.follow(subscription, key: key, feed: feed) }
        feed.onTermination = { _ in Task { await self.unfollow(key) } }
        return stream
    }

    private func follow<Reader: HAEventReader>(
        _ subscription: Subscription<Reader>, key: UUID, feed: AsyncStream<HAFeed<Reader.Value>>.Continuation
    ) async {
        var backoff = backoff
        var refusals = 0
        while !Task.isCancelled {
            guard let server = await server() else { return signedOut(feed) }
            let socket = socket(for: server)
            feed.yield(.connecting)
            onEvent(.connecting)
            var problem: HALinkError
            do {
                let events = try await socket.subscribe(subscription.type, subscription.fields)
                down.remove(key)
                refusals = 0
                backoff.reset()
                onEvent(subscription.connected)
                var reader = Reader()
                for try await event in events {
                    let value: Reader.Value
                    do {
                        value = try reader.read(event)
                    } catch {
                        // Nothing more on this connection can be trusted.
                        await socket.disconnect()
                        throw error
                    }
                    feed.yield(.live(value))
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
            // HA answered, so the connection works: commands may still use it.
            if case .failed = problem { down.remove(key) } else { down.insert(key) }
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

    private func signedOut<Value>(_ feed: AsyncStream<HAFeed<Value>>.Continuation) {
        feed.yield(.signedOut)
        onEvent(.signedOut)
    }

    private func unfollow(_ key: UUID) async {
        guard let follower = followers.removeValue(forKey: key) else { return }
        follower.cancel()
        down.remove(key)
        // It may still wait for a handshake, which others can share: the socket
        // can close only after that.
        await follower.value
        users -= 1
        await closeIfUnused()
    }

    // MARK: Commands

    func command(_ type: String, _ fields: [String: JSONValue] = [:]) async throws -> JSONValue {
        guard let server = await server() else { throw HALinkError.signedOut }
        let socket = socket(for: server)
        if !down.isEmpty, await !socket.isConnected { throw HALinkError.offline }
        // Not a task group, which would wait for the handshake after the timeout.
        let (outcomes, outcome) = AsyncStream<Result<JSONValue, HALinkError>>.makeStream()
        users += 1
        let work = Task { outcome.yield(await self.run(type, fields, on: socket)) }
        let limit = commandTimeout
        let timer = Task {
            try await Task.sleep(nanoseconds: UInt64(limit * 1e9))
            outcome.yield(.failure(.timeout))
        }
        defer {
            work.cancel()
            timer.cancel()
        }
        for await first in outcomes { return try first.get() }
        // The caller was cancelled.
        throw HALinkError.unreachable
    }

    /// Runs to its end even when the caller has given up: a token refused
    /// after that is still expired, and the socket closes if unused.
    private func run(
        _ type: String, _ fields: [String: JSONValue], on socket: HAWebSocket
    ) async -> Result<JSONValue, HALinkError> {
        let outcome: Result<JSONValue, HALinkError>
        do {
            outcome = .success(try await socket.command(type, fields))
        } catch {
            outcome = .failure(await linkError(error))
        }
        users -= 1
        await closeIfUnused()
        return outcome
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
