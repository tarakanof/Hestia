import Foundation
import HestiaKit

/// A pretend Home Assistant for the simulator (`-sample-home-assistant`): a
/// session already signed in to `homeassistant.local`, whose calendar API
/// answers with `SampleEvents` as HA's JSON, so the real client, parser and
/// palette run end to end. Debug builds only; nothing goes on the network.
enum SampleHomeAssistant {
    static func session() -> HASession {
        HASession(store: SignedInStore(), transport: Transport())
    }

    private final class SignedInStore: HACredentialStore, @unchecked Sendable {
        private let lock = NSLock()
        private var saved: HACredentials? = HACredentials(
            server: HAServer("http://homeassistant.local:8123")!,
            refreshToken: "sample", accessToken: "sample", expiresAt: .distantFuture
        )
        func load() throws -> HACredentials? { lock.withLock { saved } }
        func save(_ credentials: HACredentials) throws { lock.withLock { saved = credentials } }
        func clear() throws { lock.withLock { saved = nil } }
    }

    private struct Transport: HTTPTransport {
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let url = request.url!
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            let body: Any
            switch parts.path {
            case "/api/":
                body = ["message": "API running."]
            case "/api/calendars":
                body = SampleEvents.people.map { ["entity_id": $0.entityID, "name": $0.name] }
            case let path where path.hasPrefix("/api/calendars/"):
                let id = String(path.dropFirst("/api/calendars/".count))
                let query = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
                let utc = ISO8601DateFormatter()
                guard let start = query["start"].flatMap(utc.date), let end = query["end"].flatMap(utc.date) else {
                    return answer(url, 400, ["message": "Bad request"])
                }
                body = SampleEvents.events(in: DateInterval(start: start, end: end))
                    .filter { $0.calendarID == id }
                    .map(json)
            default:
                body = [:] as [String: Any]
            }
            return answer(url, 200, body)
        }

        private func answer(_ url: URL, _ status: Int, _ body: Any) -> (Data, HTTPURLResponse) {
            let data = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
            return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }

        /// An event as HA's REST API sends it.
        private func json(_ event: CalendarEvent) -> [String: Any] {
            let time = ISO8601DateFormatter()
            time.timeZone = .autoupdatingCurrent
            let day = DateFormatter()
            day.calendar = Calendar(identifier: .gregorian)
            day.locale = Locale(identifier: "en_US_POSIX")
            day.timeZone = .autoupdatingCurrent
            day.dateFormat = "yyyy-MM-dd"
            func when(_ date: Date) -> [String: String] {
                event.isAllDay ? ["date": day.string(from: date)] : ["dateTime": time.string(from: date)]
            }
            return [
                "summary": event.title, "uid": event.id,
                "start": when(event.start), "end": when(event.end),
            ]
        }
    }
}
