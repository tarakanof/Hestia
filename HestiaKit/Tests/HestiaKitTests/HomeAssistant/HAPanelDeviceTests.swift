import Foundation
import Testing
@testable import HestiaKit

/// Plays HA's REST and webhook endpoints: registration answers a new webhook
/// ID each time, webhooks answer like mobile_app. Tests change `route` to
/// break it.
private final class FakeHA: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []
    private var registrations = 0
    var route: (@Sendable (URLRequest, FakeHA) throws -> (Int, String))?

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { requests.append(request) }
        let (status, body) = try (route ?? FakeHA.standard)(request, self)
        return response(status, body)
    }

    func nextWebhookID() -> String {
        lock.withLock {
            registrations += 1
            return "hook\(registrations)"
        }
    }

    static let standard: @Sendable (URLRequest, FakeHA) throws -> (Int, String) = { request, ha in
        let path = request.url!.path
        if path == "/api/mobile_app/registrations" {
            return (201, #"{"webhook_id":"\#(ha.nextWebhookID())","secret":null,"cloudhook_url":null,"remote_ui_url":null}"#)
        }
        guard path.hasPrefix("/api/webhook/") else { return (404, "") }
        let message = JSONValue(data: request.httpBody ?? Data())
        switch message?["type"]?.string {
        case "register_sensor": return (201, #"{"success":true}"#)
        case "update_sensor_states":
            let ids = message?["data"]?.array?.compactMap { $0["unique_id"]?.string } ?? []
            return (200, "{" + ids.map { #""\#($0)":{"success":true}"# }.joined(separator: ",") + "}")
        case "update_registration": return (200, #"{"app_id":"io.github.tarakanof.hestia","device_name":"Hestia"}"#)
        default: return (400, "")
        }
    }

    var messages: [JSONValue] {
        lock.withLock {
            requests.filter { $0.url!.path.hasPrefix("/api/webhook/") }.compactMap { JSONValue(data: $0.httpBody ?? Data()) }
        }
    }

    var messageTypes: [String] { messages.compactMap { $0["type"]?.string } }

    var registrationRequests: [URLRequest] {
        lock.withLock { requests.filter { $0.url!.path == "/api/mobile_app/registrations" } }
    }

    func reset() {
        lock.withLock { requests = [] }
    }
}

private final class Registrations: HARegistrationStore, @unchecked Sendable {
    var saved: HARegistration?
    var broken = false
    struct Refused: Error {}
    func load() throws -> HARegistration? { saved }
    func save(_ registration: HARegistration) throws {
        if broken { throw Refused() }
        saved = registration
    }
    func clear() throws { saved = nil }
}

/// A clock that sleeping advances; sleeps are recorded, and `limit` ends a
/// test whose retries would go on forever.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_000_000)
    private(set) var sleeps: [TimeInterval] = []
    var limit = 20

    var now: Date { lock.withLock { current } }

    func sleep(_ seconds: TimeInterval) throws {
        try lock.withLock {
            guard sleeps.count < limit else { throw CancellationError() }
            sleeps.append(seconds)
            current += seconds
        }
    }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { current += seconds }
    }
}

private let home = HAServer("http://192.168.1.10:8123")!
private let info = HADeviceInfo(deviceID: "dev1", appVersion: "0.1.0", osVersion: "16.7", model: "iPad7,5")
private let ambient = PanelReadings(batteryLevel: 55, charging: true, personSeen: false, display: .ambient)

private struct Rig {
    let ha = FakeHA()
    let clock = Clock()
    let registrations = Registrations()
    let credentials: MemoryStore
    let statuses = Recorded<HAPanelDevice.Status>()
    let session: HASession
    let device: HAPanelDevice

    init(
        signedIn: Bool = true, registration: HARegistration? = nil,
        sleep: (@Sendable (TimeInterval) async throws -> Void)? = nil
    ) {
        credentials = MemoryStore(signedIn ? HACredentials(
            server: home, refreshToken: "r1", accessToken: "a1", expiresAt: Date(timeIntervalSince1970: 9_999_999_999)
        ) : nil)
        registrations.saved = registration
        session = HASession(store: credentials, transport: ha, now: { Date(timeIntervalSince1970: 1_000_000) })
        let clock = clock
        let statuses = statuses
        device = HAPanelDevice(
            session: session, transport: ha, store: registrations, info: info,
            now: { clock.now }, sleep: sleep ?? { try clock.sleep($0) }, onStatus: { statuses.append($0) }
        )
    }
}

struct HAMobileAppTests {
    @Test func registrationBodyDescribesThePanelWithoutEncryption() {
        let body = HAMobileApp.registrationBody(info)
        #expect(body["device_id"] == "dev1")
        #expect(body["app_id"] == "io.github.tarakanof.hestia")
        #expect(body["app_name"] == "Hestia")
        #expect(body["device_name"] == "Hestia")
        #expect(body["os_name"] == "iPadOS")
        #expect(body["os_version"] == "16.7")
        #expect(body["supports_encryption"] == false)
        #expect(body["app_data"] == ["push_websocket_channel": true])
    }

    @Test func readsTheWebhookID() throws {
        let (data, http) = response(
            201, #"{"webhook_id":"abc_123-x","cloudhook_url":"https://hooks.nabu.casa/x","remote_ui_url":null,"secret":null}"#
        )
        let made = try HAMobileApp.registration(from: data, response: http, server: home)
        #expect(made == HARegistration(server: home, webhookID: "abc_123-x"))
    }

    @Test(arguments: [
        (201, #"{"secret":null}"#),
        (201, #"{"webhook_id":""}"#),
        (201, #"{"webhook_id":"../../api/x"}"#),
        (201, #"{"webhook_id":42}"#),
        (201, #"{"webhook_id":"abc","secret":"needs-encryption"}"#),
        (201, "not json"),
    ])
    func malformedRegistrationFailsClosed(status: Int, body: String) {
        let http = HTTPURLResponse(url: home.url, statusCode: status, httpVersion: nil, headerFields: nil)!
        #expect(throws: HAMobileAppError.malformedResponse) {
            try HAMobileApp.registration(from: Data(body.utf8), response: http, server: home)
        }
    }

    @Test func registrationErrorsByStatus() {
        func status(_ code: Int) -> HTTPURLResponse {
            HTTPURLResponse(url: home.url, statusCode: code, httpVersion: nil, headerFields: nil)!
        }
        #expect(throws: HAMobileAppError.notLoaded) { try HAMobileApp.registration(from: Data(), response: status(404), server: home) }
        #expect(throws: HAMobileAppError.refused) { try HAMobileApp.registration(from: Data(), response: status(401), server: home) }
        #expect(throws: HAMobileAppError.server(500)) { try HAMobileApp.registration(from: Data(), response: status(500), server: home) }
    }

    @Test func webhookGoesToTheSignedInServerWithoutAToken() {
        let request = HAMobileApp.webhookRequest(HARegistration(server: home, webhookID: "hook1"), HAMobileApp.message("get_config"))
        #expect(request.url?.absoluteString == "http://192.168.1.10:8123/api/webhook/hook1")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(JSONValue(data: request.httpBody!) == ["type": "get_config"])
    }
}

struct HAPanelSensorsTests {
    @Test func registersFourSensorsWithTheirClassesAndStates() {
        let messages = HAPanelSensors.registrations(ambient)
        #expect(messages.map { $0["type"] } == Array(repeating: "register_sensor", count: 4))
        let data = messages.compactMap { $0["data"] }
        #expect(data.map { $0["unique_id"] } == ["battery_level", "battery_charging", "presence", "display_state"])
        #expect(data[0]["device_class"] == "battery")
        #expect(data[0]["unit_of_measurement"] == "%")
        #expect(data[0]["state"] == 55)
        #expect(data[0]["type"] == "sensor")
        #expect(data[1]["device_class"] == "battery_charging")
        #expect(data[1]["type"] == "binary_sensor")
        #expect(data[1]["state"] == true)
        #expect(data[2]["device_class"] == "occupancy")
        #expect(data[2]["state"] == false)
        #expect(data[3]["state"] == "ambient")
        #expect(data.allSatisfy { $0["name"]?.string?.isEmpty == false && $0["icon"]?.string?.hasPrefix("mdi:") == true })
    }

    @Test func unknownBatteryIsSentAsNull() {
        let readings = PanelReadings(batteryLevel: nil, charging: nil, personSeen: true, display: .night)
        let data = HAPanelSensors.update(readings)["data"]?.array ?? []
        #expect(data.map { $0["state"] } == [.null, .null, true, "night"])
        #expect(data.allSatisfy { $0["name"] == nil && $0["device_class"] == nil })
    }

    @Test func readsUpdateResults() throws {
        let ok = #"{"battery_level":{"success":true},"battery_charging":{"success":true,"is_disabled":true},"presence":{"success":true},"display_state":{"success":true}}"#
        #expect(try HAPanelSensors.outcome(of: Data(ok.utf8)) == .updated)
        let lost = #"{"battery_level":{"success":false,"error":{"code":"not_registered","message":"x"}},"battery_charging":{"success":true},"presence":{"success":true},"display_state":{"success":true}}"#
        #expect(try HAPanelSensors.outcome(of: Data(lost.utf8)) == .needsRegistration)
    }

    @Test(arguments: [
        "[]",
        #"{"battery_level":{"success":true}}"#,
        #"{"battery_level":{"success":"yes"},"battery_charging":{"success":true},"presence":{"success":true},"display_state":{"success":true}}"#,
        #"{"battery_level":{"success":false,"error":{"code":"invalid_format"}},"battery_charging":{"success":true},"presence":{"success":true},"display_state":{"success":true}}"#,
    ])
    func malformedUpdateResultFailsClosed(body: String) {
        #expect(throws: HAMobileAppError.malformedResponse) { try HAPanelSensors.outcome(of: Data(body.utf8)) }
    }
}

struct HAPanelDeviceTests {
    @Test func registersThenRegistersTheSensors() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        let registration = try #require(rig.ha.registrationRequests.first)
        #expect(registration.value(forHTTPHeaderField: "Authorization") == "Bearer a1")
        #expect(JSONValue(data: registration.httpBody!)?["device_id"] == "dev1")
        #expect(rig.registrations.saved == HARegistration(server: home, webhookID: "hook1"))
        #expect(rig.ha.messageTypes == Array(repeating: "register_sensor", count: 4))
        #expect(rig.ha.requests.last?.url?.path == "/api/webhook/hook1")
        #expect(await rig.device.status == .reporting)
        #expect(rig.statuses.all == [.registering, .reporting])
    }

    @Test func aChangeIsSentAsOneUpdateAfterTheThrottle() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.ha.reset()
        var active = ambient
        active.display = .active
        await rig.device.report(active)
        await rig.device.idle()
        #expect(rig.ha.messageTypes == ["update_sensor_states"])
        #expect(rig.ha.messages.first?["data"]?.array?.last?["state"] == "active")
        // The first send was just now: this one waited out the throttle.
        #expect(rig.clock.sleeps == [5])
    }

    @Test func changesDuringTheThrottleAreSentOnceAsTheLatest() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.ha.reset()
        var next = ambient
        next.display = .active
        await rig.device.report(next)
        next.display = .glance
        await rig.device.report(next)
        next.personSeen = true
        await rig.device.report(next)
        await rig.device.idle()
        #expect(rig.ha.messageTypes == ["update_sensor_states"])
        #expect(rig.ha.messages.first?["data"]?.array?.map { $0["state"] } == [55, true, true, "glance"])
    }

    @Test func noRequestWhenNothingChanged() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.ha.reset()
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.requests.isEmpty)
    }

    @Test func noChangeLongAfterTheLastSendGoesOutAtOnce() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.clock.advance(60)
        var night = ambient
        night.display = .night
        await rig.device.report(night)
        await rig.device.idle()
        #expect(rig.clock.sleeps.isEmpty)
    }

    @Test func aClockSetBackDoesNotHoldUpTheNextReport() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.clock.advance(-600)
        var night = ambient
        night.display = .night
        await rig.device.report(night)
        await rig.device.idle()
        #expect(rig.clock.sleeps == [5])
    }

    @Test func aKeptRegistrationIsUpdatedNotMadeAgain() async throws {
        let rig = Rig(registration: HARegistration(server: home, webhookID: "kept"))
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.registrationRequests.isEmpty)
        #expect(rig.ha.messageTypes == ["update_registration"] + Array(repeating: "register_sensor", count: 4))
        let update = try #require(rig.ha.messages.first?["data"])
        #expect(update["app_version"] == "0.1.0")
        #expect(update["os_version"] == "16.7")
        #expect(update["app_data"] == ["push_websocket_channel": true])
    }

    @Test func anUpdateAnswerThatIsNotHAsIsRetried() async throws {
        let rig = Rig(registration: HARegistration(server: home, webhookID: "kept"))
        rig.clock.limit = 1
        rig.ha.route = { request, ha in
            JSONValue(data: request.httpBody ?? Data())?["type"] == "update_registration"
                ? (200, "<html>Captive portal</html>") : try FakeHA.standard(request, ha)
        }
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(!rig.ha.messageTypes.contains("register_sensor"))
        #expect(await rig.device.status == .problem(.malformed))
    }

    @Test func aRegistrationWithAnotherServerIsMadeAgain() async throws {
        let other = HAServer("http://192.168.1.99:8123")!
        let rig = Rig(registration: HARegistration(server: other, webhookID: "old"))
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.registrationRequests.count == 1)
        #expect(rig.registrations.saved?.server == home)
    }

    @Test func registersAgainWhenHADeletedTheRegistration() async throws {
        let rig = Rig(registration: HARegistration(server: home, webhookID: "deleted"))
        rig.ha.route = { request, ha in
            request.url!.path == "/api/webhook/deleted" ? (410, "") : try FakeHA.standard(request, ha)
        }
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.registrationRequests.count == 1)
        #expect(rig.registrations.saved?.webhookID == "hook1")
        #expect(rig.ha.messageTypes.filter { $0 == "register_sensor" }.count == 4)
        #expect(await rig.device.status == .reporting)
        #expect(rig.clock.sleeps.isEmpty)
    }

    @Test func registersAgainWhenHAAnswersEmptyBeforeItRestarts() async throws {
        let rig = Rig(registration: HARegistration(server: home, webhookID: "deleted"))
        rig.ha.route = { request, ha in
            request.url!.path == "/api/webhook/deleted" ? (200, "{}") : try FakeHA.standard(request, ha)
        }
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.registrationRequests.count == 1)
        #expect(rig.registrations.saved?.webhookID == "hook1")
        #expect(await rig.device.status == .reporting)
    }

    @Test func registersTheSensorsAgainWhenHALostThem() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.ha.reset()
        rig.ha.route = { request, ha in
            let message = JSONValue(data: request.httpBody ?? Data())
            if message?["type"] == "update_sensor_states" {
                return (200, #"{"battery_level":{"success":false,"error":{"code":"not_registered","message":"Entity is not registered"}},"battery_charging":{"success":true},"presence":{"success":true},"display_state":{"success":true}}"#)
            }
            return try FakeHA.standard(request, ha)
        }
        var active = ambient
        active.display = .active
        await rig.device.report(active)
        await rig.device.idle()
        #expect(rig.ha.messageTypes == ["update_sensor_states"] + Array(repeating: "register_sensor", count: 4))
        #expect(await rig.device.status == .reporting)
    }

    @Test func unreachableHAIsRetriedWithAGrowingDelay() async throws {
        let rig = Rig()
        rig.ha.route = { request, ha in
            if ha.requests.count <= 3 { throw URLError(.cannotConnectToHost) }
            return try FakeHA.standard(request, ha)
        }
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.clock.sleeps == [5, 10, 20])
        #expect(rig.statuses.all.contains(.problem(.unreachable)))
        #expect(await rig.device.status == .reporting)
    }

    @Test func malformedRegistrationIsNotKept() async throws {
        let rig = Rig()
        rig.clock.limit = 1
        rig.ha.route = { request, ha in
            request.url!.path == "/api/mobile_app/registrations" ? (201, #"{"webhook_id":""}"#) : try FakeHA.standard(request, ha)
        }
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.registrations.saved == nil)
        #expect(rig.ha.messages.isEmpty)
        #expect(await rig.device.status == .problem(.malformed))
    }

    @Test func mobileAppNotLoadedIsReported() async throws {
        let rig = Rig()
        rig.clock.limit = 0
        rig.ha.route = { _, _ in (404, "") }
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(await rig.device.status == .problem(.notLoaded))
    }

    @Test func aRegistrationTheKeychainRefusesIsNotUsed() async throws {
        let rig = Rig()
        rig.clock.limit = 0
        rig.registrations.broken = true
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.messages.isEmpty)
        #expect(await rig.device.status == .problem(.storage))
    }

    @Test func signedOutSendsNothing() async throws {
        let rig = Rig(signedIn: false)
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.requests.isEmpty)
        #expect(await rig.device.status == .off)
    }

    @Test func startAfterSigningInRegisters() async throws {
        let rig = Rig(signedIn: false)
        await rig.device.report(ambient)
        await rig.device.idle()
        #expect(rig.ha.requests.isEmpty)
        rig.ha.route = { request, ha in
            if request.url!.path == "/auth/token" {
                return (200, #"{"access_token":"a1","expires_in":1800,"refresh_token":"r1","token_type":"Bearer"}"#)
            }
            return try FakeHA.standard(request, ha)
        }
        try await rig.session.signIn(server: home, code: "c", verifier: "v")
        await rig.device.start()
        await rig.device.idle()
        #expect(rig.ha.registrationRequests.count == 1)
        #expect(await rig.device.status == .reporting)
        // Signed out, nothing was sent: no throttle wait after signing in.
        #expect(rig.clock.sleeps.isEmpty)
    }

    @Test func resendRegistersEverySensorAgain() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        rig.ha.reset()
        await rig.device.resend()
        await rig.device.idle()
        #expect(rig.ha.messageTypes == Array(repeating: "register_sensor", count: 4))
    }

    @Test func resendWakesARetryWait() async throws {
        let waits = Recorded<TimeInterval>()
        let woken = Recorded<TimeInterval>()
        let rig = Rig(sleep: { seconds in
            waits.append(seconds)
            // Only the retry wait holds.
            guard waits.all.count == 1 else { return }
            do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch {
                woken.append(seconds)
                throw error
            }
        })
        rig.ha.route = { _, _ in throw URLError(.notConnectedToInternet) }
        await rig.device.report(ambient)
        try await eventually { waits.all.count == 1 }
        #expect(await rig.device.status == .problem(.unreachable))
        rig.ha.route = nil
        await rig.device.resend()
        await rig.device.idle()
        #expect(woken.all.count == 1)
        #expect(await rig.device.status == .reporting)
    }

    @Test func registerAgainMakesANewRegistration() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        await rig.device.registerAgain()
        await rig.device.idle()
        #expect(rig.ha.registrationRequests.count == 2)
        #expect(rig.registrations.saved?.webhookID == "hook2")
        #expect(await rig.device.status == .reporting)
    }

    @Test func forgetClearsTheRegistrationAndStops() async throws {
        let rig = Rig()
        await rig.device.report(ambient)
        await rig.device.idle()
        try await rig.device.forget()
        #expect(rig.registrations.saved == nil)
        #expect(await rig.device.currentRegistration == nil)
        #expect(await rig.device.status == .off)
    }
}

