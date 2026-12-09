import Foundation
import HestiaKit
import Testing
import UIKit
@testable import Hestia

/// Plays Home Assistant's side of the link: the test pushes feed updates and
/// sees the service calls.
private actor FakeLink: HAEntityLink {
    private(set) var subscribed: [[String]] = []
    private(set) var calls: [HAServiceCall] = []
    private var feed: AsyncStream<HAEntityFeed>.Continuation?
    var catalog: Result<[HAEntityState], HALinkError> = .success([])
    var callResult: HALinkError?

    func states() async throws -> [HAEntityState] { try catalog.get() }

    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        subscribed.append(entityIDs)
        let (stream, continuation) = AsyncStream<HAEntityFeed>.makeStream()
        feed = continuation
        return stream
    }

    func callService(_ call: HAServiceCall) async throws {
        calls.append(call)
        if let callResult { throw callResult }
    }

    func push(_ update: HAEntityFeed) { feed?.yield(update) }
    func set(catalog: Result<[HAEntityState], HALinkError>) { self.catalog = catalog }
    func failCalls(with problem: HALinkError) { callResult = problem }
}

private final class MemoryButtons: HAButtonStore {
    var ids: [String] = []
    func load() -> [String] { ids }
    func save(_ ids: [String]) { self.ids = ids }
}

private let kitchen = HAEntityState(entityID: "light.kitchen", state: "on", attributes: ["friendly_name": .string("Kitchen")])
private let outside = HAEntityState(entityID: "sensor.outside", state: "4.5", attributes: ["unit_of_measurement": .string("°C")])

