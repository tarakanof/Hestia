import Foundation
import Testing
@testable import HestiaKit

let testServer = HAServer("http://192.168.0.36:8123")!
let testConfig = HAAuthConfig(
    clientID: URL(string: "https://example.github.io/Hestia/")!,
    redirectURI: URL(string: "hestia://auth-callback")!
)

/// The sign-in, kept in memory.
final class MemoryStore: HACredentialStore, @unchecked Sendable {
    var saved: HACredentials?
    init(_ saved: HACredentials? = nil) { self.saved = saved }
    func load() throws -> HACredentials? { saved }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws { saved = nil }
}

private func query(_ url: URL) -> [String: String] {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

private func form(_ request: URLRequest) -> [String: String] {
    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    var parts = URLComponents()
    parts.percentEncodedQuery = body
    let items = parts.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

func response(_ status: Int, _ json: String) -> (Data, HTTPURLResponse) {
    let url = URL(string: "http://192.168.0.36:8123")!
    return (Data(json.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
}

struct HAAuthorizeTests {
    @Test func sendsThePersonToTheServersLoginPage() {
        // The verifier and its challenge are RFC 7636's, appendix B.
        let pkce = HAPKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        let url = HAAuth.authorizeURL(server: testServer, config: testConfig, state: "s1", pkce: pkce)

        #expect(url.absoluteString.hasPrefix("http://192.168.0.36:8123/auth/authorize?"))
        #expect(query(url) == [
            "response_type": "code",
            "client_id": "https://example.github.io/Hestia/",
            "redirect_uri": "hestia://auth-callback",
            "state": "s1",
            "code_challenge": "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
            "code_challenge_method": "S256",
        ])
    }

    @Test func makesANewUnguessableVerifierForEachSignIn() {
        let first = HAPKCE.make(), second = HAPKCE.make()
        #expect(first.verifier != second.verifier)
        // 32 random bytes, base64url without padding: 43 unreserved characters.
        #expect(first.verifier.count == 43)
        let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        #expect(first.verifier.unicodeScalars.allSatisfy { unreserved.contains($0) && $0.isASCII })
    }

    @Test func takesTheCodeFromTheCallback() throws {
        let callback = URL(string: "hestia://auth-callback?code=abc123&state=s1")!
        #expect(try HAAuth.code(fromCallback: callback, config: testConfig, state: "s1") == "abc123")
    }

    @Test(arguments: [
        ("hestia://auth-callback?code=abc123&state=other", HAAuthError.stateMismatch),
        ("hestia://auth-callback?code=abc123", HAAuthError.stateMismatch),
        ("hestia://auth-callback?state=s1", HAAuthError.malformedResponse),
        ("hestia://auth-callback?code=&state=s1", HAAuthError.malformedResponse),
        ("hestia://elsewhere?code=abc123&state=s1", HAAuthError.malformedResponse),
        ("other://auth-callback?code=abc123&state=s1", HAAuthError.malformedResponse),
    ])
    func refusesACallbackItDidNotAskFor(callback: String, error: HAAuthError) {
        #expect(throws: error) {
            try HAAuth.code(fromCallback: URL(string: callback)!, config: testConfig, state: "s1")
        }
    }
}

struct HATokenRequestTests {
    @Test func exchangesTheCodeWithAFormPost() {
        let request = HAAuth.tokenRequest(
            server: testServer, grant: .code("abc123", verifier: "v1"), config: testConfig
        )

        #expect(request.url?.absoluteString == "http://192.168.0.36:8123/auth/token")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(form(request) == [
            "grant_type": "authorization_code",
            "code": "abc123",
            "code_verifier": "v1",
            "client_id": "https://example.github.io/Hestia/",
        ])
    }

    @Test func refreshesWithTheRefreshToken() {
        let request = HAAuth.tokenRequest(server: testServer, grant: .refresh("r+/="), config: testConfig)

        #expect(form(request) == [
            "grant_type": "refresh_token",
            "refresh_token": "r+/=",
            "client_id": "https://example.github.io/Hestia/",
        ])
        // Reserved characters are escaped, so the token survives the trip.
        #expect(String(decoding: request.httpBody!, as: UTF8.self).contains("refresh_token=r%2B%2F%3D"))
    }

    @Test func revokesTheRefreshToken() {
        let request = HAAuth.revokeRequest(server: testServer, refreshToken: "r1")

        #expect(request.url?.absoluteString == "http://192.168.0.36:8123/auth/revoke")
        #expect(request.httpMethod == "POST")
        #expect(form(request) == ["token": "r1"])
    }
}

struct HATokenResponseTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func readsTheTokensAndWhenTheyExpire() throws {
        let (data, http) = response(200, """
            {"access_token":"a1","expires_in":1800,"refresh_token":"r1","token_type":"Bearer"}
            """)

        let tokens = try HAAuth.tokens(from: data, response: http, now: now)

        #expect(tokens == HATokens(accessToken: "a1", refreshToken: "r1", expiresAt: now + 1800))
    }

    @Test func aRefreshAnswerHasNoRefreshToken() throws {
        let (data, http) = response(200, #"{"access_token":"a2","expires_in":1800,"token_type":"Bearer"}"#)

        let tokens = try HAAuth.tokens(from: data, response: http, now: now)

        #expect(tokens.accessToken == "a2")
        #expect(tokens.refreshToken == nil)
    }

    @Test(.tags(.good), arguments: [
        (400, #"{"error":"invalid_grant"}"#, HAAuthError.rejected),
        (403, #"{"error":"access_denied"}"#, HAAuthError.rejected),
        (400, #"{"error":"invalid_request","error_description":"Invalid client id"}"#, HAAuthError.rejected),
        // A 400 or 403 without HA's OAuth error (an IP ban, a proxy) isn't a
        // refusal of the token.
        (403, "<html>Forbidden</html>", HAAuthError.server(403)),
        (400, "", HAAuthError.server(400)),
        (403, #"{"message":"Forbidden"}"#, HAAuthError.server(403)),
        (500, "oops", HAAuthError.server(500)),
        (200, "<html>", HAAuthError.malformedResponse),
        (200, #"{"access_token":"","expires_in":1800,"token_type":"Bearer"}"#, HAAuthError.malformedResponse),
        (200, #"{"access_token":"a","expires_in":0,"token_type":"Bearer"}"#, HAAuthError.malformedResponse),
        (200, #"{"access_token":"a","expires_in":1800,"token_type":"mac"}"#, HAAuthError.malformedResponse),
        (200, #"{"access_token":"a","token_type":"Bearer"}"#, HAAuthError.malformedResponse),
        (200, #"{"access_token":"a","expires_in":1800,"refresh_token":"","token_type":"Bearer"}"#, HAAuthError.malformedResponse),
    ])
    func failsClosedOnAnythingElse(status: Int, body: String, error: HAAuthError) {
        let (data, http) = response(status, body)
        #expect(throws: error) { try HAAuth.tokens(from: data, response: http, now: now) }
    }
}
