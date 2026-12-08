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
    /// usable. Anyone on the network can announce the service, so the address
    /// passes the same rules as a typed one (`HAServer`): plain HTTP only to
    /// the home network.
    public static func found(txt: [String: String], serviceName: String) -> HAFoundServer? {
        let addresses = ["internal_url", "base_url", "external_url"].compactMap { txt[$0] }
        guard let server = addresses.lazy.compactMap({ HAServer($0) }).first else { return nil }
        let location = txt["location_name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = location.isEmpty ? serviceName : location
        return HAFoundServer(name: String(name.prefix(longestName)), server: server)
    }
}
