import Foundation
import HestiaKit

/// MeteoAlarm's files over the network (#155, ADR 0010). The request says
/// nothing about the household: a public address, a generic name, no cookies.
struct MeteoAlarmFetch: Sendable {
    private let session: URLSession

    /// `protocols`: a test's own network.
    init(protocols: [AnyClass]? = nil) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.httpAdditionalHeaders = ["User-Agent": "Hestia", "Accept-Language": "en"]
        if let protocols { config.protocolClasses = protocols }
        session = URLSession(configuration: config)
    }

    /// Stops at `limit` bytes, whatever length the server gave. Off the main actor.
    func data(from url: URL, limit: Int) async throws -> Data {
        let (bytes, response) = try await session.bytes(for: URLRequest(url: url), delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw MeteoAlarmError.malformed }
        guard http.statusCode == 200 else { throw MeteoAlarmError.server(http.statusCode) }
        guard http.expectedContentLength <= Int64(limit) else { throw MeteoAlarmError.tooLarge }
        var data = Data()
        data.reserveCapacity(max(Int(http.expectedContentLength), 8192))
        for try await byte in bytes {
            guard data.count < limit else { throw MeteoAlarmError.tooLarge }
            data.append(byte)
        }
        return data
    }

    /// The answer comes from the feed's own host or not at all.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }
}
