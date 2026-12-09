import Foundation

/// What the Home Assistant screen needs from HA: the list of entities, a live
/// feed of the chosen ones, and service calls. The WebSocket client implements
/// it; tests and simulator checks use fakes.
public protocol HAEntityLink: Sendable {
    /// Every entity HA has (`get_states`).
    func states() async throws -> [HAEntityState]
    /// The chosen entities' states as they change, and the link's condition.
    /// Ends the subscription when the consumer stops iterating.
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed>
    func callService(_ call: HAServiceCall) async throws
}

/// One update of a subscription.
public enum HAEntityFeed: Equatable, Sendable {
    /// Connecting, or waiting for the first states.
    case connecting
    /// The subscribed entities HA knows, by entity ID.
    case live([String: HAEntityState])
    /// The link is down; it tries again by itself.
    case offline(HALinkError)
    /// Not signed in; subscribe again after signing in.
    case signedOut
}

/// The server and its access token; `HASession` in the app.
public protocol HATokenProvider: Sendable {
    var server: HAServer? { get async }
    func accessToken() async throws -> String
    /// A new access token, after HA refused the current one.
    func renewAccessToken() async throws -> String
}

extension HASession: HATokenProvider {}

/// A text WebSocket: `URLSessionWebSocketTask` in the app, a fake in tests.
public protocol HAWebSocketConnection: Sendable {
    func send(_ text: String) async throws
    /// The next text message; throws once the connection is lost.
    func receive() async throws -> String
    /// Closes the connection; a `receive` waiting meanwhile must throw.
    func close()
}

public protocol HAWebSocketConnector: Sendable {
    func connect(to url: URL) -> HAWebSocketConnection
}

