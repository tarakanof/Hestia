import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Plays Home Assistant's side of the link: the test pushes feed updates.
private actor FakeLink: HAEntityLink {
    private(set) var subscribed: [[String]] = []
    /// Every subscription's feed, oldest first.
    private var feeds: [AsyncStream<HAEntityFeed>.Continuation] = []
    private var catalog: Result<[HAEntityState], HALinkError> = .success([])

    private(set) var catalogReads = 0
    /// While held, `states()` doesn't answer.
    private var held = false

    /// Like the real link, a cancelled request ends as an unreachable one.
    func states() async throws -> [HAEntityState] {
        catalogReads += 1
        while held {
            if Task.isCancelled { throw HALinkError.unreachable }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        return try catalog.get()
    }
    func hold(_ on: Bool) { held = on }
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
    func callService(_ call: HAServiceCall) async throws {}

    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        subscribed.append(entityIDs)
        let (stream, continuation) = AsyncStream<HAEntityFeed>.makeStream()
        feeds.append(continuation)
        return stream
    }

    /// To the newest subscription, or to the one at `index`.
    func push(_ update: HAEntityFeed, to index: Int? = nil) {
        (index.map { feeds[$0] } ?? feeds.last)?.yield(update)
    }
    func set(catalog: Result<[HAEntityState], HALinkError>) { self.catalog = catalog }
}

