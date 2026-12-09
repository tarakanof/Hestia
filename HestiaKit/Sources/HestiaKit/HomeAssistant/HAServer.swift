import Foundation

/// The Home Assistant server Hestia talks to: scheme, host and port only.
///
/// HTTPS is accepted anywhere. Plain HTTP only for addresses on the home
/// network (private, loopback and link-local IPv4 in dotted-quad form, `.local`
/// names, single-label names), so a token never crosses the internet
/// unencrypted. Plain HTTP to IPv6 is refused; use HTTPS or a name.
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

    /// Plain HTTP is allowed only to these. Parsed strictly: resolvers also read
    /// integer, hex, octal and short IPv4 forms (`134744072`, `0x8080808`,
    /// `010.0.0.1`) as public addresses, so those are refused, and so is IPv6.
    static func isLocal(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if let octets = dottedQuad(labels) {
            switch (octets[0], octets[1]) {
            case (10, _), (192, 168), (169, 254), (127, _): return true
            case (172, 16...31): return true
            default: return false
            }
        }
        // A name: `homeassistant`, `homeassistant.local`, `ha.home.local`.
        guard labels.allSatisfy(isNameLabel) else { return false }
        return labels.count == 1 || labels.last == "local"
    }

    /// Four decimal octets, 0–255, without leading zeros.
    private static func dottedQuad(_ labels: [Substring]) -> [UInt8]? {
        guard labels.count == 4 else { return nil }
        let octets = labels.compactMap { label -> UInt8? in
            guard label.allSatisfy(\.isASCIIDigit), label == "0" || label.first != "0" else { return nil }
            return UInt8(label)
        }
        return octets.count == 4 ? octets : nil
    }

    /// A DNS label that starts with a letter: never read as a number.
    private static func isNameLabel(_ label: Substring) -> Bool {
        guard let first = label.first, first.isASCIILetter, label.last != "-" else { return false }
        return label.allSatisfy { $0.isASCIILetter || $0.isASCIIDigit || $0 == "-" }
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
    var isASCIILetter: Bool { isASCII && isLetter }
}
