import Foundation
import HestiaKit
import os
import WebKit

/// The Home Assistant dashboard in a web view: created when the Dashboard
/// opens, signed in through the external-auth bridge, kept to the HA server,
/// and released once it has been out of sight for a while (2 GB iPad).
@MainActor
final class HADashboardModel: NSObject, ObservableObject {
    enum Load: Equatable {
        case idle, loading, loaded, failed
    }

    /// The token and how long it has left; `HASession.accessGrant` in the app.
    typealias Grant = @Sendable (_ server: HAServer, _ renew: Bool) async throws -> (token: String, expiresIn: TimeInterval)

    @Published private(set) var load = Load.idle
    /// The dashboard's path on the server; empty for HA's default dashboard.
    @Published private(set) var path: String
    private(set) var webView: WKWebView?

    private let grant: Grant
    /// The token couldn't be had because the session is signed out.
    private let onSignedOut: () -> Void
    private let defaults: UserDefaults
    private var server: HAServer?
    /// The view showing the Dashboard.
    private var viewer: UUID?
    private var retention: HADashboardRetention

    private static let pathKey = "ha.dashboardPath"

    init(
        grant: @escaping Grant, onSignedOut: @escaping () -> Void = {},
        defaults: UserDefaults = .standard, releaseAfter: TimeInterval = 120
    ) {
        self.grant = grant
        self.onSignedOut = onSignedOut
        self.defaults = defaults
        retention = HADashboardRetention(releaseAfter: releaseAfter)
        path = HADashboard.path(defaults.string(forKey: Self.pathKey) ?? "") ?? ""
    }

    // MARK: Showing and releasing

    /// The Dashboard came into sight: load it, unless it already is.
    func show(server: HAServer, by view: UUID? = nil) {
        viewer = view
        retention.shown()
        if webView == nil || self.server != server || load == .failed {
            open(server)
        }
    }

    /// The Dashboard went out of sight; it is released `releaseAfter` later.
    /// A view still fading out can't hide the one replacing it.
    func hide(at time: Date, by view: UUID? = nil) {
        guard view == viewer else { return }
        retention.hidden(at: time)
    }

    /// Called every second.
    func tick(now: Date) {
        if webView != nil, retention.shouldRelease(now: now) {
            release(reason: "idle")
        }
    }

    func retry() {
        guard let server else { return }
        open(server)
    }

    /// Home Assistant's `reload`. Out of sight the page only goes, so the next
    /// opening loads it afresh; one nobody has open stays closed.
    func reload() {
        guard webView != nil else { return }
        if retention.isHidden { release(reason: "reload") } else { retry() }
    }

    /// Takes a typed path; false when it isn't usable.
    func setPath(_ input: String) -> Bool {
        guard let tidy = HADashboard.path(input) else { return false }
        defaults.set(tidy, forKey: Self.pathKey)
        if tidy != path {
            path = tidy
            if webView != nil { retry() }
        }
        return true
    }

    /// Hestia signed out, or in to another server: the page goes at once.
    func signInChanged(to status: HomeAssistantModel.Status) {
        guard webView != nil else { return }
        if case .signedIn(let now) = status, now == server { return }
        if status == .signingIn { return }
        release(reason: "sign-in changed")
    }

    func release(reason: String) {
        guard let webView else { return }
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.removeFromSuperview()
        self.webView = nil
        load = .idle
        Log.homeAssistant.notice("dashboard released (\(reason, privacy: .public)), memory free \(Self.freeMemoryMB, privacy: .public) MB")
    }

    private func open(_ server: HAServer) {
        release(reason: "reload")
        guard let url = HADashboard.url(server: server, path: path) else {
            load = .failed
            return
        }
        self.server = server
        let config = WKWebViewConfiguration()
        // Nothing of the dashboard is kept on the iPad between openings.
        config.websiteDataStore = .nonPersistent()
        let bridge = BridgeHandler(model: self)
        config.userContentController.add(bridge, name: HAExternalAuth.getTokenHandler)
        config.userContentController.add(bridge, name: HAExternalAuth.revokeHandler)
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.isOpaque = false
        view.backgroundColor = .clear
        webView = view
        load = .loading
        view.load(URLRequest(url: url))
        Log.homeAssistant.notice("dashboard created, memory free \(Self.freeMemoryMB, privacy: .public) MB")
    }

