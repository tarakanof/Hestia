import Foundation
import HestiaKit
import OSLog
import Testing
@testable import Hestia

private struct Refused: Error {}

@MainActor
struct HADashboardModelTests {
    private let server = HAServer("http://192.168.1.10:8123")!
    private let defaults: UserDefaults = {
        let name = "HADashboardModelTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }()

    private func model(grant: @escaping HADashboardModel.Grant = { _, _ in ("t1", 1800) }) -> HADashboardModel {
        HADashboardModel(grant: grant, defaults: defaults, releaseAfter: 120)
    }

    @Test func answersTheFrontendWithTheToken() async {
        let renewed = RenewFlag()
        let model = model(grant: { server, renew in
            await renewed.set(renew)
            #expect(server == HAServer("http://192.168.1.10:8123"))
            return ("t1", 1700)
        })
        model.show(server: server)
        let script = await model.answer(.getToken(callback: "externalAuthSetToken", force: true))
        #expect(script == #"externalAuthSetToken(true, {"access_token":"t1","expires_in":1700});"#)
        #expect(await renewed.value == true)
    }

    @Test func saysNoWhenThereIsNoToken() async {
        let model = model(grant: { _, _ in throw Refused() })
        model.show(server: server)
        #expect(await model.answer(.getToken(callback: "cb", force: false)) == "cb(false);")
    }

    @Test func theDashboardCannotSignThePanelOut() async {
        let model = model()
        #expect(await model.answer(.revoke(callback: "externalAuthRevokeToken")) == "externalAuthRevokeToken(false);")
    }

    @Test func createsTheWebViewWhenShownAndReleasesItWhenHiddenForAWhile() {
        let model = model()
        let start = Date()
        #expect(model.webView == nil)
        model.show(server: server)
        #expect(model.webView != nil)
        #expect(model.load == .loading)
        #expect(model.webView?.url?.absoluteString == "http://192.168.1.10:8123/?external_auth=1"
            || model.webView?.url == nil)

        model.tick(now: start + 600)
        #expect(model.webView != nil)
        model.hide(at: start)
        model.tick(now: start + 119)
        #expect(model.webView != nil)
        model.tick(now: start + 120)
        #expect(model.webView == nil)
        #expect(model.load == .idle)
    }

    @Test func showingItAgainKeepsTheSameWebView() {
        let model = model()
        model.show(server: server)
        let first = model.webView
        model.hide(at: Date())
        model.show(server: server)
        #expect(model.webView === first)
    }

    @Test func aLeavingScreenDoesNotHideTheDashboardTheNewOneShows() {
        // A cross-fade removes the old screen after the new one has appeared.
        let model = model()
        let start = Date()
        let (old, new) = (UUID(), UUID())
        model.show(server: server, by: old)
        model.show(server: server, by: new)

        model.hide(at: start, by: old)
        model.tick(now: start + 600)
        #expect(model.webView != nil)

        model.hide(at: start, by: new)
        model.tick(now: start + 600)
        #expect(model.webView == nil)
    }

    @Test func reloadsTheOpenDashboard() {
        let model = model()
        model.show(server: server)
        let first = model.webView
        model.reload()
        #expect(model.webView != nil)
        #expect(model.webView !== first)
        #expect(model.load == .loading)
    }

    /// Home Assistant's `reload` must not open a dashboard nobody looks at.
    @Test func reloadOpensNoDashboardThatIsNotInSight() {
        let model = model()
        model.reload()
        #expect(model.webView == nil)

        model.show(server: server)
        model.hide(at: Date())
        model.reload()
        #expect(model.webView == nil)

        model.reload()
        #expect(model.webView == nil)
    }

    @Test func theLogNeverHoldsTheServersAddress() async throws {
        let address = "http://ha-\(UUID().uuidString.lowercased()).local:8123/auth/token"
        let model = model(grant: { _, _ in
            throw URLError(.cannotConnectToHost, userInfo: [NSURLErrorFailingURLStringErrorKey: address])
        })
        let start = Date()
        model.show(server: server)
        _ = await model.answer(.getToken(callback: "cb", force: false))

        let log = try OSLogStore(scope: .currentProcessIdentifier)
        let lines = try log.getEntries(at: log.position(date: start), matching: NSPredicate(format: "category == 'ha'"))
            .map(\.composedMessage)
        #expect(lines.contains("dashboard token refused: network -1004"))
        #expect(!lines.contains { $0.contains(address) })
    }

    @Test func keepsATidyDashboardPath() {
        let model = model()
        #expect(model.setPath("lovelace/0"))
        #expect(model.path == "/lovelace/0")
        #expect(!model.setPath("https://evil.example"))
        #expect(model.path == "/lovelace/0")
        #expect(HADashboardModel(grant: { _, _ in ("", 0) }, defaults: defaults).path == "/lovelace/0")
    }

    @Test func aSignedOutSessionIsReported() async {
        var reported = false
        let model = HADashboardModel(
            grant: { _, _ in throw HAAuthError.signedOut }, onSignedOut: { reported = true },
            defaults: defaults
        )
        model.show(server: server)
        #expect(await model.answer(.getToken(callback: "cb", force: false)) == "cb(false);")
        #expect(reported)
    }

    @Test func noPageNoToken() async {
        let model = model()
        #expect(await model.answer(.getToken(callback: "cb", force: false)) == "cb(false);")
    }

    @Test func releasesThePageAtOnceWhenTheSignInChanges() {
        let model = model()
        model.show(server: server)
        model.signInChanged(to: .signedIn(server))
        #expect(model.webView != nil)
        model.signInChanged(to: .signedIn(HAServer("http://192.168.1.99:8123")!))
        #expect(model.webView == nil)

        model.show(server: server)
        model.signInChanged(to: .signedOut)
        #expect(model.webView == nil)
    }
}

private actor RenewFlag {
    var value: Bool?
    func set(_ renew: Bool) { value = renew }
}
