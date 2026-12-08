import AuthenticationServices
import Foundation
import HestiaKit
import UIKit

/// HA network calls through URLSession, with no cookies or cache kept.
struct URLSessionTransport: HTTPTransport {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// The HA credentials as one Keychain item.
struct KeychainCredentialStore: HACredentialStore {
    private let item = KeychainItem(account: "ha.credentials")

    func load() throws -> HACredentials? {
        try item.read().map { try JSONDecoder().decode(HACredentials.self, from: $0) }
    }

    func save(_ credentials: HACredentials) throws {
        try item.write(JSONEncoder().encode(credentials))
    }

    func clear() throws {
        try item.delete()
    }
}

/// HA's login page in the system sign-in sheet. The browser session is
/// private, so no HA login cookie stays on a panel anyone can walk up to.
@MainActor
final class SystemWebSignIn: NSObject, WebSignIn, ASWebAuthenticationPresentationContextProviding {
    private var current: ASWebAuthenticationSession?

    func signIn(at url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: WebSignInCancelled())
                } else {
                    continuation.resume(throwing: error ?? URLError(.unknown))
                }
            }
            session.prefersEphemeralWebBrowserSession = true
            session.presentationContextProvider = self
            current = session
            if session.start() {
                Log.homeAssistant.notice("login page opened")
            } else {
                Log.homeAssistant.error("login page didn't open")
                current = nil
                continuation.resume(throwing: URLError(.cannotLoadFromNetwork))
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}
