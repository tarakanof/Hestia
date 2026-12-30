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
    /// Requests to this path wait until it is set to nil, then fail.
    var silent: String? {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
    private var held: String?

    func answer(_ path: String, _ status: Int, _ body: String) {
        lock.withLock { answers[path, default: []].append((status, body)) }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.path } ?? ""
        var form: [String: String] = [:]
        // Only OAuth's form posts; the mobile_app calls send JSON.
        if let body = request.httpBody,
           request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded" {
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
        while silent == path { try await Task.sleep(nanoseconds: 1_000_000) }
        guard let (status, body) = next else { throw URLError(.cannotConnectToHost) }
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), http)
    }
}

private final class Store: HACredentialStore, @unchecked Sendable {
    var saved: HACredentials?
    /// The Keychain can't be read for now, or won't delete.
    var isLocked = false
    var keeps = false
    func load() throws -> HACredentials? {
        if isLocked { throw KeychainError(status: errSecInteractionNotAllowed) }
        return saved
    }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws {
        if keeps { throw KeychainError(status: errSecInteractionNotAllowed) }
        saved = nil
    }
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
        await model.session.expireAccessToken()
        _ = try? await model.session.accessToken()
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

    @Test func notesWhenHomeAssistantEndedTheSignIn() async {
        // HA refused the refresh token while the calendar was reading: the
        // session forgot it, and the next check shows the panel signed out.
        store.saved = HACredentials(
            server: HAServer("http://192.168.0.36:8123")!, refreshToken: "r1",
            accessToken: "a1", expiresAt: .distantPast
        )
        let session = HASession(store: store, transport: transport)
        let model = HomeAssistantModel(session: session, web: page)
        await model.load()
        transport.answer("/auth/token", 400, #"{"error":"invalid_grant"}"#)
        _ = try? await session.send(path: "/api/calendars")

        await model.recheck()

        #expect(model.status == .signedOut)
    }

    @Test func signsOut() async throws {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        transport.answer("/auth/revoke", 200, "")
        await model.signIn(address: "192.168.0.36:8123")

        await model.signOut()

        #expect(model.status == .signedOut)
        #expect(store.saved == nil)
        #expect(try await comesTrue { transport.paths.last == "/auth/revoke" })
    }

    /// The old server is off: its revoke hangs while the owner signs in to
    /// another one, and must not undo that when it gives up.
    @Test func aSlowSignOutLeavesANewerSignInAlone() async throws {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        await model.signIn(address: "192.168.0.36:8123")
        transport.silent = "/auth/revoke"
        let signingOut = Task { await model.signOut() }
        #expect(try await comesTrue { transport.paths.last == "/auth/revoke" })
        // What a WebSocket that finds no sign-in asks for.
        await model.recheck()
        #expect(model.status == .signedOut)

        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        await model.signIn(address: "192.168.0.99:8123")
        transport.silent = nil
        await signingOut.value

        #expect(model.status == .signedIn(HAServer("http://192.168.0.99:8123")!))
        #expect(store.saved?.server == HAServer("http://192.168.0.99:8123")!)
    }

    @Test func staysSignedInWhenAFailedSignInCannotBeUndone() async {
        let model = model()
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, "<html>")
        store.keeps = true

        await model.signIn(address: "192.168.0.36:8123")

        // The credentials are still there: Settings must offer Sign Out.
        #expect(model.status == .signedIn(HAServer("http://192.168.0.36:8123")!))
        #expect(model.problem == .couldNotSave)
    }

    @Test func waitsForAKeychainItCannotReadAtLaunch() async {
        store.saved = HACredentials(
            server: HAServer("http://192.168.0.36:8123")!, refreshToken: "r1",
            accessToken: "a1", expiresAt: .distantFuture
        )
        store.isLocked = true
        let model = model()
        await model.load()
        #expect(model.status == .unread)

        var waits = 0
        await model.readAgain {
            waits += 1
            // The iPad is unlocked during the second wait.
            if waits == 2 { store.isLocked = false }
        }

        #expect(waits == 2)
        #expect(model.status == .signedIn(HAServer("http://192.168.0.36:8123")!))
    }

    @Test func aCancelledSignInGoesBackToTheSignInNotYetRead() async {
        store.isLocked = true
        let model = model()
        await model.load()
        page.outcome = .cancel

        await model.signIn(address: "192.168.0.36:8123")

        #expect(model.status == .unread)
    }

    // MARK: - The panel as a device (#9 part 2)

    private func modelWithDevice(_ registrations: Registrations) -> HomeAssistantModel {
        let session = HASession(store: store, transport: transport)
        let device = HAPanelDevice(
            session: session, transport: transport, store: registrations,
            info: HADeviceInfo(deviceID: "dev1", appVersion: "1", osVersion: "16.7", model: "iPad7,5"),
            sleep: { _ in throw CancellationError() }
        )
        return HomeAssistantModel(session: session, web: page, device: device)
    }

