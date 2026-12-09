import Foundation
import Testing
@testable import HestiaKit

/// Reads the throwaway test Home Assistant (demo integration), only when its
/// address and a token are given:
/// `HESTIA_HA_TEST_URL=http://localhost:8123 HESTIA_HA_TEST_TOKEN=… swift test --filter HAWeatherLive`.
/// Never point it at a real home's Home Assistant.
private let environment = ProcessInfo.processInfo.environment

private struct URLSessionTestTransport: HTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, response as! HTTPURLResponse)
    }
}

private final class TokenStore: HACredentialStore, @unchecked Sendable {
    let credentials: HACredentials?
    init(_ credentials: HACredentials?) { self.credentials = credentials }
    func load() throws -> HACredentials? { credentials }
    func save(_ credentials: HACredentials) throws {}
    func clear() throws {}
}

@Suite(.enabled(if: environment["HESTIA_HA_TEST_TOKEN"] != nil && environment["HESTIA_HA_TEST_URL"] != nil))
struct HAWeatherLiveTests {
    private func source(_ entity: String?) -> HAWeatherSource {
        let credentials = HACredentials(
            server: HAServer(environment["HESTIA_HA_TEST_URL"]!)!, refreshToken: "unused",
            accessToken: environment["HESTIA_HA_TEST_TOKEN"]!, expiresAt: .distantFuture
        )
        let session = HASession(store: TokenStore(credentials), transport: URLSessionTestTransport())
        return HAWeatherSource(session: session, entity: entity)
    }

    @Test func readsTheDemoWeather() async throws {
        let entities = try await source(nil).entities()
        #expect(entities.map(\.id).contains("weather.demo_weather_south"))

        for entity in entities {
            let report = try await source(entity.id).report()
            #expect(report.provider == .homeAssistant)
            #expect(!report.days.isEmpty || !report.hours.isEmpty)
        }
    }

    @Test func readsTheHomeLocation() async throws {
        _ = try await source(nil).homeLocation()
    }
}
