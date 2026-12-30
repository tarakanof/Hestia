import Foundation

/// The panel as a Home Assistant mobile_app device: registers once, keeps the
/// registration, and reports the panel's readings through the webhook.
///
/// Readings go out when they change, at most once per `throttle`; failed
/// sends are retried with a growing delay, and `resend()` (after the link comes
/// back) sends everything again. When HA deleted the registration (410), it
/// registers again. Being signed out stops it until `start()`.
public actor HAPanelDevice {
    public enum Status: Equatable, Sendable {
        /// Not signed in, or nothing to report yet.
        case off
        case registering
        /// HA has the current readings.
        case reporting
        /// The last attempt failed; it is retried.
        case problem(Problem)
    }

    public enum Problem: Equatable, Sendable {
        case unreachable
        /// The mobile_app integration isn't loaded in HA.
        case notLoaded
        case refused
        case serverError
        case malformed
        /// The registration couldn't be kept in the Keychain.
        case storage
    }

    private let session: HASession
    private let transport: HTTPTransport
    private let store: HARegistrationStore
    private let info: HADeviceInfo
    private let localPush: Bool
    private let throttle: TimeInterval
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let onStatus: @Sendable (Status) -> Void
    private let onSent: @Sendable (PanelReadings) -> Void
    private let onRegistered: @Sendable () -> Void

    private var registration: HARegistration?
    private var latest: PanelReadings?
    /// What HA has.
    private var sent: PanelReadings?
    private var sensorsRegistered = false
    private var registrationUpdated = false
    private var lastAttempt: Date?
    private var backoff = HABackoff(first: 5, limit: 300)
    private var worker: Task<Void, Never>?
    private var generation = 0
    private var waitingToRetry = false

    public private(set) var status = Status.off {
        didSet { if status != oldValue { onStatus(status) } }
    }

    /// - Parameter onRegistered: HA gave the panel a new webhook ID, such as
    ///   for `HAPushListener.registrationChanged`.
    public init(
        session: HASession,
        transport: HTTPTransport,
        store: HARegistrationStore,
        info: HADeviceInfo,
        localPush: Bool = false,
        throttle: TimeInterval = 5,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
        onStatus: @escaping @Sendable (Status) -> Void = { _ in },
        onSent: @escaping @Sendable (PanelReadings) -> Void = { _ in },
        onRegistered: @escaping @Sendable () -> Void = {}
    ) {
        self.session = session
        self.transport = transport
        self.store = store
        self.info = info
        self.localPush = localPush
        self.throttle = throttle
        self.now = now
        self.sleep = sleep
        self.onStatus = onStatus
        self.onSent = onSent
        self.onRegistered = onRegistered
        registration = try? store.load()
    }

    /// The registration in use, for the push channel's webhook ID.
    public var currentRegistration: HARegistration? { registration }

    /// The panel's latest readings; sent when they differ from what HA has.
    public func report(_ readings: PanelReadings) {
        guard readings != latest else { return }
        latest = readings
        kick()
    }

    /// Registers (when needed) and sends the readings: after signing in, and
    /// at launch.
    public func start() {
        registrationUpdated = false
        kick(now: true)
    }

    /// Sends every sensor again: the link came back after a drop.
    public func resend() {
        sensorsRegistered = false
        kick(now: true)
    }

    /// HA no longer accepts the registration (the push channel's webhook is
    /// unknown or another user's): make a new one.
    public func registerAgain() {
        if registration != nil {
            self.registration = nil
            sensorsRegistered = false
            try? store.clear()
        }
        kick(now: true)
    }

    /// Sign Out: stops reporting and forgets the registration. The device
    /// stays in HA (its owner removes it there); signing in again updates it.
    public func forget() throws {
        stop()
        registration = nil
        sent = nil
        sensorsRegistered = false
        registrationUpdated = false
        status = .off
        do {
            try store.clear()
        } catch {
            throw HAMobileAppError.storage
        }
    }

    /// Waits until nothing is left to send or retry (for tests).
    public func idle() async {
        while let worker { await worker.value }
    }

    // MARK: - Sending

    private var hasWork: Bool {
        guard let latest else { return false }
        return registration == nil || !registrationUpdated || !sensorsRegistered || latest != sent
    }

    /// Starts the worker, or wakes it from a retry wait when `now`.
    private func kick(now: Bool = false) {
        if worker != nil {
            guard now, waitingToRetry else { return }
            stop()
        }
        generation += 1
        let mine = generation
        worker = Task { await self.run(mine) }
    }

    private func stop() {
        worker?.cancel()
        worker = nil
        waitingToRetry = false
    }

    private enum Stop: Error { case signedOut }

    private func run(_ mine: Int) async {
        var retriedGone = false
        while hasWork, !Task.isCancelled {
            if let lastAttempt {
                // Never longer than the throttle, should the clock be set back.
                let wait = min(throttle, lastAttempt.addingTimeInterval(throttle).timeIntervalSince(now()))
                if wait > 0 {
                    do { try await sleep(wait) } catch { break }
                }
            }
            guard !Task.isCancelled else { break }
            lastAttempt = now()
            do {
                try await sync()
                backoff.reset()
                retriedGone = false
            } catch Stop.signedOut {
                // Nothing was sent: the first send after signing in goes out at once.
                lastAttempt = nil
                status = .off
                break
            } catch HAMobileAppError.gone where !retriedGone {
                // Registering again right away; a second 410 waits like any failure.
                retriedGone = true
                lastAttempt = nil
            } catch {
                if Task.isCancelled { break }
                status = .problem(Self.problem(for: error))
                waitingToRetry = true
                do { try await sleep(backoff.next()) } catch { break }
                waitingToRetry = false
            }
        }
        if mine == generation {
            worker = nil
            waitingToRetry = false
        }
    }

    private func sync() async throws {
        guard let server = await session.server else { throw Stop.signedOut }
        guard let readings = latest else { return }
        if registration?.server != server {
            registration = nil
        }
        let registration: HARegistration
        if let current = self.registration {
            registration = current
        } else {
            status = .registering
            registration = try await register(server)
        }
        if !registrationUpdated {
            let data = try await post(HAMobileApp.updateRegistration(info, localPush: localPush), to: registration)
            // HA answers with the registration it now holds.
            guard JSONValue(data: data)?["device_name"]?.string != nil else { throw HAMobileAppError.malformedResponse }
            registrationUpdated = true
        }
        if !sensorsRegistered {
            for message in HAPanelSensors.registrations(readings) {
                let data = try await post(message, to: registration)
                guard JSONValue(data: data)?["success"]?.bool == true else { throw HAMobileAppError.malformedResponse }
            }
            sensorsRegistered = true
            sent = readings
            onSent(readings)
        } else if readings != sent {
            let data = try await post(HAPanelSensors.update(readings), to: registration)
            switch try HAPanelSensors.outcome(of: data) {
            case .updated:
                sent = readings
                onSent(readings)
            case .needsRegistration: sensorsRegistered = false
            }
        }
        if !hasWork { status = .reporting }
    }

    private func register(_ server: HAServer) async throws -> HARegistration {
        let body = HAMobileApp.registrationBody(info, localPush: localPush).data
        let (data, http): (Data, HTTPURLResponse)
        do {
            (data, http) = try await session.send(path: HAMobileApp.registrationPath, method: "POST", body: body)
        } catch HAAuthError.signedOut {
            throw Stop.signedOut
        }
        let made = try HAMobileApp.registration(from: data, response: http, server: server)
        do {
            try store.save(made)
        } catch {
            throw HAMobileAppError.storage
        }
        registration = made
        sensorsRegistered = false
        // A new registration carries the current versions already.
        registrationUpdated = true
        onRegistered()
        return made
    }

    private func post(_ message: JSONValue, to registration: HARegistration) async throws -> Data {
        let (data, http) = try await transport.data(for: HAMobileApp.webhookRequest(registration, message))
        // HA answers an empty 200 for an unknown webhook, and for a deleted
        // registration until it restarts (410 after). Every message Hestia
        // sends has a non-empty answer, so an empty one means the same as 410.
        let empty = JSONValue(data: data).map { $0 == .object([:]) } ?? data.isEmpty
        switch http.statusCode {
        case 200 where !empty, 201: return data
        case 200, 410:
            // Deleted in HA: forget it and register again.
            if self.registration == registration {
                self.registration = nil
                sensorsRegistered = false
                try? store.clear()
            }
            throw HAMobileAppError.gone
        case 404: throw HAMobileAppError.notLoaded
        default: throw HAMobileAppError.server(http.statusCode)
        }
    }

    private static func problem(for error: Error) -> Problem {
        switch error {
        case let error as HAMobileAppError:
            switch error {
            case .notLoaded: .notLoaded
            case .refused: .refused
            case .server, .gone: .serverError
            case .malformedResponse: .malformed
            case .storage: .storage
            }
        case let error as HAAuthError:
            switch error {
            case .rejected, .stateMismatch, .signedOut: .refused
            case .server: .serverError
            case .malformedResponse: .malformed
            case .storage: .storage
            }
        default: .unreachable
        }
    }
}
