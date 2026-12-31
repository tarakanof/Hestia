import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Answers every API call with two calendars, and one event on Mila's.
private final class TwoCalendars: HTTPTransport, @unchecked Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.path ?? ""
        let body = path == "/api/calendars"
            ? #"[{"entity_id": "calendar.family", "name": "Family"}, {"entity_id": "calendar.mila", "name": "Mila"}]"#
            : path.hasSuffix("calendar.mila")
            ? #"[{"summary": "Swimming", "start": {"dateTime": "2026-12-14T10:00:00+00:00"}, "end": {"dateTime": "2026-12-14T11:00:00+00:00"}}]"#
            : "[]"
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

private final class SignedIn: HACredentialStore, @unchecked Sendable {
    var saved: HACredentials? = HACredentials(
        server: HAServer("http://127.0.0.1:8123")!, refreshToken: "r1",
        accessToken: "a1", expiresAt: .distantFuture
    )
    func load() throws -> HACredentials? { saved }
    func save(_ credentials: HACredentials) throws { saved = credentials }
    func clear() throws { saved = nil }
}

@MainActor
struct CalendarSourcesTests {
    private let server = HAServer("http://127.0.0.1:8123")!
    private let defaults = UserDefaults(suiteName: "CalendarSourcesTests.\(UUID().uuidString)")!

    private func sources(_ arguments: [String] = [], keep: FakeKeep = FakeKeep()) -> CalendarSources {
        CalendarSources(
            debug: DebugOptions(arguments: arguments), defaults: defaults,
            session: HASession(store: SignedIn(), transport: TwoCalendars()), keep: keep
        )
    }

    @Test func readsHomeAssistantWhileSignedInAndTheIPadOtherwise() {
        let sources = sources()
        let model = sources.makeModel()
        #expect(sources.kind == .iPad)

        #expect(sources.select(for: .signedIn(server), in: model))
        #expect(sources.kind == .homeAssistant)
        #expect(!sources.select(for: .signedIn(server), in: model))
        #expect(!sources.select(for: .signingIn, in: model))
        #expect(sources.kind == .homeAssistant)
        #expect(sources.select(for: .signedOut, in: model))
        #expect(sources.kind == .iPad)
    }

    @Test func keepsTheSampleCalendarWhateverHomeAssistantDoes() {
        let sources = sources(["-sample-calendar"])
        let model = sources.makeModel()

        #expect(!sources.select(for: .signedIn(server), in: model))
        #expect(sources.kind == .sample)
    }

    @Test func startsEachHomeAssistantLinkWithNothingFromTheLastOne() async throws {
        // Signed out, then linked again (maybe to another HA): calendars and
        // events read before must not stand in for the new link's.
        let sources = sources()
        let model = sources.makeModel()
        _ = sources.select(for: .signedIn(server), in: model)
        _ = try await sources.homeAssistant.listCalendars()
        #expect(await sources.homeAssistant.calendars.count == 2)

        _ = sources.select(for: .signedOut, in: model)
        _ = sources.select(for: .signedIn(server), in: model)

        #expect(await sources.homeAssistant.calendars.isEmpty)
    }

    @Test func aFamilyMembersCalendarsTakeTheirColour() async throws {
        var settings = PanelSettings.defaults
        settings.family = Family(members: [
            FamilyMember(name: "Mila", color: 6, picture: .default, calendars: ["calendar.mila"]),
        ])
        PanelSettingsStore(defaults: defaults).save(settings)
        CalendarColorChoices(defaults: defaults).choose(1, for: "calendar.mila")
        let sources = sources()
        _ = sources.select(for: .signedIn(server), in: sources.makeModel())

        let day = DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 86400)
        let events = try await sources.homeAssistant.read(day).events