    private func answerRegistration() {
        transport.answer("/api/mobile_app/registrations", 201, #"{"webhook_id":"hook1","secret":null}"#)
        for _ in 0..<4 { transport.answer("/api/webhook/hook1", 201, #"{"success":true}"#) }
    }

    @Test(.tags(.good)) func signingInRegistersThePanelAndItsSensors() async throws {
        let registrations = Registrations()
        let model = modelWithDevice(registrations)
        let device = try #require(model.device)
        await device.report(PanelReadings(batteryLevel: 80, charging: true, personSeen: false, display: .active))
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        answerRegistration()

        await model.signIn(address: "192.168.0.36:8123")
        await device.idle()

        #expect(transport.paths.filter { $0 == "/api/webhook/hook1" }.count == 4)
        #expect(registrations.saved?.webhookID == "hook1")
        #expect(await device.status == .reporting)
    }

    @Test func signingOutForgetsTheRegistration() async throws {
        let registrations = Registrations()
        let model = modelWithDevice(registrations)
        let device = try #require(model.device)
        await device.report(PanelReadings(batteryLevel: 80, charging: true, personSeen: false, display: .active))
        transport.answer("/auth/token", 200, tokens)
        transport.answer("/api/", 200, running)
        answerRegistration()
        await model.signIn(address: "192.168.0.36:8123")
        await device.idle()
        transport.answer("/auth/revoke", 200, "")

        await model.signOut()

        #expect(registrations.saved == nil)
        #expect(await device.status == .off)
    }

    @Test func aSignInFromAnEarlierLaunchReportsAgain() async throws {
        store.saved = HACredentials(
            server: HAServer("http://192.168.0.36:8123")!, refreshToken: "r1",
            accessToken: "a1", expiresAt: .distantFuture
        )
        let registrations = Registrations()
        registrations.saved = HARegistration(server: HAServer("http://192.168.0.36:8123")!, webhookID: "hook1")
        let model = modelWithDevice(registrations)
        let device = try #require(model.device)
        transport.answer("/api/webhook/hook1", 200, #"{"device_name":"Hestia"}"#)
        for _ in 0..<4 { transport.answer("/api/webhook/hook1", 201, #"{"success":true}"#) }

        await model.load()
        await device.report(PanelReadings(batteryLevel: nil, charging: nil, personSeen: false, display: .ambient))
        await device.idle()

        #expect(!transport.paths.contains("/api/mobile_app/registrations"))
        #expect(transport.paths.filter { $0 == "/api/webhook/hook1" }.count == 5)
    }

    @Test func theFeedReportsDisplayChanges() async throws {
        store.saved = HACredentials(
            server: HAServer("http://192.168.0.36:8123")!, refreshToken: "r1",
            accessToken: "a1", expiresAt: .distantFuture
        )
        let registrations = Registrations()
        registrations.saved = HARegistration(server: HAServer("http://192.168.0.36:8123")!, webhookID: "hook1")
        let session = HASession(store: store, transport: transport)
        let sent = SentLog()
        let device = HAPanelDevice(
            session: session, transport: transport, store: registrations,
            info: HADeviceInfo(deviceID: "dev1", appVersion: "1", osVersion: "16.7", model: "iPad7,5"),
            throttle: 0, sleep: { _ in }, onSent: { sent.append($0) }
        )
        transport.answer("/api/webhook/hook1", 200, #"{"device_name":"Hestia"}"#)
        for _ in 0..<4 { transport.answer("/api/webhook/hook1", 201, #"{"success":true}"#) }
        for _ in 0..<3 {
            transport.answer("/api/webhook/hook1", 200, #"{"battery_level":{"success":true},"battery_charging":{"success":true},"presence":{"success":true},"display_state":{"success":true}}"#)
        }
        // A fixed noon: on the real clock the panel starts at night after dark.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let noon = Date(timeIntervalSince1970: 1_796_731_200) // 2026-12-08 12:00 UTC
        let display = DisplayModel(calendar: utc, now: { noon }, onChange: { _ in })
        let feed = PanelFeed()
        await device.start()
        let running = Task { await feed.run(display: display, device: device) }
        defer { running.cancel() }

        try await waitFor { sent.all.last?.display == .ambient }
        display.send(.touch)
        // Unlocked, so someone is there (#135).
        try await waitFor { sent.all.last?.display == .active && sent.all.last?.personSeen == true }
        #expect(sent.all.first?.display == .ambient)
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<2000 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        Issue.record("condition never held")
    }
}

private final class Registrations: HARegistrationStore, @unchecked Sendable {
    var saved: HARegistration?
    func load() throws -> HARegistration? { saved }
    func save(_ registration: HARegistration) throws { saved = registration }
    func clear() throws { saved = nil }
}

private final class SentLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [PanelReadings] = []
    func append(_ readings: PanelReadings) { lock.withLock { items.append(readings) } }
    var all: [PanelReadings] { lock.withLock { items } }
}