@MainActor
private func eventually(_ condition: @MainActor () async -> Bool) async {
    for _ in 0..<5000 {
        if await condition() { return }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    Issue.record("condition never held")
}

private let anna = FamilyMember(name: "Anna", color: 1, picture: .default, person: "person.anna")
private let boris = FamilyMember(name: "Boris", color: 2, picture: .default, person: "person.boris")
private let vera = FamilyMember(name: "Vera", color: 3, picture: .default)
private let family = Family(members: [anna, vera, boris])

private func person(_ id: String, _ state: String, name: String? = nil) -> HAEntityState {
    HAEntityState(entityID: id, state: state, attributes: name.map { ["friendly_name": .string($0)] } ?? [:])
}

@MainActor
struct PeopleModelTests {
    private let link = FakeLink()

    @Test func followsTheLinkedPersonsAndShowsWhereTheyAre() async {
        let model = PeopleModel(link: link)
        let following = Task { await model.follow(family.personIDs) }
        await eventually { await link.subscribed == [["person.anna", "person.boris"]] }

        await link.push(.live(["person.anna": person("person.anna", "home"), "person.boris": person("person.boris", "Work")]))
        await eventually { model.connection == .live }
        #expect(model.rows(for: family, at: .now).map(\.member.name) == ["Anna", "Boris"])
        #expect(model.rows(for: family, at: .now).map(\.place) == [.home, .zone("Work")])

        // Down and trying again: the last places stay.
        await link.push(.offline(.unreachable))
        await eventually { model.connection == .offline }
        #expect(model.rows(for: family, at: .now).map(\.place) == [.home, .zone("Work")])
        following.cancel()
    }

    @Test func noColumnWhileSignedOutOrWithNobodyLinked() async {
        var signedOut = false
        let model = PeopleModel(link: link, onSignedOut: { signedOut = true })
        #expect(model.rows(for: Family(members: [vera]), at: .now).isEmpty)

        let following = Task { await model.follow(family.personIDs) }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.signedOut)
        await eventually { model.connection == .signedOut }
        #expect(model.rows(for: family, at: .now).isEmpty)
        #expect(signedOut)
        following.cancel()
    }

    @Test func nobodyLinkedFollowsNothing() async {
        let model = PeopleModel(link: link)
        await model.follow([])
        #expect(await link.subscribed.isEmpty)
    }

    @Test func aNewSignInForgetsTheOldPlaces() async {
        let model = PeopleModel(link: link)
        let following = Task { await model.follow(family.personIDs) }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["person.anna": person("person.anna", "home")]))
        await eventually { model.connection == .live }

        model.signInChanged()
        // An update for the old sign-in, still on its way, isn't shown.
        await link.push(.live(["person.anna": person("person.anna", "not_home")]))
        await following.value
        #expect(model.rows(for: family, at: .now).map(\.place) == [.unknown, .unknown])
        #expect(model.generation == 1)
    }

    /// HA counts each refused login toward a ban: after it refused the panel
    /// twice, following again must not try until the sign-in changes.
    @Test func aRefusalSticksUntilTheSignInChanges() async {
        let model = PeopleModel(link: link)
        let following = Task { await model.follow(family.personIDs) }
        await eventually { await link.subscribed.count == 1 }
        await link.push(.refused)
        await eventually { model.connection == .refused }
        following.cancel()
        await following.value

        await model.follow(family.personIDs)
        #expect(await link.subscribed.count == 1)

        model.signInChanged()
        let again = Task { await model.follow(family.personIDs) }
        await eventually { await link.subscribed.count == 2 }
        again.cancel()
    }

    /// Places HA hasn't confirmed for a while are dashes, not the last ones sent.
    @Test func placesTurnToDashesOnceTheLinkHasBeenDownForAWhile() async {
        var now = Date(timeIntervalSince1970: 1_797_206_400)
        let model = PeopleModel(link: link, now: { now })
        let following = Task { await model.follow(family.personIDs) }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["person.anna": person("person.anna", "home"), "person.boris": person("person.boris", "Work")]))
        await eventually { model.connection == .live }

        let lost = now
        await link.push(.offline(.unreachable))
        await eventually { model.connection == .offline }
        now = lost.addingTimeInterval(10 * 60)
        // Still trying: a reconnect doesn't move when the link was lost.
        await link.push(.connecting)
        await eventually { model.connection == .connecting }
        #expect(model.rows(for: family, at: lost.addingTimeInterval(PeopleModel.staleAfter - 1)).map(\.place) == [.home, .zone("Work")])
        #expect(model.rows(for: family, at: lost.addingTimeInterval(PeopleModel.staleAfter)).map(\.place) == [.unknown, .unknown])

        await link.push(.live(["person.anna": person("person.anna", "not_home")]))
        await eventually { model.connection == .live }
        #expect(model.rows(for: family, at: now).map(\.place) == [.away, .unknown])
        following.cancel()
    }

    /// A clock set backwards must not keep old places on the wall.
    @Test func aClockSetBackwardsExpiresThePlaces() async {
        let lost = Date(timeIntervalSince1970: 1_797_206_400)
        let model = PeopleModel(link: link, now: { lost })
        let following = Task { await model.follow(family.personIDs) }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["person.anna": person("person.anna", "home")]))
        await eventually { model.connection == .live }
        await link.push(.offline(.unreachable))
        await eventually { model.connection == .offline }

        #expect(model.rows(for: family, at: lost.addingTimeInterval(-3600)).map(\.place) == [.unknown, .unknown])
        following.cancel()
    }

    /// Home's clock ticks each minute: a loss partway through the minute
    /// keeps the places, not a minute of dashes on every blip.
    @Test func aLossLaterInTheMinuteKeepsThePlaces() async {
        let minute = Date(timeIntervalSince1970: 1_797_206_400)
        let lost = minute.addingTimeInterval(37)
        let model = PeopleModel(link: link, now: { lost })
        let following = Task { await model.follow(family.personIDs) }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["person.anna": person("person.anna", "home")]))
        await eventually { model.connection == .live }
        await link.push(.connecting)
        await eventually { model.connection == .connecting }

        #expect(model.rows(for: family, at: minute).map(\.place) == [.home, .unknown])
        following.cancel()
    }

    /// A new list of persons starts a new follow; an update the old one
    /// already had on its way must not overwrite the new one's.
    @Test func anUpdateFromASupersededFollowIsDropped() async {
        let model = PeopleModel(link: link)
        let first = Task { await model.follow(["person.anna"]) }
        await eventually { await link.subscribed.count == 1 }
        let second = Task { await model.follow(family.personIDs) }
        await eventually { await link.subscribed.count == 2 }
        await link.push(.live(["person.anna": person("person.anna", "home"), "person.boris": person("person.boris", "Work")]), to: 1)
        await eventually { model.connection == .live }

        await link.push(.live(["person.anna": person("person.anna", "not_home")]), to: 0)
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(model.rows(for: family, at: .now).map(\.place) == [.home, .zone("Work")])
        first.cancel()
        second.cancel()
    }

    @Test func aCancelledListOfPersonsIsNoFailure() async {
        let anna = person("person.anna", "home")
        await link.set(catalog: .success([anna]))
        await link.hold(true)
        let model = PeopleModel(link: link)
        let first = Task { await model.loadCatalog() }
        await eventually { await link.catalogReads == 1 }
        first.cancel()
        await first.value
        #expect(model.catalog == .loading)

        await link.hold(false)
        await model.loadCatalog()
        await link.hold(true)
        let refresh = Task { await model.loadCatalog() }
        await eventually { await link.catalogReads == 3 }
        refresh.cancel()
        await refresh.value
        #expect(model.catalog == .loaded([anna]))
    }

    @Test func settingsListsHAsPersonsByName() async {
        await link.set(catalog: .success([
            person("person.zoe", "home", name: "Zoe"), person("light.kitchen", "on"),
            person("person.adam", "home", name: "Adam"),
        ]))
        let model = PeopleModel(link: link)
        await model.loadCatalog()
        #expect(model.catalog == .loaded([person("person.adam", "home", name: "Adam"), person("person.zoe", "home", name: "Zoe")]))

        await link.set(catalog: .failure(.unreachable))
        model.signInChanged()
        await model.loadCatalog()
        #expect(model.catalog == .failed)
    }
}
