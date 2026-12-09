import Foundation

/// Hestia's identity towards Home Assistant's login (IndieAuth-style OAuth).
///
/// The client ID is a public web page whose
/// `<link rel="redirect_uri">` names the redirect, which lets HA send the
/// code back to the app. https://developers.home-assistant.io/docs/auth_api
public struct HAAuthConfig: Sendable {
    public var clientID: URL
    public var redirectURI: URL

    public init(clientID: URL, redirectURI: URL) {
        self.clientID = clientID
        self.redirectURI = redirectURI
    }

    public static let hestia = HAAuthConfig(
        clientID: URL(string: "https://tarakanof.github.io/Hestia/")!,
        redirectURI: URL(string: "hestia://auth-callback")!
    )
}

public struct HATokens: Equatable, Sendable {
    public var accessToken: String
    /// Only the code exchange returns one; a refresh keeps the old one.
    public var refreshToken: String?
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String?, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }
}

public enum HAAuthError: Error, Equatable, Sendable {
    /// The callback's state isn't the one this sign-in sent.
    case stateMismatch
    /// HA refused the grant (400 or 403 with an OAuth error): the person must
    /// sign in again.
    case rejected
    /// HA answered with another error status.
    case server(Int)
    /// The answer wasn't what the API documents.
    case malformedResponse
    /// No credentials: nobody has signed in, or HA revoked them.
    case signedOut
    /// The new credentials couldn't be kept on the iPad (Keychain).
    case storage
}

public enum HAAuth {
    public enum Grant: Sendable {
        /// The login page's code, with the PKCE verifier of that sign-in.
        case code(String, verifier: String)
        case refresh(String)
    }

    /// The server's login page; HA redirects to the config's redirect URI.
    public static func authorizeURL(server: HAServer, config: HAAuthConfig, state: String, pkce: HAPKCE) -> URL {
        var parts = URLComponents(url: server.url(path: "/auth/authorize"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: config.clientID.absoluteString),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI.absoluteString),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return parts.url!
    }

    /// The authorization code from HA's redirect, after checking it answers
    /// this sign-in.
    public static func code(fromCallback url: URL, config: HAAuthConfig, state: String) throws -> String {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let expected = URLComponents(url: config.redirectURI, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == expected.scheme?.lowercased(),
              parts.host?.lowercased() == expected.host?.lowercased()
        else { throw HAAuthError.malformedResponse }
        let items = parts.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else {
            throw HAAuthError.stateMismatch
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw HAAuthError.malformedResponse
        }
        return code
    }

    public static func tokenRequest(server: HAServer, grant: Grant, config: HAAuthConfig) -> URLRequest {
        var fields: [(String, String)]
        switch grant {
        case .code(let code, let verifier):
            fields = [("grant_type", "authorization_code"), ("code", code), ("code_verifier", verifier)]
        case .refresh(let token):
            fields = [("grant_type", "refresh_token"), ("refresh_token", token)]
        }
        fields.append(("client_id", config.clientID.absoluteString))
        return formPost(server.url(path: "/auth/token"), fields)
    }

    /// Revokes the refresh token and every access token it granted.
    public static func revokeRequest(server: HAServer, refreshToken: String) -> URLRequest {
        formPost(server.url(path: "/auth/revoke"), [("token", refreshToken)])
    }

    /// Reads a token answer; anything off the documented shape fails closed.
    public static func tokens(from data: Data, response: HTTPURLResponse, now: Date) throws -> HATokens {
        switch response.statusCode {
        case 200: break
        case 400 where isOAuthError(data), 403 where isOAuthError(data): throw HAAuthError.rejected
        default: throw HAAuthError.server(response.statusCode)
        }
        guard let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data),
              !answer.access_token.isEmpty,
              answer.token_type == "Bearer",
              answer.expires_in > 0,
              answer.refresh_token.map({ !$0.isEmpty }) ?? true
        else { throw HAAuthError.malformedResponse }
        return HATokens(
            accessToken: answer.access_token,
            refreshToken: answer.refresh_token,
            expiresAt: now.addingTimeInterval(TimeInterval(answer.expires_in))
        )
    }

    /// HA's token endpoint refuses with `{"error": …}` in OAuth's terms. A 400
    /// or 403 without one comes from something else (an IP ban, a proxy), and
    /// must not cost the panel its sign-in.
    private static func isOAuthError(_ data: Data) -> Bool {
        struct Refusal: Decodable { var error: String }
        let known: Set = ["invalid_request", "invalid_grant", "invalid_client", "unauthorized_client", "access_denied"]
        guard let refusal = try? JSONDecoder().decode(Refusal.self, from: data) else { return false }
        return known.contains(refusal.error)
    }

    private struct TokenAnswer: Decodable {
        var access_token: String
        var expires_in: Int
        var refresh_token: String?
        var token_type: String
    }

    private static func formPost(_ url: URL, _ fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&").utf8)
        return request
    }

    /// Form encoding: only RFC 3986 unreserved characters stay as they are.
    private static func escape(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
