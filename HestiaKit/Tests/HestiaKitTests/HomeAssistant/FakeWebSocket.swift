import Foundation
@testable import HestiaKit

/// Plays Home Assistant's end of the WebSocket API. Each connection asks
/// `answer` what to reply to every message the client sends; the test can
/// also push messages itself and drop the connection.
final class FakeHAServer: WebSocketConnector, @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [FakeConnection] = []
    private var refuse = 0
    /// Replies to one client message; by default HA's auth handshake and an
    /// empty success for every command.
    var answer: @Sendable (JSONValue, FakeConnection) -> [JSONValue] = FakeHAServer.standard
    var token = "a1"
    /// How long sending one message takes: a slow one lets a later overtake it.
    var sendTime: @Sendable (JSONValue) -> TimeInterval = { _ in 0 }
    private(set) var urls: [URL] = []

    var connectionCount: Int { lock.withLock { connections.count } }
    var latest: FakeConnection? { lock.withLock { connections.last } }
    var all: [FakeConnection] { lock.withLock { connections } }

    /// The next `count` connection attempts fail, like an unreachable server.
    func refuseConnections(_ count: Int) {
        lock.withLock { refuse = count }
    }

    func connect(to url: URL) async throws -> WebSocketConnection {
        let refused = lock.withLock { () -> Bool in
            urls.append(url)
            guard refuse > 0 else { return false }
            refuse -= 1
            return true
        }
        if refused { throw URLError(.cannotConnectToHost) }
        let connection = FakeConnection(server: self)
        lock.withLock { connections.append(connection) }
        connection.push(["type": "auth_required", "ha_version": "2026.12.0"])
        return connection
    }

    static let standard: @Sendable (JSONValue, FakeConnection) -> [JSONValue] = { message, connection in
        switch message["type"]?.string {
        case "auth":
            if message["access_token"]?.string == connection.server.token {
                return [["type": "auth_ok", "ha_version": "2026.12.0"]]
            }
            return [["type": "auth_invalid", "message": "Invalid access token or password"]]
        case "ping":
            return [["id": message["id"] ?? nil, "type": "pong"]]
        default:
            return [["id": message["id"] ?? nil, "type": "result", "success": true, "result": nil]]
        }
    }
}

final class FakeConnection: WebSocketConnection, @unchecked Sendable {
    let server: FakeHAServer
    private let lock = NSLock()
    private var inbox: [Result<String, Error>] = []
    private var waiting: CheckedContinuation<String, Error>?
    private(set) var sent: [JSONValue] = []
    private(set) var closed = false
    private var lastID = 0

    init(server: FakeHAServer) {
        self.server = server
    }

    var sentTypes: [String] { lock.withLock { sent.compactMap { $0["type"]?.string } } }
    var sentMessages: [JSONValue] { lock.withLock { sent } }
    var isClosed: Bool { lock.withLock { closed } }

    func send(_ text: String) async throws {
        guard let message = JSONValue(text: text) else { throw URLError(.cannotParseResponse) }
        let time = server.sendTime(message)
        if time > 0 { try await Task.sleep(nanoseconds: UInt64(time * 1e9)) }
        let (isClosed, reused) = lock.withLock { () -> (Bool, Bool) in
            sent.append(message)
            guard let id = message["id"]?.int else { return (closed, false) }
            defer { lastID = max(lastID, id) }
            return (closed, id <= lastID)
        }
        if isClosed { throw URLError(.networkConnectionLost) }
        // HA refuses an ID that isn't higher than the one before.
        if reused {
            push(["id": message["id"] ?? nil, "type": "result", "success": false,
                  "error": ["code": "id_reuse", "message": "Identifier values have to increase."]])
            return
        }
        for reply in server.answer(message, self) { push(reply) }
    }

    func receive() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let next = lock.withLock { () -> Result<String, Error>? in
                if !inbox.isEmpty { return inbox.removeFirst() }
                if closed { return .failure(URLError(.networkConnectionLost)) }
                waiting = continuation
                return nil
            }
            if let next { continuation.resume(with: next) }
        }
    }

    func close() {
        drop()
    }

    /// Sends a message from the server.
    func push(_ message: JSONValue) {
        deliver(.success(message.text))
    }

    func pushText(_ text: String) {
        deliver(.success(text))
    }

    /// The connection breaks, like Wi-Fi going away.
    func drop() {
        let waiter = lock.withLock { () -> CheckedContinuation<String, Error>? in
            closed = true
            defer { waiting = nil }
            return waiting
        }
        waiter?.resume(throwing: URLError(.networkConnectionLost))
    }

    private func deliver(_ item: Result<String, Error>) {
        let waiter = lock.withLock { () -> CheckedContinuation<String, Error>? in
            guard !closed else { return nil }
            if let waiting {
                self.waiting = nil
                return waiting
            }
            inbox.append(item)
            return nil
        }
        waiter?.resume(with: item)
    }
}
