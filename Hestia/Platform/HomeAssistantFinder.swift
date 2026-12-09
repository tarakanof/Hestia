import Foundation
import HestiaKit
import Network

/// Looks for Home Assistant on the home network while Settings shows the
/// sign-in, through the Bonjour service it announces. The first search asks
/// for iPadOS's local-network permission.
@MainActor
final class HomeAssistantFinder: ObservableObject {
    enum Search: Equatable {
        case idle
        case searching
        /// Local-network access is off for Hestia.
        case notAllowed
        case failed
    }

    @Published private(set) var found: [HAFoundServer] = []
    @Published private(set) var search = Search.idle
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: HADiscovery.serviceType, domain: nil),
            using: .tcp
        )
        browser.stateUpdateHandler = { [weak self] state in
            let search = Self.search(for: state)
            Task { @MainActor in self?.update(search) }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let servers = Self.servers(in: results)
            Task { @MainActor in self?.update(servers) }
        }
        self.browser = browser
        search = .searching
        browser.start(queue: .main)
        Log.homeAssistant.notice("search started")
    }

    func stop() {
        browser?.cancel()
        browser = nil
        search = .idle
    }

    private func update(_ search: Search?) {
        guard browser != nil, let search, search != self.search else { return }
        self.search = search
        Log.homeAssistant.notice("search \(String(describing: search), privacy: .public)")
    }

    private func update(_ servers: [HAFoundServer]) {
        guard browser != nil, servers != found else { return }
        found = servers
        Log.homeAssistant.notice("found \(servers.count, privacy: .public) servers")
    }

    private nonisolated static func search(for state: NWBrowser.State) -> Search? {
        switch state {
        case .ready: return .searching
        case .waiting(let error), .failed(let error):
            if case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) {
                return .notAllowed
            }
            return .failed
        default: return nil
        }
    }

    /// One entry per server, though it may answer on several interfaces.
    private nonisolated static func servers(in results: Set<NWBrowser.Result>) -> [HAFoundServer] {
        let servers = results.compactMap { result -> HAFoundServer? in
            guard case .bonjour(let txt) = result.metadata,
                  case .service(let name, _, _, _) = result.endpoint
            else { return nil }
            return HADiscovery.found(txt: txt.dictionary, serviceName: name)
        }
        return Set(servers).sorted { ($0.name, $0.server.url.absoluteString) < ($1.name, $1.server.url.absoluteString) }
    }
}