        #expect(events.map(\.title) == ["Swimming"])
        #expect(events.first?.color == CalendarPalette.colors[6])
    }

    @Test func offersTheCalendarsOfTheSourceInUseToFamilyMembers() async {
        let sources = sources()
        _ = sources.select(for: .signedIn(server), in: sources.makeModel())

        #expect(await sources.choices() == [
            CalendarChoice(id: "calendar.family", name: "Family"),
            CalendarChoice(id: "calendar.mila", name: "Mila"),
        ])
    }

    @Test func offersTheSampleFamilysCalendarsWithTheSampleCalendar() async {
        let sources = sources(["-sample-calendar"])
        _ = sources.makeModel()

        #expect(await sources.choices()?.map(\.id) == SampleEvents.people.map(\.entityID))
    }

    @Test func keepsTheColourPickedForACalendarAndCanGoBackToAutomatic() {
        let colors = CalendarColorChoices(defaults: defaults)

        colors.choose(4, for: "calendar.mila")
        #expect(CalendarColorChoices(defaults: defaults).chosen == ["calendar.mila": 4])
        colors.choose(nil, for: "calendar.mila")

        #expect(CalendarColorChoices(defaults: defaults).chosen.isEmpty)
        #expect(CalendarColorChoices.stored(in: defaults).isEmpty)
    }

    @Test func showsTheEventsKeptForThisServerOnSwitchingToHomeAssistant() {
        let swimming = CalendarEvent(
            id: "1", title: "Swimming", start: Date(), end: Date().addingTimeInterval(3600), isAllDay: false,
            calendarID: "calendar.mila", color: EventColor(red: 0, green: 0.6, blue: 0.4)
        )
        let range = CalendarModel.homeRange(now: Date(), calendar: .autoupdatingCurrent)
        let keep = FakeKeep(KeptEvents(owner: server.url.absoluteString, savedAt: Date(), range: range, events: [swimming]))
        let sources = sources(keep: keep)
        let model = sources.makeModel()

        _ = sources.select(for: .signedIn(server), in: model)

        #expect(model.events == [swimming])
    }

    @Test func forgetsTheKeptEventsOnSigningOut() {
        let range = CalendarModel.homeRange(now: Date(), calendar: .autoupdatingCurrent)
        let keep = FakeKeep(KeptEvents(owner: server.url.absoluteString, savedAt: Date(), range: range, events: []))
        let sources = sources(keep: keep)
        let model = sources.makeModel()
        _ = sources.select(for: .signedIn(server), in: model)

        _ = sources.select(for: .signedOut, in: model)

        #expect(keep.kept == nil)
    }

    /// The Keychain couldn't be read at launch: that isn't signed out.
    @Test func keepsTheKeptEventsWhileTheSignInIsUnread() {
        let range = CalendarModel.homeRange(now: Date(), calendar: .autoupdatingCurrent)
        let keep = FakeKeep(KeptEvents(owner: server.url.absoluteString, savedAt: Date(), range: range, events: []))
        let sources = sources(keep: keep)
        let model = sources.makeModel()

        #expect(!sources.select(for: .unread, in: model))

        #expect(keep.kept != nil)
    }

    @Test func forgetsTheKeptEventsOnALaunchThatStartsSignedOut() {
        // A sign-out cut short (Hestia stopped after the Keychain was cleared)
        // leaves the file; the next launch, signed out from the start, drops it.
        let range = CalendarModel.homeRange(now: Date(), calendar: .autoupdatingCurrent)
        let keep = FakeKeep(KeptEvents(owner: server.url.absoluteString, savedAt: Date(), range: range, events: []))
        let sources = sources(keep: keep)
        let model = sources.makeModel()

        #expect(!sources.select(for: .signedOut, in: model))

        #expect(keep.kept == nil)
    }

    @Test func offersACalendarNoLongerThereSoItCanBeTurnedOff() {
        let listed = [CalendarChoice(id: "calendar.family", name: "Family")]

        #expect(listed.adding(["calendar.family"]) == listed)
        #expect(listed.adding(["calendar.family", "calendar.gone"]).map(\.id) == ["calendar.family", "calendar.gone"])
    }

    @Test func keepsNothingForThePretendHomeAssistant() async {
        let keep = FakeKeep()
        let sources = sources(["-sample-home-assistant"], keep: keep)
        let model = sources.makeModel()
        _ = sources.select(for: .signedIn(server), in: model)

        await model.start()

        #expect(keep.saves == 0)
    }
}
