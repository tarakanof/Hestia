import Foundation
import HestiaKit
import OSLog
import SwiftUI
import Testing
import UIKit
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
        HADashboardModel(grant: grant, defaults: defaults)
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

/// What the House screen shows until the dashboard is there, and when it
/// didn't open. The pictures go where the themes' do (`Pictures`).
@MainActor
struct HADashboardLookTests {
    private static let size = CGSize(width: 1024, height: 768)

    @Test(arguments: Theme.allCases, [HADashboardModel.Load.loading, .failed])
    func itsWordsHaveTheThemesColours(theme: Theme, load: HADashboardModel.Load) async throws {
        let name = "\(theme.rawValue)-dashboard-\(load == .failed ? "failed" : "loading")"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(HomeAssistantScreen.Mode.dashboard.rawValue, forKey: "ha.screenMode")
        let homeAssistant = HomeAssistantModel(session: SampleHomeAssistant.session(), web: SystemWebSignIn())
        await homeAssistant.load()
        let dashboard = HADashboardModel(grant: { _, _ in throw Refused() }, defaults: defaults)
        // Nothing is fetched: the page is stopped as it starts, before the
        // screen shows it, and stays as it is or fails below.
        dashboard.show(server: try #require(HAServer("http://homeassistant.local:8123")))
        let page = try #require(dashboard.webView)
        page.navigationDelegate = nil
        page.stopLoading()
        let screen = HomeAssistantScreen(
            homeAssistant: homeAssistant, buttons: HAButtonsModel(link: NoButtons(), store: DefaultsButtonStore()),
            dashboard: dashboard, openSettings: {}, theme: theme
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.size)
        window.rootViewController = UIHostingController(rootView: screen.defaultAppStorage(defaults))
        window.isHidden = false
        defer { window.isHidden = true }

        #expect(try await comesTrue { page.window != nil })
        if load == .failed { dashboard.webViewWebContentProcessDidTerminate(page) }
        #expect(dashboard.load == load)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        var picture = UIImage()
        let (mute, other) = (HouseLook.of(theme).mute, [Frame.mute, Frame.ink])
        #expect(try await comesTrue(within: 5) {
            picture = UIGraphicsImageRenderer(size: Self.size, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            return Self.has(mute, picture)
        })
        if theme != .frame { #expect(!other.contains { Self.has($0, picture) }) }
        if let folder = Pictures.folder {
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            try #require(picture.pngData()).write(to: folder.appendingPathComponent("\(name)-\(language).png"))
        }
    }

    /// Whether a point under the header has the colour.
    private static func has(_ color: Color, _ picture: UIImage) -> Bool {
        guard let image = picture.cgImage?.cropping(to: CGRect(x: 0, y: 200, width: 2048, height: 1336)) else { return false }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        let wanted = [red, green, blue].map { Int(($0 * 255).rounded()) }
        return stride(from: 0, to: pixels.count, by: 4).contains { (pixel: Int) -> Bool in
            abs(Int(pixels[pixel]) - wanted[0]) < 3 && abs(Int(pixels[pixel + 1]) - wanted[1]) < 3
                && abs(Int(pixels[pixel + 2]) - wanted[2]) < 3
        }
    }
}

private struct NoButtons: HAEntityLink {
    func states() async throws -> [HAEntityState] { [] }
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> { AsyncStream { $0.finish() } }
    func callService(_ call: HAServiceCall) async throws {}
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
}
