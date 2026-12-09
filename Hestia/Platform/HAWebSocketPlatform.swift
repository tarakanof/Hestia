import Foundation
import HestiaKit

/// Home Assistant's WebSocket through `URLSessionWebSocketTask`, with no
/// cookies or cache kept.
struct URLSessionWebSocketConnector: HAWebSocketConnector {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    func connect(to url: URL) -> HAWebSocketConnection {
        let task = Self.session.webSocketTask(with: url)
        // `get_states` on a large Home Assistant runs past the 1 MB default.
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        return URLSessionWebSocketConnection(task: task)
    }
}

/// One WebSocket. A `receive` waiting when the socket is closed doesn't end
/// by itself (the task's receive isn't called back after `cancel`), so
/// `close` ends it.
final class URLSessionWebSocketConnection: HAWebSocketConnection, @unchecked Sendable {
    struct Closed: Error {}

    private let task: URLSessionWebSocketTask
    private let lock = NSLock()
    private var closed = false
    private var waiting: CheckedContinuation<String, Error>?

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func receive() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let isClosed = lock.withLock {
                if !closed { waiting = continuation }
                return closed
            }
            if isClosed { return continuation.resume(throwing: Closed()) }
            task.receive { result in
                guard let waiting = self.lock.withLock({ () -> CheckedContinuation<String, Error>? in
                    defer { self.waiting = nil }
                    return self.waiting
                }) else { return }
                switch result {
                case .success(.string(let text)):
                    waiting.resume(returning: text)
                case .success(.data(let data)):
                    if let text = String(data: data, encoding: .utf8) {
                        waiting.resume(returning: text)
                    } else {
                        waiting.resume(throwing: HALinkError.malformed)
                    }
                case .success:
                    waiting.resume(throwing: HALinkError.malformed)
                case .failure(let error):
                    waiting.resume(throwing: error)
                }
            }
        }
    }

    func close() {
        let waiter = lock.withLock { () -> CheckedContinuation<String, Error>? in
            closed = true
            defer { waiting = nil }
            return waiting
        }
        waiter?.resume(throwing: Closed())
        task.cancel(with: .goingAway, reason: nil)
    }
}
