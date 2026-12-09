import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Answers by path, in order; unknown paths fail like an unreachable server.
private final class Transport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: [(Int, String)]] = [:]
    private(set) var paths: [String] = []
    private(set) var forms: [String: [String: String]] = [:]

    func answer(_ path: String, _ status: Int, _ body: String) {
        lock.withLock { answers[path, default: []].append((status, body)) }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.path } ?? ""
        var form: [String: String] = [:]
        if let body = request.httpBody {
            var parts = URLComponents()
            parts.percentEncodedQuery = String(decoding: body, as: UTF8.self)
            for item in parts.queryItems ?? [] { form[item.name] = item.value }
        }
        let next = lock.withLock { () -> (Int, String)? in
            paths.append(path)
            forms[path] = form
            guard var queue = answers[path], !queue.isEmpty else { return nil }
            let first = queue.removeFirst()
            answers[path] = queue
            return first
        }
        guard let (status, body) = next else { throw URLError(.cannotConnectToHost) }
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), http)
    }
}

private final class Store: HACredentialStore, @unchecked Sendable {
    var saved: HACredentials?
    func load() throws -> HACredentials? { saved }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws { saved = nil }
}

/// Plays the login page: answers with a code and the state it was sent, or
/// with whatever the test sets.
@MainActor
private final class LoginPage: WebSignIn {
    enum Outcome { case code(String), cancel, callback(String) }
    var outcome = Outcome.code("abc123")
    private(set) var opened: [URL] = []

    func signIn(at url: URL, callbackScheme: String) async throws -> URL {
        opened.append(url)
        let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "state" }?.value ?? ""
        switch outcome {
        case .code(let code): return URL(string: "hestia://auth-callback?code=\(code)&state=\(state)")!
        case .cancel: throw WebSignInCancelled()
        case .callback(let text): return URL(string: text)!
        }
    }
}

private let tokens = """
    {"access_token":"a1","expires_in":1800,"refresh_token":"r1","token_type":"Bearer"}
    """
private let running = #"{"message":"API running."}"#

@MainActor
struct HomeAssistantModelTests {
    private let transport = Transport()
    private let store = Store()
    private let page = LoginPage()

    private func model() -> HomeAssistantModel {
        HomeAssistantModel(session: HASession(store: store, transport: transport), web: page)
    }

    @Test func signsInThroughTheLoginPage() async {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)

        await model.signIn(address: "192.168.0.36:8123")

        #expect(model.status == .signedIn(HAServer("http://192.168.0.36:8123")!))
        #expect(model.problem == nil)
        #expect(page.opened.first?.absoluteString.hasPrefix("http://192.168.0.36:8123/auth/authorize?") == true)
        #expect(store.saved?.refreshToken == "r1")
    }

    @Test func provesWithPKCEThatTheCodeIsItsOwn() async throws {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)

        await model.signIn(address: "192.168.0.36:8123")

        let opened = try #require(page.opened.first)
        let query = URLComponents(url: opened, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let challenge = query.first { $0.name == "code_challenge" }?.value
        #expect(query.first { $0.name == "code_challenge_method" }?.value == "S256")
        let verifier = try #require(transport.forms["/auth/token"]?["code_verifier"])
        #expect(HAPKCE(verifier: verifier).challenge == challenge)
    }

    @Test func noticesWhenTheSessionWasSignedOutElsewhere() async throws {
        let server = try #require(HAServer("http://192.168.0.36:8123"))
        store.saved = HACredentials(server: server, refreshToken: "r1", accessToken: "a1", expiresAt: Date() + 600)
        let model = model()
        await model.load()
        #expect(model.status == .signedIn(server))

        // HA refused the refresh token while the WebSocket used it.
        transport.answer("/auth/token", 400, #"{"error":"invalid_grant"}"#)
        _ = try? await model.session.renewAccessToken()
        await model.recheck()
        #expect(model.status == .signedOut)
    }

    @Test func signsInToAServerFoundOnTheNetwork() async {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        let server = HAServer("http://192.168.0.36:8123")!

        await model.signIn(server: server)

        #expect(model.status == .signedIn(server))
        #expect(page.opened.first?.absoluteString.hasPrefix("http://192.168.0.36:8123/auth/authorize?") == true)
    }

    @Test func refusesAnAddressItCannotUseWithoutOpeningTheLoginPage() async {
        let model = model()

        await model.signIn(address: "http://home.example.com:8123")

        #expect(model.status == .signedOut)
        #expect(model.problem == .badAddress)
        #expect(page.opened.isEmpty)
    }

    @Test func goesBackQuietlyWhenTheLoginIsCancelled() async {
        let model = model()
        page.outcome = .cancel

        await model.signIn(address: "192.168.0.36:8123")

        #expect(model.status == .signedOut)
        #expect(model.problem == nil)
    }

    @Test func refusesACallbackForAnotherSignIn() async {
        let model = model()
        page.outcome = .callback("hestia://auth-callback?code=abc123&state=forged")

        await model.signIn(address: "192.168.0.36:8123")

        #expect(model.status == .signedOut)
        #expect(model.problem == .refused)
        #expect(transport.paths.isEmpty)
    }

    @Test func saysSoWhenHomeAssistantCannotBeReached() async {
        let model = model()

        await model.signIn(address: "192.168.0.36:8123")

        #expect(model.status == .signedOut)
        #expect(model.problem == .unreachable)
        #expect(store.saved == nil)
    }

    @Test func undoesTheSignInWhenTheAPIDoesNotAnswer() async {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, "<html>")
        transport.answer("/auth/revoke", 200, "")

        await model.signIn(address: "192.168.0.36:8123")

        #expect(model.status == .signedOut)
        #expect(model.problem == .notHomeAssistant)
        #expect(store.saved == nil)
    }

    @Test func showsASignInFromAnEarlierLaunch() async {
        store.saved = HACredentials(
            server: HAServer("http://192.168.0.36:8123")!, refreshToken: "r1",
            accessToken: "a1", expiresAt: .distantFuture
        )
        let model = model()

        await model.load()

        #expect(model.status == .signedIn(HAServer("http://192.168.0.36:8123")!))
    }

    @Test func signsOut() async {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        transport.answer("/auth/revoke", 200, "")
        await model.signIn(address: "192.168.0.36:8123")

        await model.signOut()

        #expect(model.status == .signedOut)
        #expect(store.saved == nil)
        #expect(transport.paths.last == "/auth/revoke")
    }
}
