import Foundation
import HestiaKit

/// Opens HA's login page and returns the redirect it ends on. The app uses
/// `ASWebAuthenticationSession`; tests play the page.
@MainActor
protocol WebSignIn {
    func signIn(at url: URL, callbackScheme: String) async throws -> URL
}

/// The person closed the login page.
struct WebSignInCancelled: Error {}

/// The Home Assistant link as Settings shows it: signed in or not, and what
/// went wrong last.
@MainActor
final class HomeAssistantModel: ObservableObject {
    enum Status: Equatable {
        case signedOut
        case signingIn
        case signedIn(HAServer)
    }

    enum Problem: Equatable {
        case badAddress
        case refused
        case unreachable
        case notHomeAssistant
        case serverError
        case couldNotSave

        var message: String {
            switch self {
            case .badAddress:
                String(localized: "Use the address of Home Assistant on your home network, like http://192.168.1.10:8123 or http://homeassistant.local:8123, or an https:// address.", bundle: .app, locale: .app)
            case .refused: String(localized: "Home Assistant didn't accept the sign-in. Try again.", bundle: .app, locale: .app)
            case .unreachable: String(localized: "Couldn't reach Home Assistant at that address.", bundle: .app, locale: .app)
            case .notHomeAssistant: String(localized: "That address didn't answer like Home Assistant.", bundle: .app, locale: .app)
            case .serverError: String(localized: "Home Assistant answered with an error. Try again later.", bundle: .app, locale: .app)
            case .couldNotSave: String(localized: "Couldn't update the sign-in stored on this iPad. Try again.", bundle: .app, locale: .app)
            }
        }
    }

    @Published private(set) var status = Status.signedOut
    @Published private(set) var problem: Problem?
    /// The panel as a Home Assistant device (#9 part 2).
    @Published var deviceStatus = HAPanelDevice.Status.off

    let session: HASession
    /// Registers the panel with HA and reports its sensors; nil in tests that
    /// don't need it.
    let device: HAPanelDevice?
    /// HA's commands over the local push channel (#21).
    let listener: HAPushListener?
    private let web: WebSignIn
    private let config: HAAuthConfig

    init(
        session: HASession, web: WebSignIn, device: HAPanelDevice? = nil,
        listener: HAPushListener? = nil, config: HAAuthConfig = .hestia
    ) {
        self.session = session
        self.web = web
        self.device = device
        self.listener = listener
        self.config = config
    }

    /// Shows a sign-in kept from an earlier launch, and reports to it.
    func load() async {
        if let server = await session.server {
            status = .signedIn(server)
            await device?.start()
        }
    }

    /// Catches up with a sign-out that happened elsewhere: HA refused the
    /// refresh token while the buttons' WebSocket used the session.
    func recheck() async {
        guard status != .signingIn else { return }
        if let server = await session.server {
            status = .signedIn(server)
        } else if status != .signedOut {
            status = .signedOut
            Log.homeAssistant.notice("signed out by Home Assistant")
        }
    }

    func signIn(address: String) async {
        guard let server = HAServer(address) else {
            problem = .badAddress
            Log.homeAssistant.notice("address refused")
            return
        }
        await signIn(server: server)
    }

    /// Signs in to a server found on the network or typed in Settings.
    func signIn(server: HAServer) async {
        problem = nil
        status = .signingIn
        Log.homeAssistant.notice("sign-in started")
        let state = UUID().uuidString
        let pkce = HAPKCE.make()
        do {
            let url = HAAuth.authorizeURL(server: server, config: config, state: state, pkce: pkce)
            let callback = try await web.signIn(at: url, callbackScheme: config.redirectURI.scheme ?? "hestia")
            Log.homeAssistant.notice("login page returned")
            let code = try HAAuth.code(fromCallback: callback, config: config, state: state)
            try await session.signIn(server: server, code: code, verifier: pkce.verifier)
            guard try await answersLikeHomeAssistant() else {
                try? await session.signOut()
                throw HAAuthError.malformedResponse
            }
            status = .signedIn(server)
            Log.homeAssistant.notice("signed in")
            await device?.start()
        } catch is WebSignInCancelled {
            status = .signedOut
            Log.homeAssistant.notice("sign-in cancelled")
        } catch {
            if await session.server != nil { try? await session.signOut() }
            status = .signedOut
            problem = Self.problem(for: error)
            Log.homeAssistant.error("sign-in failed: \(String(describing: self.problem!), privacy: .public)")
        }
    }