    // MARK: The external-auth bridge

    /// The script that answers one bridge message.
    func answer(_ message: HAExternalAuth.Message) async -> String {
        switch message {
        case .getToken(let callback, let force):
            do {
                guard let server else { throw HAAuthError.signedOut }
                let (token, expiresIn) = try await grant(server, force)
                Log.homeAssistant.notice("dashboard token given\(force ? " (renewed)" : "", privacy: .public)")
                return HAExternalAuth.tokenAnswer(callback: callback, token: token, expiresIn: expiresIn)
            } catch {
                if case HAAuthError.signedOut = error { onSignedOut() }
                // The kind only: a network error's description holds the address.
                Log.homeAssistant.error("dashboard token refused: \(CalendarModel.kind(of: error), privacy: .public)")
                return HAExternalAuth.failure(callback: callback)
            }
        case .revoke(let callback):
            // Signing out is behind the Settings PIN, not the dashboard's menu.
            Log.homeAssistant.notice("dashboard sign-out refused")
            return HAExternalAuth.failure(callback: callback)
        }
    }

    fileprivate func received(name: String, body: Any, from view: WKWebView?, frame: WKFrameInfo) {
        let origin = frame.securityOrigin
        guard let view, view === webView, let server, frame.isMainFrame,
              HADashboard.isServer(scheme: origin.protocol, host: origin.host, port: origin.port, server),
              let message = HAExternalAuth.message(name: name, body: body)
        else {
            Log.homeAssistant.error("dashboard bridge message refused")
            return
        }
        Task {
            let script = await answer(message)
            // The web view may have been released or replaced meanwhile.
            guard view === webView else { return }
            view.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    static var freeMemoryMB: Int { os_proc_available_memory() / 1_048_576 }
}

extension HADashboardModel: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        // Frames inside the dashboard (an iframe card) may show other pages;
        // the dashboard itself stays on the server.
        guard action.targetFrame?.isMainFrame ?? true else { return decisionHandler(.allow) }
        if let url = action.request.url, let server, HADashboard.allows(url, on: server) {
            decisionHandler(.allow)
        } else {
            Log.homeAssistant.notice("dashboard navigation blocked")
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
            Log.homeAssistant.error("dashboard load failed: HTTP \(http.statusCode, privacy: .public)")
            failed(webView)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        load = .loaded
        Log.homeAssistant.notice("dashboard loaded, memory free \(Self.freeMemoryMB, privacy: .public) MB")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadError(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadError(error, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Log.homeAssistant.error("dashboard web content stopped")
        failed(webView)
    }

    /// Links that open a new window go nowhere.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        Log.homeAssistant.notice("dashboard new window blocked")
        return nil
    }

    private func loadError(_ error: Error, in webView: WKWebView) {
        // A navigation we cancelled, or one replaced by the next.
        if (error as NSError).code == NSURLErrorCancelled { return }
        if (error as NSError).domain == "WebKitErrorDomain", (error as NSError).code == 102 { return }
        Log.homeAssistant.error("dashboard load failed: \((error as NSError).code, privacy: .public)")
        failed(webView)
    }

    private func failed(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        load = .failed
    }
}

/// Receives the bridge's messages without keeping the model alive (the
/// content controller holds its handlers strongly).
private final class BridgeHandler: NSObject, WKScriptMessageHandler {
    weak var model: HADashboardModel?

    init(model: HADashboardModel) {
        self.model = model
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            model?.received(name: message.name, body: message.body, from: message.webView, frame: message.frameInfo)
        }
    }
}
