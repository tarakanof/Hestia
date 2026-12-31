import Foundation

/// One open WebSocket carrying text messages. URLSession in the app, a fake
/// in tests.
public protocol WebSocketConnection: AnyObject, Sendable {
    func send(_ text: String) async throws
    /// The next text message; throws once the connection is closed or broken.
    func receive() async throws -> String
    func close()
}

public protocol WebSocketConnector: Sendable {
    func connect(to url: URL) async throws -> WebSocketConnection
}

public enum HAWebSocketError: Error, Equatable, Sendable {
    /// HA refused the access token.
    case authInvalid
    /// A message wasn't what the WebSocket API documents.
    case malformed
    /// The connection closed or broke before the answer came.
    case disconnected
    /// HA answered the command with an error, such as `unknown_command`,
    /// `not_found` or `unauthorized`.
    case failed(code: String)
}

/// A client for Home Assistant's WebSocket API
/// (https://developers.home-assistant.io/docs/api/websocket), shared by
/// everything in Hestia that talks to HA over a socket.
///
/// - `connect()` opens the socket and authenticates with the access token;
///   commands and subscriptions connect on their own when needed.
/// - `command(_:_:)` sends one command and returns its `result`.
/// - `subscribe(_:_:)` sends a subscribing command and streams its events.
///
/// While connected it sends a `ping` every `keepAlive` seconds; a `pong` that
/// doesn't come within `pingTimeout` closes the connection, so a socket that
/// died without closing (Wi-Fi gone, HA restarted) is noticed.
///
/// It never reconnects by itself: when the connection drops, waiting commands
/// throw `.disconnected` and subscriptions end with it. The next command opens
/// a new connection, so a caller that subscribes runs a loop that subscribes
/// again (see `HABackoff`).
public actor HAWebSocket {
    public nonisolated let server: HAServer
    private let url: URL
    private let connector: WebSocketConnector
    private let token: @Sendable () async throws -> String
    private let handshakeTimeout: TimeInterval
    private let keepAlive: TimeInterval?
    private let pingTimeout: TimeInterval

    private var connection: WebSocketConnection?
    private var opening: Task<WebSocketConnection, Error>?
    private var nextID = 1
    /// Messages for the open connection, sent one after another: HA refuses a
    /// command (`id_reuse`) that arrives after one with a higher ID.
    private var outbox: AsyncStream<String>.Continuation?
    private var waiting: [Int: AsyncThrowingStream<JSONValue, Error>.Continuation] = [:]
    private var subscriptions: [Int: AsyncThrowingStream<JSONValue, Error>.Continuation] = [:]
    /// Pings the open connection; cancelled when it closes.
    private var keeper: Task<Void, Never>?

    /// - Parameters:
    ///   - keepAlive: seconds between pings while connected; nil for none.
    ///   - token: a valid access token, such as `HASession.accessToken`.
    public init(
        server: HAServer,
        connector: WebSocketConnector,
        handshakeTimeout: TimeInterval = 15,
        keepAlive: TimeInterval? = 30,
        pingTimeout: TimeInterval = 10,
        token: @escaping @Sendable () async throws -> String
    ) {
        self.server = server
        self.connector = connector
        self.token = token
        self.handshakeTimeout = handshakeTimeout
        self.keepAlive = keepAlive
        self.pingTimeout = pingTimeout
        url = Self.socketURL(for: server)
    }

    public var isConnected: Bool { connection != nil }

    /// Opens and authenticates the connection, unless it is open already.
    public func connect() async throws {
        _ = try await open()
    }

    /// Closes the connection; waiting commands and subscriptions end.
    public func disconnect() {
        opening?.cancel()
        if let connection { dropped(connection) }
    }

    /// Sends a command and returns its result (`null` when it has none).
    public func command(_ type: String, _ fields: [String: JSONValue] = [:]) async throws -> JSONValue {
        let connection = try await open()
        let (_, answer) = try send(type, fields, on: connection)
        for try await result in answer { return result }
        throw HAWebSocketError.disconnected
    }

    /// Sends a subscribing command (`subscribe_events`, `subscribe_entities`,
    /// `mobile_app/push_notification_channel`, …) and streams its events'
    /// `event` objects. Stopping the iteration unsubscribes; a dropped
    /// connection ends the stream with `.disconnected`.
    public func subscribe(
        _ type: String, _ fields: [String: JSONValue] = [:]
    ) async throws -> AsyncThrowingStream<JSONValue, Error> {
        let connection = try await open()
        let (id, answer) = try send(type, fields, on: connection)
        let (events, sink) = AsyncThrowingStream<JSONValue, Error>.makeStream(bufferingPolicy: .unbounded)
        subscriptions[id] = sink
        do {
            for try await _ in answer { break }
        } catch {
            subscriptions[id] = nil
            sink.finish()
            throw error
        }
        sink.onTermination = { [weak self] _ in
            Task { await self?.ended(id, on: connection) }
        }
        return events
    }

    /// HA's `ping`; when no `pong` comes within `timeout` (default
    /// `pingTimeout`) the connection is taken as broken and closed, which ends
    /// every subscription.
    public func ping(timeout: TimeInterval? = nil) async throws {
        let timeout = timeout ?? pingTimeout
        let connection = try await open()
        let watchdog = Task { [weak self] in
            try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            await self?.timedOut(connection)
        }
        defer { watchdog.cancel() }
        _ = try await command("ping")
    }

    // MARK: - Connection

    private func open() async throws -> WebSocketConnection {
        if let connection { return connection }
        if let opening { return try await opening.value }
        let task = Task { try await self.handshake() }
        opening = task
        defer { opening = nil }
        return try await task.value
    }

    /// `auth_required` → `auth` → `auth_ok`; anything else fails closed.
    private func handshake() async throws -> WebSocketConnection {
        let connection = try await connector.connect(to: url)
        let timeout = handshakeTimeout
        // A server that never answers must not hold the caller forever.
        let watchdog = Task {
            try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            connection.close()
        }
        defer { watchdog.cancel() }
        do {
            let greeting = JSONValue(text: try await connection.receive())
            guard greeting?["type"]?.string == "auth_required" else { throw HAWebSocketError.malformed }
            let auth: JSONValue = ["type": "auth", "access_token": .string(try await token())]
            try await connection.send(auth.text)
            let answer = JSONValue(text: try await connection.receive())
            switch answer?["type"]?.string {
            case "auth_ok": break
            case "auth_invalid": throw HAWebSocketError.authInvalid
            default: throw HAWebSocketError.malformed
            }
            try Task.checkCancellation()
        } catch {
            connection.close()
            throw error
        }
        self.connection = connection
        nextID = 1
        let (messages, outbox) = AsyncStream<String>.makeStream()
        self.outbox = outbox
        Task { await self.write(messages, to: connection) }
        Task { await self.read(connection) }
        if let keepAlive {
            keeper = Task { [weak self] in await self?.keepAlive(connection, every: keepAlive) }
        }
        return connection
    }

    private func keepAlive(_ connection: WebSocketConnection, every interval: TimeInterval) async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            guard !Task.isCancelled, connection === self.connection else { return }
            // A missing pong closes the connection inside `ping`.
            do { try await ping() } catch { return }
        }
    }

    private func read(_ connection: WebSocketConnection) async {
        while true {
            let text: String
            do {
                text = try await connection.receive()
            } catch {
                dropped(connection)
                return
            }
            guard connection === self.connection else { return }
            // Not JSON: nothing on this connection can be trusted to line up
            // with the commands any more, so fail them all (fail closed).
            guard let message = JSONValue(text: text) else {
                dropped(connection)
                return
            }
            // With `coalesce_messages` HA sends several messages as one array.
            for item in message.array ?? [message] {
                handle(item)
            }
        }
    }

    private func handle(_ message: JSONValue) {
        guard let id = message["id"]?.int else { return }
        switch message["type"]?.string {
        case "result":
            guard let answer = waiting.removeValue(forKey: id) else { return }
            switch message["success"]?.bool {
            case true?:
                answer.yield(message["result"] ?? .null)
                answer.finish()
            case false?:
                let code = message["error"]?["code"]?.string ?? "unknown_error"
                answer.finish(throwing: HAWebSocketError.failed(code: code))
            case nil:
                answer.finish(throwing: HAWebSocketError.malformed)
            }
        case "pong":
            guard let answer = waiting.removeValue(forKey: id) else { return }
            answer.yield(.null)
            answer.finish()
        case "event":
            guard let event = message["event"] else { return }
            subscriptions[id]?.yield(event)
        default:
            return
        }
    }

    /// Numbers a command and queues it in one step, so commands go out in the
    /// order of their IDs. A connection that breaks fails the answer.
    private func send(
        _ type: String, _ fields: [String: JSONValue], on connection: WebSocketConnection
    ) throws -> (id: Int, answer: AsyncThrowingStream<JSONValue, Error>) {
        // The caller gave up while connecting: what it was told failed mustn't
        // happen after all.
        try Task.checkCancellation()
        // It broke before the caller got it.
        guard connection === self.connection, let outbox else { throw HAWebSocketError.disconnected }
        let id = nextID
        nextID += 1
        let (answer, sink) = AsyncThrowingStream<JSONValue, Error>.makeStream()
        waiting[id] = sink
        var message = fields
        message["type"] = .string(type)
        message["id"] = .number(Double(id))
        outbox.yield(JSONValue.object(message).text)
        return (id, answer)
    }

    /// Sends the outbox until the connection closes or breaks.
    private func write(_ messages: AsyncStream<String>, to connection: WebSocketConnection) async {
        for await message in messages {
            do {
                try await connection.send(message)
            } catch {
                dropped(connection)
                return
            }
        }
    }

    /// A subscriber stopped listening: tell HA, unless the connection is gone.
    private func ended(_ id: Int, on connection: WebSocketConnection) async {
        guard subscriptions.removeValue(forKey: id) != nil, connection === self.connection else { return }
        _ = try? await command("unsubscribe_events", ["subscription": .number(Double(id))])
    }

    private func timedOut(_ connection: WebSocketConnection) {
        guard connection === self.connection else { return }
        dropped(connection)
    }

    private func dropped(_ connection: WebSocketConnection) {
        guard connection === self.connection else { return }
        self.connection = nil
        keeper?.cancel()
        keeper = nil
        outbox?.finish()
        outbox = nil
        connection.close()
        let answers = waiting.values
        let streams = subscriptions.values
        waiting = [:]
        subscriptions = [:]
        for answer in answers { answer.finish(throwing: HAWebSocketError.disconnected) }
        for stream in streams { stream.finish(throwing: HAWebSocketError.disconnected) }
    }

    /// `ws://host:port/api/websocket`, or `wss://` for an HTTPS server.
    static func socketURL(for server: HAServer) -> URL {
        var parts = URLComponents(url: server.url(path: "/api/websocket"), resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        return parts.url!
    }
}

/// Waits between attempts to reconnect: 1, 2, 4 … seconds, at most `limit`.
/// Start again from the first delay once a connection has worked.
public struct HABackoff: Equatable, Sendable {
    public var first: TimeInterval
    public var limit: TimeInterval
    public private(set) var attempts = 0

    public init(first: TimeInterval = 1, limit: TimeInterval = 60) {
        self.first = first
        self.limit = limit
    }

    /// The delay before the next attempt.
    public mutating func next() -> TimeInterval {
        defer { attempts += 1 }
        return min(limit, first * pow(2, Double(min(attempts, 30))))
    }

    public mutating func reset() {
        attempts = 0
    }
}