/// Waits for the model to catch up with something pushed on another actor.
@MainActor
private func eventually(_ condition: @MainActor () async -> Bool) async {
    for _ in 0..<500 {
        if await condition() { return }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    Issue.record("condition never held")
}

@MainActor
struct HAButtonsModelTests {
    private let link = FakeLink()
    private let store = MemoryButtons()

    @Test func followsTheChosenEntitiesAndGreysThemWhileOffline() async {
        store.ids = ["light.kitchen", "sensor.outside"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await link.subscribed == [["light.kitchen", "sensor.outside"]] }

        await link.push(.live(["light.kitchen": kitchen, "sensor.outside": outside]))
        await eventually { model.connection == .live }
        #expect(model.buttons.map(\.entityID) == ["light.kitchen", "sensor.outside"])
        #expect(model.buttons.first?.state == kitchen)

        await link.push(.offline(.unreachable))
        await eventually { model.connection == .offline }
        // The last states stay, greyed.
        #expect(model.buttons.first?.state == kitchen)
        following.cancel()
    }

    @Test func aChosenEntityHANoLongerHasShowsAsMissing() async {
        store.ids = ["light.gone"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live([:]))
        await eventually { model.connection == .live }
        #expect(model.buttons.map(\.entityID) == ["light.gone"])
        #expect(model.buttons.first?.state == nil)
        following.cancel()
    }

    @Test func aTapSendsTheEntitysServiceCall() async {
        store.ids = ["light.kitchen"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["light.kitchen": kitchen]))
        await eventually { model.connection == .live }

        await model.tap("light.kitchen")
        #expect(await link.calls == [HAServiceCall(domain: "light", service: "toggle", entityID: "light.kitchen")])
        #expect(model.problem == nil)
        #expect(model.pending.isEmpty)
        following.cancel()
    }

    @Test func aFailedTapSaysSo() async {
        store.ids = ["light.kitchen"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["light.kitchen": kitchen]))
        await eventually { model.connection == .live }
        await link.failCalls(with: .offline)

        await model.tap("light.kitchen")
        #expect(model.problem == .unreachable)

        // The link dropped and came back: the note goes.
        await link.push(.offline(.unreachable))
        await eventually { model.connection == .offline }
        await link.push(.live(["light.kitchen": kitchen]))
        await eventually { model.connection == .live }
        #expect(model.problem == nil)
        following.cancel()
    }

    @Test func aDisplayOnlyEntityIgnoresTaps() async {
        store.ids = ["sensor.outside"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["sensor.outside": outside]))
        await eventually { model.connection == .live }

        await model.tap("sensor.outside")
        #expect(await link.calls.isEmpty)
        following.cancel()
    }

    @Test func saysSoWhenHAKeepsRefusingTheSignIn() async {
        store.ids = ["light.kitchen"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await link.subscribed.count == 1 }

        await link.push(.refused)
        await eventually { model.connection == .refused }
        following.cancel()
    }

    @Test func signedOutIsItsOwnState() async {
        store.ids = ["light.kitchen"]
        let model = HAButtonsModel(link: link, store: store)
        let following = Task { await model.follow() }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.signedOut)
        await eventually { model.connection == .signedOut }
        following.cancel()
    }

    @Test func choosingButtonsIsKeptOnTheIPad() {
        let model = HAButtonsModel(link: link, store: store)
        model.add("light.kitchen")
        model.add("sensor.outside")
        model.add("scene.movie")
        model.move(from: IndexSet(integer: 2), to: 0)
        model.remove(at: IndexSet(integer: 2))
        #expect(store.ids == ["scene.movie", "light.kitchen"])
        #expect(HAButtonsModel(link: link, store: store).chosen.ids == ["scene.movie", "light.kitchen"])
        model.toggle("light.kitchen")
        #expect(store.ids == ["scene.movie"])
    }

    @Test func listsHAsEntitiesForSettings() async {
        await link.set(catalog: .success([outside, kitchen]))
        let model = HAButtonsModel(link: link, store: store)
        await model.loadCatalog()
        #expect(model.catalog == .loaded([outside, kitchen]))

        // Asked again, it fetches a fresh list (entities added in HA since).
        await link.set(catalog: .success([kitchen]))
        await model.loadCatalog()
        #expect(model.catalog == .loaded([kitchen]))

        await link.set(catalog: .failure(.unreachable))
        await model.loadCatalog()
        #expect(model.catalog == .failed)
    }

    @Test func reportsEverySignOutItFinds() async {
        var reported = 0
        store.ids = ["light.kitchen"]
        let model = HAButtonsModel(link: link, store: store, onSignedOut: { reported += 1 })

        await link.set(catalog: .failure(.signedOut))
        await model.loadCatalog()
        #expect(reported == 1)

        let following = Task { await model.follow() }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live(["light.kitchen": kitchen]))
        await eventually { model.connection == .live }
        await link.failCalls(with: .signedOut)
        await model.tap("light.kitchen")
        #expect(reported == 2)

        await link.push(.signedOut)
        await eventually { reported == 3 }
        following.cancel()
    }

    @Test func forgetsTheOldServersEntitiesWhenTheSignInChanges() async {
        await link.set(catalog: .success([kitchen]))
        let model = HAButtonsModel(link: link, store: store)
        await model.loadCatalog()
        model.signInChanged()
        #expect(model.catalog == .idle)
        #expect(model.states.isEmpty)
    }

    @Test func everyButtonSymbolExists() {
        let entities = ["light", "switch", "fan", "input_boolean", "scene", "script", "cover", "lock",
                        "sensor", "binary_sensor", "climate", "media_player", "vacuum", "other"]
            .flatMap { domain in
                ["on", "off", "open", "closed", "locked", "unlocked"].map {
                    HAEntityState(entityID: "\(domain).x", state: $0)
                }
            }
        for entity in entities {
            #expect(UIImage(systemName: entity.symbol) != nil, "\(entity.symbol)")
        }
    }

    @Test(arguments: [
        ("light.a", "on", "On"), ("switch.a", "off", "Off"), ("cover.a", "opening", "Opening…"),
        ("lock.a", "locked", "Locked"), ("sensor.a", "4.5", "4.5 °C"), ("light.a", "unavailable", "Unavailable"),
        ("scene.a", "2026-12-01T10:00:00+00:00", "Tap to start"), ("script.a", "on", "Running"),
    ])
    func describesTheState(id: String, state: String, text: String) {
        let unit: [String: JSONValue] = id.hasPrefix("sensor") ? ["unit_of_measurement": .string("°C")] : [:]
        #expect(HAEntityState(entityID: id, state: state, attributes: unit).stateText == text)
    }
}
