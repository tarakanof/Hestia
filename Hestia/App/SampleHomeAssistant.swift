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

/// The pretend Home Assistant's people (`-sample-home-assistant`), since it has
/// no WebSocket: Mum at home, Dad at work, Mila at school, Grandma away.
/// Link the sample family's members to them in Settings › Family.
struct SamplePeopleLink: HAEntityLink {
    static let persons = [
        HAEntityState(entityID: "person.mum", state: "home", attributes: ["friendly_name": .string("Mum")]),
        HAEntityState(entityID: "person.dad", state: "Work", attributes: ["friendly_name": .string("Dad")]),
        HAEntityState(entityID: "person.mila", state: "School", attributes: ["friendly_name": .string("Mila")]),
        HAEntityState(entityID: "person.grandma", state: "not_home", attributes: ["friendly_name": .string("Grandma")]),
    ]

    func states() async throws -> [HAEntityState] { Self.persons }
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
    func callService(_ call: HAServiceCall) async throws {}

    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        let followed = Dictionary(uniqueKeysWithValues: Self.persons.filter { entityIDs.contains($0.entityID) }.map { ($0.entityID, $0) })
        // Stays open, as a live subscription does, until Home stops following.
        return AsyncStream { $0.yield(.live(followed)) }
    }
}