    func signOut() async {
        do {
            try await session.signOut()
            // The device stays in HA (removed there); a new sign-in updates it.
            do {
                try await device?.forget()
            } catch {
                Log.homeAssistant.error("device registration not cleared: keychain")
            }
            status = .signedOut
            problem = nil
            Log.homeAssistant.notice("signed out")
        } catch {
            problem = .couldNotSave
            Log.homeAssistant.error("sign-out failed: keychain")
        }
    }

    /// Receives HA's commands while signed in; run it in a task that ends when
    /// the sign-in changes. A reconnect re-sends the sensors; a webhook HA
    /// rejects is registered again.
    func listen(apply: @escaping @MainActor @Sendable (PanelCommand) -> Void) async {
        guard case .signedIn = status, let listener, let device else { return }
        await listener.run { event in
            switch event {
            case .connected:
                Log.homeAssistant.notice("push channel open")
                await device.resend()
            case .command(let command):
                await apply(command)
            case .ignored:
                Log.homeAssistant.notice("command ignored: malformed")
            case .rejected:
                Log.homeAssistant.error("push channel refused the webhook: registering again")
                await device.registerAgain()
            case .dropped:
                Log.homeAssistant.notice("push channel closed")
            }
        }
    }

    /// `GET /api/` answers `{"message": "API running."}` with a valid token.
    private func answersLikeHomeAssistant() async throws -> Bool {
        let (data, http) = try await session.send(path: "/api/")
        struct Answer: Decodable { var message: String }
        guard http.statusCode == 200,
              let answer = try? JSONDecoder().decode(Answer.self, from: data)
        else { return false }
        return answer.message == "API running."
    }

    private static func problem(for error: Error) -> Problem {
        switch error {
        case let error as HAAuthError:
            switch error {
            case .stateMismatch, .rejected, .signedOut: .refused
            case .malformedResponse: .notHomeAssistant
            case .server: .serverError
            case .storage: .couldNotSave
            }
        case is URLError: .unreachable
        default: .unreachable
        }
    }
}

extension HomeAssistantModel {
    /// The app's Home Assistant link: Keychain stores, URLSession, the login sheet.
    /// - Parameter session: shared with the Home Assistant screen's WebSocket.
    static func live(session: HASession, transport: URLSessionTransport) -> HomeAssistantModel {
        let box = WeakBox()
        let device = PanelDeviceInfo.current().map { info in HAPanelDevice(
            session: session,
            transport: transport,
            store: KeychainRegistrationStore(),
            info: info,
            localPush: true,
            onStatus: { status in
                Log.homeAssistant.notice("device \(status.logName, privacy: .public)")
                Task { @MainActor in box.model?.deviceStatus = status }
            },
            onSent: Log.sensorsSent
        ) }
        let connector = URLSessionWebSocketConnector()
        let listener = device.map { device in
            HAPushListener(
                registration: { await device.currentRegistration },
                makeSocket: { HAWebSocket(server: $0, connector: connector, token: { try await session.accessToken() }) },
                tokenRejected: { await session.expireAccessToken() }
            )
        }
        let model = HomeAssistantModel(session: session, web: SystemWebSignIn(), device: device, listener: listener)
        box.model = model
        return model
    }

    private final class WeakBox: @unchecked Sendable {
        @MainActor weak var model: HomeAssistantModel?
    }
}

extension HAPanelDevice.Status {
    /// For the log: no address, webhook or token.
    var logName: String {
        switch self {
        case .off: "off"
        case .registering: "registering"
        case .reporting: "reporting"
        case .problem(let problem): "problem \(problem)"
        }
    }

    /// Settings' line about the panel as a device in HA.
    var message: String {
        switch self {
        case .off: String(localized: "Not registered", bundle: .app, locale: .app)
        case .registering: String(localized: "Registering…", bundle: .app, locale: .app)
        case .reporting: String(localized: "Sends battery, charging, presence and display state", bundle: .app, locale: .app)
        case .problem(let problem):
            switch problem {
            case .unreachable: String(localized: "Couldn't reach Home Assistant. Trying again.", bundle: .app, locale: .app)
            case .notLoaded: String(localized: "Home Assistant's Mobile App integration isn't loaded. Add mobile_app or default_config to its configuration.", bundle: .app, locale: .app)
            case .refused: String(localized: "Home Assistant refused the registration. Sign out and sign in again.", bundle: .app, locale: .app)
            case .serverError: String(localized: "Home Assistant answered with an error. Trying again.", bundle: .app, locale: .app)
            case .malformed: String(localized: "Home Assistant's answer wasn't what Hestia expects. Trying again.", bundle: .app, locale: .app)
            case .storage: String(localized: "Couldn't keep the registration on this iPad. Trying again.", bundle: .app, locale: .app)
            }
        }
    }
}
