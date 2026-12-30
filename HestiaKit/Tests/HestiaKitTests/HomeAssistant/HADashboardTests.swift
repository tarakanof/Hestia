import Foundation
import Testing
@testable import HestiaKit

struct HAExternalAuthTests {
    @Test func readsTheFrontendsTokenRequest() {
        #expect(HAExternalAuth.message(name: "getExternalAuth", body: ["callback": "externalAuthSetToken", "force": true])
            == .getToken(callback: "externalAuthSetToken", force: true))
        #expect(HAExternalAuth.message(name: "getExternalAuth", body: ["callback": "externalAuthSetToken"])
            == .getToken(callback: "externalAuthSetToken", force: false))
        #expect(HAExternalAuth.message(name: "revokeExternalAuth", body: ["callback": "externalAuthRevokeToken"])
            == .revoke(callback: "externalAuthRevokeToken"))
    }

    @Test func refusesAnythingElse() {
        let refused: [(String, Any)] = [
            ("getExternalAuth", "not a dictionary"),
            ("getExternalAuth", ["force": true]),
            ("getExternalAuth", ["callback": "alert(1);x"]),
            ("getExternalAuth", ["callback": "a.b"]),
            ("getExternalAuth", ["callback": ""]),
            ("getExternalAuth", ["callback": 42]),
            ("somethingElse", ["callback": "x"]),
        ]
        for (name, body) in refused {
            #expect(HAExternalAuth.message(name: name, body: body) == nil, "\(name) \(body)")
        }
    }

    @Test func answersWithTheTokenAsJSON() throws {
        let script = HAExternalAuth.tokenAnswer(callback: "externalAuthSetToken", token: #"a"b\c"#, expiresIn: 1742.6)
        #expect(script.hasPrefix("externalAuthSetToken(true, "))
        #expect(script.hasSuffix(");"))
        let json = String(script.dropFirst("externalAuthSetToken(true, ".count).dropLast(2))
        let payload = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(payload["access_token"] as? String == #"a"b\c"#)
        #expect(payload["expires_in"] as? Int == 1742)
        #expect(HAExternalAuth.failure(callback: "externalAuthSetToken") == "externalAuthSetToken(false);")
    }
}

struct HADashboardTests {
    private let server = HAServer("http://192.168.1.10:8123")!

    @Test func asksTheFrontendForExternalAuth() {
        #expect(HADashboard.url(server: server, path: "")?.absoluteString == "http://192.168.1.10:8123/?external_auth=1")
        #expect(HADashboard.url(server: server, path: "/dashboard-wall/home")?.absoluteString
            == "http://192.168.1.10:8123/dashboard-wall/home?external_auth=1")
    }

    @Test(arguments: [
        ("", ""), ("  ", ""), ("/", ""), ("lovelace/0", "/lovelace/0"), ("/dashboard-wall/", "/dashboard-wall"),
    ])
    func tidiesTheDashboardPath(input: String, path: String) {
        #expect(HADashboard.path(input) == path)
    }

    @Test(arguments: ["http://evil.example/x", "/a?b=1", "/a#b", "/a b", "//evil.example", "/../x", "/a/../../b"])
    func refusesAPathThatLeavesTheServer(input: String) {
        #expect(HADashboard.path(input) == nil)
    }

    @Test func givesTheTokenOnlyToTheServersOwnPage() {
        #expect(HADashboard.isServer(scheme: "http", host: "192.168.1.10", port: 8123, server))
        #expect(!HADashboard.isServer(scheme: "http", host: "192.168.1.10", port: 8124, server))
        #expect(!HADashboard.isServer(scheme: "https", host: "maps.example.com", port: 0, server))
        let https = HAServer("https://ha.example.com")!
        // WebKit reports the default port as 0.
        #expect(HADashboard.isServer(scheme: "https", host: "ha.example.com", port: 0, https))
        #expect(HADashboard.isServer(scheme: "https", host: "ha.example.com", port: 443, https))
    }

    /// WebKit reports an empty scheme and host for a sandboxed page.
    @Test func refusesAnOriginWithoutAnAddress() {
        #expect(!HADashboard.isServer(scheme: "", host: "", port: 0, server))
        #expect(!HADashboard.isServer(scheme: "", host: "192.168.1.10", port: 8123, server))
        #expect(!HADashboard.isServer(scheme: "not a scheme", host: "192.168.1.10", port: 8123, server))
    }

    @Test func navigatesOnlyWithinTheServer() throws {
        #expect(HADashboard.allows(URL(string: "http://192.168.1.10:8123/lovelace/0")!, on: server))
        #expect(HADashboard.allows(URL(string: "about:blank")!, on: server))
        #expect(!HADashboard.allows(URL(string: "http://192.168.1.10:8124/")!, on: server))
        #expect(!HADashboard.allows(URL(string: "https://192.168.1.10:8123/")!, on: server))
        #expect(!HADashboard.allows(URL(string: "https://www.home-assistant.io/")!, on: server))
        #expect(!HADashboard.allows(URL(string: "javascript:alert(1)")!, on: server))
        let https = try #require(HAServer("https://ha.example.com"))
        #expect(HADashboard.allows(URL(string: "https://ha.example.com:443/x")!, on: https))
    }
}

struct HADashboardRetentionTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func releasesTheWebViewOnlyAfterItWasHiddenLongEnough() {
        var retention = HADashboardRetention(releaseAfter: 120)
        #expect(!retention.shouldRelease(now: start))
        retention.shown()
        #expect(!retention.shouldRelease(now: start + 600))
        retention.hidden(at: start)
        #expect(!retention.shouldRelease(now: start + 119))
        #expect(retention.shouldRelease(now: start + 120))
        retention.shown()
        #expect(!retention.shouldRelease(now: start + 600))
    }

    @Test func knowsWhetherTheDashboardIsInSight() {
        var retention = HADashboardRetention()
        #expect(!retention.isHidden)
        retention.hidden(at: start)
        #expect(retention.isHidden)
        retention.shown()
        #expect(!retention.isHidden)
    }

    @Test func aSecondHideKeepsTheFirstTime() {
        var retention = HADashboardRetention(releaseAfter: 120)
        retention.shown()
        retention.hidden(at: start)
        retention.hidden(at: start + 100)
        #expect(retention.shouldRelease(now: start + 120))
    }
}
