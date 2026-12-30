import Foundation

/// The bridge Home Assistant's frontend uses to get a token from the app that
/// shows it, instead of a second login
/// (https://developers.home-assistant.io/docs/frontend/external-authentication).
/// The frontend posts `getExternalAuth` / `revokeExternalAuth` with the name
/// of a function to call back.
public enum HAExternalAuth {
    public static let getTokenHandler = "getExternalAuth"
    public static let revokeHandler = "revokeExternalAuth"

    public enum Message: Equatable, Sendable {
        case getToken(callback: String, force: Bool)
        case revoke(callback: String)
    }

    /// Reads a posted message; nil unless it has the documented shape and the
    /// callback is a plain function name (it goes into the script we run).
    public static func message(name: String, body: Any) -> Message? {
        guard let body = body as? [String: Any],
              let callback = body["callback"] as? String, isFunctionName(callback)
        else { return nil }
        switch name {
        case getTokenHandler: return .getToken(callback: callback, force: body["force"] as? Bool ?? false)
        case revokeHandler: return .revoke(callback: callback)
        default: return nil
        }
    }

    /// `callback(true, {"access_token": …, "expires_in": …});`
    public static func tokenAnswer(callback: String, token: String, expiresIn: TimeInterval) -> String {
        let payload: [String: Any] = ["access_token": token, "expires_in": max(0, Int(expiresIn))]
        let data = try! JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return "\(callback)(true, \(String(decoding: data, as: UTF8.self)));"
    }

    public static func failure(callback: String) -> String {
        "\(callback)(false);"
    }

    private static func isFunctionName(_ name: String) -> Bool {
        guard let first = name.first, !first.isNumber, name.count <= 64 else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "$") }
    }
}

/// Where the dashboard web view may go.
public enum HADashboard {
    /// The dashboard's address with `external_auth=1`, so the frontend asks
    /// Hestia for the token. `path` must already be tidied by `path(_:)`.
    public static func url(server: HAServer, path: String) -> URL? {
        URL(string: server.url.absoluteString + (path.isEmpty ? "/" : path) + "?external_auth=1")
    }

    /// Tidies a typed dashboard path (`lovelace/0` → `/lovelace/0`; empty for
    /// HA's default dashboard). Nil when it could lead anywhere but a page on
    /// the server: a scheme, query, fragment, `..` or odd characters.
    public static func path(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.hasPrefix("//"),
              text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_/.".contains($0)) })
        else { return nil }
        let segments = text.split(separator: "/")
        guard !segments.contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        return segments.isEmpty ? "" : "/" + segments.joined(separator: "/")
    }

    /// Only pages on the signed-in server (same scheme, host and port), and
    /// the blank page.
    public static func allows(_ url: URL, on server: HAServer) -> Bool {
        if url.absoluteString == "about:blank" { return true }
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return false }
        return scheme == server.url.scheme
            && host == server.url.host
            && port(of: url) == port(of: server.url)
    }

    /// Whether a frame's origin (as WebKit reports it, port 0 for the
    /// scheme's default) is the server: only its own page gets the token.
    public static func isServer(scheme: String, host: String, port: Int, _ server: HAServer) -> Bool {
        // Compared part by part: building a URL from an empty scheme (a
        // sandboxed page's) traps.
        guard scheme.lowercased() == server.url.scheme, let own = server.url.host else { return false }
        let brackets = CharacterSet(charactersIn: "[]")
        return host.lowercased().trimmingCharacters(in: brackets) == own.trimmingCharacters(in: brackets)
            && (port == 0 ? defaultPort(of: scheme) : port) == self.port(of: server.url)
    }

    private static func port(of url: URL) -> Int? {
        url.port ?? defaultPort(of: url.scheme)
    }

    private static func defaultPort(of scheme: String?) -> Int? {
        switch scheme?.lowercased() {
        case "https": 443
        case "http": 80
        default: nil
        }
    }
}

/// Keeps the dashboard's web view only while it is useful: released once it
/// has been out of sight for `releaseAfter` (memory on a 2 GB iPad).
public struct HADashboardRetention: Equatable, Sendable {
    public let releaseAfter: TimeInterval
    private var hiddenSince: Date?

    public init(releaseAfter: TimeInterval = 120) {
        self.releaseAfter = releaseAfter
    }

    public var isHidden: Bool { hiddenSince != nil }

    public mutating func shown() {
        hiddenSince = nil
    }

    public mutating func hidden(at time: Date) {
        if hiddenSince == nil { hiddenSince = time }
    }

    public func shouldRelease(now: Date) -> Bool {
        guard let hiddenSince else { return false }
        return now.timeIntervalSince(hiddenSince) >= releaseAfter
    }
}