/// Home Assistant's WebSocket API (https://developers.home-assistant.io/docs/api/websocket):
/// signs in with the access token, follows entities with `subscribe_entities`,
/// calls services, pings a quiet connection, and reconnects with backoff.
///
/// It connects while someone uses it (a subscription or a command) and closes
/// once nobody does. Any malformed message closes the connection (fail closed);
/// it then connects again.
public actor HAWebSocketClient: HAEntityLink {
    public struct Options: Sendable {
        /// Ping after this long without a message; nil turns pings off.
        public var pingInterval: TimeInterval?
        /// How long a command, or signing in, may take.
        public var commandTimeout: TimeInterval
        /// Waits between tries; the last one repeats.
        public var backoff: [TimeInterval]

        public init(
            pingInterval: TimeInterval? = 30, commandTimeout: TimeInterval = 10,
            backoff: [TimeInterval] = [1, 2, 4, 8, 16, 30]
        ) {
            self.pingInterval = pingInterval
            self.commandTimeout = commandTimeout
            self.backoff = backoff
        }
    }

    /// For the app's log: the link's condition, with no entity data.
    public enum Event: Sendable {
        case connecting
        case connected(entities: Int)
        case offline(HALinkError)
        case signedOut
        case closed
    }

    private enum Phase: Equatable {
        case idle, connecting, live, offline(HALinkError), signedOut
    }

    private struct Subscription {
        let entityIDs: [String]
        let feed: AsyncStream<HAEntityFeed>.Continuation
        /// The `subscribe_entities` message ID on the current connection.
        var messageID: Int?
        var states = HAEntityStates()
    }

    private let access: HATokenProvider
    private let connector: HAWebSocketConnector
    private let options: Options
    private let wait: @Sendable (TimeInterval) async throws -> Void
    private let onEvent: @Sendable (Event) -> Void

    private var running = false
    private var phase = Phase.idle
    private var socket: HAWebSocketConnection?
    private var users = 0
    private var lastID = 0
    private var heard = false
    /// The current connection was closed because nobody used it.
    private var closedUnused = false
    /// The current connection got past the auth phase.
    private var signedIn = false
    /// HA refused the last token: the next try renews it first, even when
    /// that try comes in a later run.
    private var renewToken = false
    private var replies: [Int: CheckedContinuation<HAJSON, Error>] = [:]
    private var waiting: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var subscriptions: [UUID: Subscription] = [:]

    public init(
        access: HATokenProvider,
        connector: HAWebSocketConnector,
        options: Options = .init(),
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1e9)) },
        onEvent: @escaping @Sendable (Event) -> Void = { _ in }
    ) {
        self.access = access
        self.connector = connector
        self.options = options
        wait = sleep
        self.onEvent = onEvent
    }

    // MARK: HAEntityLink

    public func states() async throws -> [HAEntityState] {
        try HAEntityState.list(from: await command { HAOutbound.getStates(id: $0) })
    }

    public func callService(_ call: HAServiceCall) async throws {
        _ = try await command { HAOutbound.callService(id: $0, call) }
    }

    public func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        var feed: AsyncStream<HAEntityFeed>.Continuation!
        let stream = AsyncStream<HAEntityFeed>(bufferingPolicy: .bufferingNewest(8)) { feed = $0 }
        let ids = HAButtonList(ids: entityIDs).ids
        // An empty `entity_ids` would follow every entity HA has.
        guard !ids.isEmpty else {
            feed.yield(.live([:]))
            return stream
        }
        let key = UUID()
        subscriptions[key] = Subscription(entityIDs: ids, feed: feed)
        users += 1
        feed.onTermination = { _ in Task { await self.unsubscribe(key) } }
        switch phase {
        case .offline(let problem): feed.yield(.offline(problem))
        case .signedOut where running: feed.yield(.signedOut)
        case .live, .connecting: feed.yield(.connecting)
        default: break
        }
        if phase == .live, let socket { try? await sendSubscribe(key, on: socket) }
        start()
        return stream
    }

    // MARK: Connection

    private func start() {
        guard !running else { return }
        running = true
        Task { await self.run() }
    }

    /// Connects, serves the connection until it ends, waits, and tries again,
    /// while anyone uses the link.
    private func run() async {
        var tries = 0
        // Checks the sign-in afresh, and tells everyone again if it's still gone.
        if phase == .signedOut { phase = .idle }
        while users > 0 {
            guard let server = await access.server else { return stopSignedOut() }
            enter(.connecting)
            let problem: HALinkError
            var wasLive = false
            do {
                let token = try await renewToken ? access.renewAccessToken() : access.accessToken()
                renewToken = false
                (problem, wasLive) = await serve(HAOutbound.url(for: server), token: token)
            } catch HAAuthError.signedOut {
                return stopSignedOut()
            } catch {
                problem = .unreachable
            }
            guard users > 0 else { break }
            if closedUnused {
                // Someone came back while the unused connection closed.
                tries = 0
                continue
            }
            if wasLive { tries = 0 }
            if problem == .refused { renewToken = true }
            enter(.offline(problem))
            try? await wait(options.backoff[min(tries, options.backoff.count - 1)])
            tries += 1
        }
        running = false
        phase = .idle
        onEvent(.closed)
    }

    /// One connection, from the auth phase until it ends; returns why it ended.
    private func serve(_ url: URL, token: String) async -> (HALinkError, Bool) {
        let socket = connector.connect(to: url)
        self.socket = socket
        heard = false
        closedUnused = false
        signedIn = false
        let timeout = options.commandTimeout
        let interval = options.pingInterval
        let problem = await withTaskGroup(of: HALinkError?.self) { group in
            group.addTask { await self.read(socket, token: token) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1e9))
                return await self.signedIn || Task.isCancelled ? nil : .timeout
            }
            if let interval {
                group.addTask { await self.keepAlive(socket, every: interval) }
            }
            var first = HALinkError.unreachable
            for await result in group {
                if let result { first = result; break }
            }
            // Unblocks the reader; the others end on cancellation.
            socket.close()
            group.cancelAll()
            return first
        }
        let wasLive = signedIn
        self.socket = nil
        for reply in replies.values { reply.resume(throwing: HALinkError.offline) }
        replies = [:]
        if !closedUnused { failWaiting(.offline) }
        for key in subscriptions.keys {
            subscriptions[key]?.messageID = nil
            subscriptions[key]?.states = HAEntityStates()
        }
        return (problem == .timeout ? .unreachable : problem, wasLive)
    }

    private func read(_ socket: HAWebSocketConnection, token: String) async -> HALinkError? {
        do {
            guard try HAInbound(await socket.receive()) == .authRequired else { return .malformed }
            try await socket.send(HAOutbound.auth(token: token))
            switch try HAInbound(await socket.receive()) {
            case .authOK: break
            case .authInvalid: return .refused
            default: return .malformed
            }
            signedIn = true
            phase = .live
            onEvent(.connected(entities: subscriptions.values.reduce(0) { $0 + $1.entityIDs.count }))
            for (key, _) in waiting { waiting[key]?.resume() }
            waiting = [:]
            for key in subscriptions.keys { try await sendSubscribe(key, on: socket) }
            while true {
                let text = try await socket.receive()
                heard = true
                try handle(HAInbound(text))
            }
        } catch let problem as HALinkError {
            return problem
        } catch {
            return .unreachable
        }
    }

    private func handle(_ message: HAInbound) throws {
        switch message {
        case .result(let id, let outcome):
            if let reply = replies.removeValue(forKey: id) {
                switch outcome {
                case .success(let result): reply.resume(returning: result)
                case .failure(let code): reply.resume(throwing: HALinkError.failed(code: code))
                }
            } else if case .failure(let code) = outcome,
                      subscriptions.values.contains(where: { $0.messageID == id }) {
                // HA refused a subscription: no feed for it on this connection.
                throw HALinkError.failed(code: code)
            }
        case .event(let id, let event):
            guard let key = subscriptions.first(where: { $0.value.messageID == id })?.key else { return }
            try subscriptions[key]?.states.apply(event)
            if let subscription = subscriptions[key] {
                subscription.feed.yield(.live(subscription.states.all))
            }
        case .pong, .other:
            break
        case .authRequired, .authOK, .authInvalid:
            throw HALinkError.malformed
        }
    }

    /// Pings after a quiet interval; a second quiet interval means the
    /// connection is dead.
    private func keepAlive(_ socket: HAWebSocketConnection, every interval: TimeInterval) async -> HALinkError? {
        var pinged = false
        while true {
            do { try await wait(interval) } catch { return nil }
            if Task.isCancelled { return nil }
            if heard {
                heard = false
                pinged = false
                continue
            }
            if pinged { return .unreachable }
            pinged = true
            do { try await socket.send(HAOutbound.ping(id: nextID())) } catch { return .unreachable }
        }
    }

    private func enter(_ next: Phase) {
        guard next != phase else { return }
        phase = next
        let update: HAEntityFeed
        switch next {
        case .connecting:
            update = .connecting
            onEvent(.connecting)
        case .offline(let problem):
            update = .offline(problem)
            onEvent(.offline(problem))
        case .signedOut:
            update = .signedOut
            onEvent(.signedOut)
        case .idle, .live:
            return
        }
        for subscription in subscriptions.values { subscription.feed.yield(update) }
    }

    private func stopSignedOut() {
        enter(.signedOut)
        failWaiting(.signedOut)
        running = false
    }

    private func failWaiting(_ problem: HALinkError) {
        for waiter in waiting.values { waiter.resume(throwing: problem) }
        waiting = [:]
    }

    // MARK: Commands

    private func nextID() -> Int {
        lastID += 1
        return lastID
    }

    private func sendSubscribe(_ key: UUID, on socket: HAWebSocketConnection) async throws {
        guard let subscription = subscriptions[key], subscription.messageID == nil else { return }
        let id = nextID()
        subscriptions[key]?.messageID = id
        try await socket.send(HAOutbound.subscribeEntities(id: id, subscription.entityIDs))
    }

    private func unsubscribe(_ key: UUID) async {
        guard let subscription = subscriptions.removeValue(forKey: key) else { return }
        users -= 1
        if users > 0, let id = subscription.messageID, let socket {
            try? await socket.send(HAOutbound.unsubscribe(id: nextID(), subscription: id))
        }
        closeIfUnused()
    }

    /// Sends one command once the link is up and waits for its result.
    private func command(_ message: @escaping @Sendable (Int) -> String) async throws -> HAJSON {
        users += 1
        defer {
            users -= 1
            closeIfUnused()
        }
        try await untilLive()
        guard let socket else { throw HALinkError.offline }
        let id = nextID()
        let timeout = options.commandTimeout
        return try await withCheckedThrowingContinuation { reply in
            replies[id] = reply
            Task {
                do {
                    try await socket.send(message(id))
                } catch {
                    self.answer(id, with: .offline)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1e9))
                self.answer(id, with: .timeout)
            }
        }
    }

    private func answer(_ id: Int, with problem: HALinkError) {
        replies.removeValue(forKey: id)?.resume(throwing: problem)
    }

    /// Returns once signed in to HA; fails at once while the link is down
    /// between tries, so a tap on a greyed button doesn't hang.
    private func untilLive() async throws {
        switch phase {
        case .live: return
        case .offline where running: throw HALinkError.offline
        default: break
        }
        let key = UUID()
        let timeout = options.commandTimeout
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            waiting[key] = ready
            start()
            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1e9))
                self.waiting.removeValue(forKey: key)?.resume(throwing: HALinkError.timeout)
            }
        }
    }

    private func closeIfUnused() {
        guard users == 0, let socket else { return }
        // Ends the connection; `run` sees nobody needs it and stops, or
        // connects again for whoever came meanwhile.
        closedUnused = true
        self.socket = nil
        if phase == .live { phase = .idle }
        socket.close()
    }
}