/// The push channel wired to the device and the session as in the app.
struct HAPushChannelTests {
    private func webhooks(_ socket: FakeHAServer) -> [JSONValue] {
        socket.all.flatMap(\.sentMessages)
            .filter { $0["type"] == "mobile_app/push_notification_channel" }
            .compactMap { $0["webhook_id"] }
    }

    @Test func followsThePanelToItsNewWebhook() async throws {
        let ha = FakeHA()
        let session = HASession(
            store: MemoryStore(HACredentials(server: home, refreshToken: "r", accessToken: "a1", expiresAt: .distantFuture)),
            transport: ha
        )
        let registrations = Registrations()
        registrations.saved = HARegistration(server: home, webhookID: "deleted")
        let box = Locked<HAPushListener?>(nil)
        let device = HAPanelDevice(
            session: session, transport: ha, store: registrations, info: info, sleep: { _ in },
            onRegistered: { Task { await box.value?.registrationChanged() } }
        )
        let socket = FakeHAServer()
        let listener = HAPushListener(
            device: device, session: session, connector: socket,
            sleep: { _ in try await Task.sleep(nanoseconds: 1_000_000) }
        )
        box.value = listener
        let running = Task { await listener.run { _ in } }
        defer { running.cancel() }
        try await eventually { webhooks(socket) == ["deleted"] }

        // The owner deleted the panel's device in Home Assistant.
        ha.route = { request, ha in
            request.url!.path == "/api/webhook/deleted" ? (410, "") : try FakeHA.standard(request, ha)
        }
        await device.report(ambient)

        try await eventually { webhooks(socket) == ["deleted", "hook1"] }
        #expect(socket.all.first?.isClosed == true)
    }

    /// HA ended the sign-in to one server and the owner signed in to another:
    /// until the device registers there, it still holds the old registration.
    @Test func neverSendsATokenToTheServerSignedInToBefore() async throws {
        let other = HAServer("http://192.168.1.99:8123")!
        let ha = FakeHA()
        let session = HASession(
            store: MemoryStore(HACredentials(server: other, refreshToken: "r", accessToken: "a1", expiresAt: .distantFuture)),
            transport: ha
        )
        let registrations = Registrations()
        registrations.saved = HARegistration(server: home, webhookID: "old")
        let device = HAPanelDevice(session: session, transport: ha, store: registrations, info: info)
        let socket = FakeHAServer()
        let tries = Recorded<TimeInterval>()
        let listener = HAPushListener(
            device: device, session: session, connector: socket,
            sleep: { seconds in
                tries.append(seconds)
                try await Task.sleep(nanoseconds: 1_000_000)
            }
        )

        let running = Task { await listener.run { _ in } }
        defer { running.cancel() }
        try await eventually { tries.all.count > 2 || !socket.all.flatMap(\.sentMessages).isEmpty }

        #expect(socket.all.flatMap(\.sentMessages).isEmpty)
    }
}
