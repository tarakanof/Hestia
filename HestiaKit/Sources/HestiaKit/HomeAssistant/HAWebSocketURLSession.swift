import Foundation

/// WebSockets through `URLSessionWebSocketTask`, with no cookies or cache kept.
public struct URLSessionWebSocketConnector: WebSocketConnector {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        // URLSession also times out a WebSocket that receives nothing for this
        // long; HAWebSocket's keepalive pings well within it, and its own
        // watchdog bounds the handshake.
        config.timeoutIntervalForRequest = 120
        session = URLSession(configuration: config)
    }

    public func connect(to url: URL) async throws -> WebSocketConnection {
        let task = session.webSocketTask(with: url)
        // `get_states` on a large home is several megabytes; the default is 1 MB.
        task.maximumMessageSize = 32 * 1024 * 1024
        task.resume()
        return URLSessionWebSocket(task: task)
    }
}

final class URLSessionWebSocket: WebSocketConnection, @unchecked Sendable {
    // URLSessionWebSocketTask is thread-safe; it is the only state.
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(decoding: data, as: UTF8.self)
        @unknown default: throw URLError(.cannotParseResponse)
        }
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
