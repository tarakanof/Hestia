import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Plays Home Assistant's side of the link: the test pushes feed updates.
private actor FakeLink: HAEntityLink {
    private(set) var subscribed: [[String]] = []
    private var feed: AsyncStream<HAEntityFeed>.Continuation?
    private var catalog: Result<[HAEntityState], HALinkError> = .success([])

    func states() async throws -> [HAEntityState] { try catalog.get() }
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
    func callService(_ call: HAServiceCall) async throws {}

    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        subscribed.append(entityIDs)
        let (stream, continuation) = AsyncStream<HAEntityFeed>.makeStream()
        feed = continuation
        return stream
    }

    func push(_ update: HAEntityFeed) { feed?.yield(update) }
    func set(catalog: Result<[HAEntityState], HALinkError>) { self.catalog = catalog }
}

@MainActor
private func eventually(_ condition: @MainActor () async -> Bool) async {
    for _ in 0..<500 {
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
