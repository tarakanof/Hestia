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
                "Use the address of Home Assistant on your home network, like http://192.168.1.10:8123 or http://homeassistant.local:8123, or an https:// address."
            case .refused: "Home Assistant didn't accept the sign-in. Try again."
            case .unreachable: "Couldn't reach Home Assistant at that address."
            case .notHomeAssistant: "That address didn't answer like Home Assistant."
            case .serverError: "Home Assistant answered with an error. Try again later."
            case .couldNotSave: "Couldn't update the sign-in stored on this iPad. Try again."
            }
        }
    }

    @Published private(set) var status = Status.signedOut
    @Published private(set) var problem: Problem?

    let session: HASession
    private let web: WebSignIn
    private let config: HAAuthConfig

    init(session: HASession, web: WebSignIn, config: HAAuthConfig = .hestia) {
        self.session = session
        self.web = web
        self.config = config
    }

    /// Shows a sign-in kept from an earlier launch.
    func load() async {
        if let server = await session.server { status = .signedIn(server) }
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
            status = .signedOut
            problem = nil
            Log.homeAssistant.notice("signed out")
        } catch {
            problem = .couldNotSave
            Log.homeAssistant.error("sign-out failed: keychain")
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
