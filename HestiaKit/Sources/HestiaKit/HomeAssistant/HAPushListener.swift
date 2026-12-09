import Foundation

/// Receives the notifications Home Assistant sends to the panel's mobile_app
/// device over the local push channel, a WebSocket subscription that needs no
/// Apple push certificates while Hestia is open
/// (https://developers.home-assistant.io/docs/api/native-app-integration/notifications).
///
/// It keeps the channel open: subscribes, sends a `ping` every `heartbeat`
/// to notice a dead connection, and subscribes again with a growing delay
/// after a drop. Only Hestia's own signed-in HA can reach it: the socket is
/// authenticated with the panel's token, and HA checks the webhook belongs to
/// that user.
public actor HAPushListener {
    public enum Event: Equatable, Sendable {
        /// The channel is open (again).
        case connected
        case command(PanelCommand)
        /// A notification that isn't a valid command or banner.
        case ignored
        /// HA doesn't know the webhook (`not_found`) or it isn't this user's:
        /// the registration must be made again.
        case rejected
        /// The channel closed; it is opened again after a delay.
        case dropped
    }

    private let registration: @Sendable () async -> HARegistration?
    private let makeSocket: @Sendable (HAServer) -> HAWebSocket
    private let heartbeat: TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private var socket: HAWebSocket?

    /// - Parameters:
    ///   - registration: the current mobile_app registration, nil while there is none.
    ///   - makeSocket: a WebSocket client for a server, authenticated with the
    ///     panel's token.
    public init(
        registration: @escaping @Sendable () async -> HARegistration?,
        makeSocket: @escaping @Sendable (HAServer) -> HAWebSocket,
        heartbeat: TimeInterval = 30,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    ) {
        self.registration = registration
        self.makeSocket = makeSocket
        self.heartbeat = heartbeat
        self.sleep = sleep
    }

    /// Listens until the task is cancelled, then closes the socket.
    public func run(_ handle: @escaping @Sendable (Event) async -> Void) async {
        var backoff = HABackoff(first: 1, limit: 60)
        while !Task.isCancelled {
            if let registration = await registration() {
                let outcome = await listen(registration, handle: handle, backoff: &backoff)
                if Task.isCancelled { break }
                await handle(outcome)
            }
            do { try await sleep(backoff.next()) } catch { break }
        }
        await socket?.disconnect()
        socket = nil
    }

    /// One subscription, until it ends; returns why it ended.
    private func listen(
        _ registration: HARegistration, handle: @Sendable (Event) async -> Void, backoff: inout HABackoff
    ) async -> Event {
        let socket = socket(for: registration.server)
        let webhookID = JSONValue.string(registration.webhookID)
        do {
            let events = try await socket.subscribe(
                "mobile_app/push_notification_channel",
                ["webhook_id": webhookID, "support_confirm": true]
            )
            backoff.reset()
            await handle(.connected)
            let heartbeat = heartbeat
            let sleep = sleep
            let beat = Task {
                while !Task.isCancelled {
                    try await sleep(heartbeat)
                    try await socket.ping()
                }
            }
            defer { beat.cancel() }
            for try await event in events {
                if let confirmID = event["hass_confirm_id"]?.string {
                    // Otherwise HA tries its cloud push after 10 s, which fails.
                    _ = try? await socket.command(
                        "mobile_app/push_notification_confirm",
                        ["webhook_id": webhookID, "confirm_id": .string(confirmID)]
                    )
                }
                await handle(PanelCommand(event: event).map(Event.command) ?? .ignored)
            }
            return .dropped
        } catch HAWebSocketError.failed(let code) where code == "not_found" || code == "unauthorized" {
            return .rejected
        } catch {
            return .dropped
        }
    }

    /// One socket per server; a new server (signed in elsewhere) gets a new one.
    private func socket(for server: HAServer) -> HAWebSocket {
        if let socket, socket.server == server { return socket }
        if let old = socket { Task { await old.disconnect() } }
        let made = makeSocket(server)
        socket = made
        return made
    }
}
