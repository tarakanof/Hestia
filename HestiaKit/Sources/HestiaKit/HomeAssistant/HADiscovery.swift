import Foundation

/// A Home Assistant found on the home network, ready to sign in to.
public struct HAFoundServer: Equatable, Hashable, Sendable {
    public let name: String
    public let server: HAServer

    public init(name: String, server: HAServer) {
        self.name = name
        self.server = server
    }
}

/// Reads what Home Assistant announces over Bonjour, so Settings can offer it
/// without anyone typing an address.
public enum HADiscovery {
    /// The service type Home Assistant announces (its zeroconf integration).
    public static let serviceType = "_home-assistant._tcp"

    static let longestName = 60

    /// The server a TXT record points at, or nil when none of its addresses is
    /// usable. Anyone on the network can announce the service, so only an
    /// address on the home network is offered (private IPv4, `.local` or a
    /// single-label name, over HTTP or HTTPS) and never `external_url`: a rogue
    /// announcement can't send the login to a look-alike page on the internet.
    public static func found(txt: [String: String], serviceName: String) -> HAFoundServer? {
        let server = ["internal_url", "base_url"]
            .compactMap { txt[$0] }
            .lazy
            .compactMap { HAServer($0) }
            .first { $0.url.host.map(HAServer.isLocal) ?? false }
        guard let server else { return nil }
        let location = visible(txt["location_name"] ?? "")
        let name = location.isEmpty ? visible(serviceName) : location
        return HAFoundServer(name: String(name.prefix(longestName)), server: server)
    }

    /// Drops control and formatting characters (new lines, direction
    /// overrides) so an announced name can't disguise itself on screen.
    static func visible(_ text: String) -> String {
        let scalars = text.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
    }
}
