import Foundation

/// The Home Assistant server Hestia talks to: scheme, host and port only.
///
/// HTTPS is accepted anywhere. Plain HTTP only for addresses on the home
/// network (private and link-local IPv4, `.local` names, names without a
/// dot), so a token never crosses the internet unencrypted.
public struct HAServer: Equatable, Hashable, Codable, Sendable {
    public let url: URL

    /// Tidies what someone typed: adds `http://` when the scheme is missing and
    /// drops any path, query or trailing slash. Nil when it isn't usable.
    public init?(_ input: String) {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil
        else { return nil }
        switch scheme {
        case "https": break
        case "http": guard Self.isLocal(host) else { return nil }
        default: return nil
        }
        var tidy = URLComponents()
        tidy.scheme = scheme
        tidy.host = host
        tidy.port = parts.port
        guard let url = tidy.url else { return nil }
        self.url = url
    }

    /// An absolute URL for an API path such as `/auth/token`.
    public func url(path: String) -> URL {
        URL(string: url.absoluteString + path)!
    }

    static func isLocal(_ host: String) -> Bool {
        if host.hasSuffix(".local") || !host.contains(".") { return true }
        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4, host.split(separator: ".").count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (10, _), (192, 168), (169, 254), (127, _): return true
        case (172, 16...31): return true
        default: return false
        }
    }
}
