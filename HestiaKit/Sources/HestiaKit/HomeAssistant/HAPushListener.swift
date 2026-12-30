import Foundation

/// Receives the notifications Home Assistant sends to the panel's mobile_app
/// device over the local push channel, a WebSocket subscription that needs no
/// Apple push certificates while Hestia is open
/// (https://developers.home-assistant.io/docs/api/native-app-integration/notifications).
///
/// It keeps the channel open: subscribes, and subscribes again with a growing
/// delay after a drop (`HAWebSocket`'s pings notice a dead connection). Only Hestia's own signed-in HA can reach it: the socket is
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
        /// HA refused a renewed token as well: the listener has stopped.
        case refused
    }

    private let registration: @Sendable () async -> HARegistration?
    private let makeSocket: @Sendable (HAServer) -> HAWebSocket
    private let tokenRejected: @Sendable (HAServer) async -> Void
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private var socket: HAWebSocket?
    /// The registration whose channel was last asked for.
    private var followed: HARegistration?

    /// - Parameters:
    ///   - registration: the current mobile_app registration, nil while there is none.
    ///   - makeSocket: a WebSocket client for a server, authenticated with the
    ///     panel's token.
    ///   - tokenRejected: this server refused the token, such as
    ///     `HASession.expireAccessToken(for:)`, so the next try renews it.
    public init(
        registration: @escaping @Sendable () async -> HARegistration?,
        makeSocket: @escaping @Sendable (HAServer) -> HAWebSocket,
        tokenRejected: @escaping @Sendable (HAServer) async -> Void = { _ in },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    ) {
        self.registration = registration
        self.makeSocket = makeSocket
        self.tokenRejected = tokenRejected
        self.sleep = sleep
    }

    /// The panel's channel: the device's webhook, and the session's token for
    /// the server of that webhook only. Until the device has registered after
    /// a new sign-in, its webhook may still be another server's.
    public init(
        device: HAPanelDevice, session: HASession, connector: WebSocketConnector,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    ) {
        self.init(
            registration: { await device.currentRegistration },
            makeSocket: { server in
                HAWebSocket(server: server, connector: connector) { try await session.accessToken(for: server) }
            },
            tokenRejected: { await session.expireAccessToken(for: $0) },
            sleep: sleep
        )
    }

    /// The panel has a new webhook: HA keeps the old one's channel open, but
    /// sends nothing on it, so close it and subscribe with the new one.
    public func registrationChanged() async {
        let current = await registration()
        guard let followed, followed != current else { return }
        await socket?.disconnect()
    }

    /// Listens until the task is cancelled, or HA refuses the token twice in
    /// a row, then closes the socket. HA counts every refusal as a failed
    /// login and may ban the panel's address.
    public func run(_ handle: @escaping @Sendable (Event) async -> Void) async {
        var backoff = HABackoff(first: 1, limit: 60)
        var refusals = 0
        while !Task.isCancelled {
            if let registration = await registration() {
                let outcome = await listen(registration, handle: handle, backoff: &backoff, refusals: &refusals)
                if Task.isCancelled { break }
                await handle(outcome)
                if outcome == .refused { break }
            }
            do { try await sleep(backoff.next()) } catch { break }
        }
        await socket?.disconnect()
        socket = nil
    }

    /// One subscription, until it ends; returns why it ended.
    private func listen(
        _ registration: HARegistration, handle: @Sendable (Event) async -> Void,
        backoff: inout HABackoff, refusals: inout Int
    ) async -> Event {
        let socket = socket(for: registration.server)
        followed = registration
        let webhookID = JSONValue.string(registration.webhookID)
        do {
            let events = try await socket.subscribe(
                "mobile_app/push_notification_channel",
                ["webhook_id": webhookID, "support_confirm": true]
            )
            refusals = 0
            // Registered again while the channel was opening.
            guard await self.registration() == registration else {
                await socket.disconnect()
                return .dropped
            }
            backoff.reset()
            await handle(.connected)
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
        } catch HAWebSocketError.authInvalid {
            await tokenRejected(registration.server)
            refusals += 1
            return refusals < 2 ? .dropped : .refused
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
