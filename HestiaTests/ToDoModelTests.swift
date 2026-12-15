import Foundation
import HestiaKit
import Testing
@testable import Hestia

/// Plays Home Assistant's side of the to-do link: the test pushes each list's
/// updates and decides how ticks are answered.
private actor FakeToDoLink: HAToDoLink {
    private(set) var subscribed: [String] = []
    private(set) var ticks: [(uid: String, list: String, status: HAToDoItem.Status)] = []
    private var feeds: [String: AsyncStream<HAToDoFeed>.Continuation] = [:]
    var catalog: Result<[HAToDoList], HALinkError> = .success([])
    private var tickResult: HALinkError?
    /// Holds each tick's answer until `answerTick()`.
    private var holdTicks = false
    /// Holds the catalog's answer until `answerCatalog()`.
    private var holdCatalog = false
    private var heldCatalog: CheckedContinuation<Void, Never>?
    private var held: [CheckedContinuation<Void, Never>] = []

    func toDoLists() async throws -> [HAToDoList] {
        let answer = catalog
        if holdCatalog { await withCheckedContinuation { heldCatalog = $0 } }
        return try answer.get()
    }
    func toDoItems(in list: String) async throws -> [HAToDoItem] { [] }

    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> {
        subscribed.append(list)
        let (stream, continuation) = AsyncStream<HAToDoFeed>.makeStream()
        feeds[list] = continuation
        return stream
    }

    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {
        ticks.append((uid, list, status))
        if holdTicks { await withCheckedContinuation { held.append($0) } }
        if let tickResult { throw tickResult }
    }

    func push(_ update: HAToDoFeed, to list: String) { feeds[list]?.yield(update) }
    func set(catalog: Result<[HAToDoList], HALinkError>) { self.catalog = catalog }
    func failTicks(with problem: HALinkError) { tickResult = problem }
    func holdTheTicks() { holdTicks = true }
    var heldTicks: Int { held.count }
    func holdTheCatalog() { holdCatalog = true }
    var catalogHeld: Bool { heldCatalog != nil }
    func answerCatalog() { heldCatalog?.resume(); heldCatalog = nil }
    func answerTick() { if !held.isEmpty { held.removeFirst().resume() } }
}

private let milk = HAToDoItem(uid: "u1", summary: "Milk", status: .needsAction)
private let bread = HAToDoItem(uid: "u2", summary: "Bread", status: .completed)

private func done(_ item: HAToDoItem) -> HAToDoItem {
    HAToDoItem(uid: item.uid, summary: item.summary, status: .completed)
}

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
struct ToDoModelTests {
    private let link = FakeToDoLink()

    /// A model following `todo.family`, live with milk and bread.
    private func liveModel(onSignedOut: @escaping () -> Void = {}) async -> (ToDoModel, Task<Void, Never>) {
        let model = ToDoModel(link: link, onSignedOut: onSignedOut)
        let following = Task { await model.follow("todo.family") }
        await eventually { await link.subscribed == ["todo.family"] }
        await link.push(.live([milk, bread]), to: "todo.family")
        await eventually { model.connection(of: "todo.family") == .live }
        return (model, following)
    }

    @Test func keepsAListsItemsWhileFollowingIt() async {
        let (model, following) = await liveModel()
        #expect(model.items(in: "todo.family") == [milk, bread])

        await link.push(.live([done(milk), bread]), to: "todo.family")
        await eventually { model.items(in: "todo.family").first?.isDone == true }

        // Offline: the last items stay.
        await link.push(.offline(.unreachable), to: "todo.family")
        await eventually { model.connection(of: "todo.family") == .offline }
        #expect(model.items(in: "todo.family") == [done(milk), bread])
        following.cancel()
    }

    /// The panel follows every member's list at once (#78), so Home's chore
    /// counts stay live; a list counts only while it is live.
    @Test func followsSeveralListsAndCountsOnlyLiveOnes() async {
        let model = ToDoModel(link: link)
        let following = Task { await model.follow(lists: ["todo.dasha", "todo.semia"]) }
        await eventually { await Set(link.subscribed) == ["todo.dasha", "todo.semia"] }
        #expect(model.liveItems(in: "todo.dasha") == nil)

        await link.push(.live([milk, bread]), to: "todo.dasha")
        await link.push(.live([bread]), to: "todo.semia")
        await eventually { model.liveItems(in: "todo.semia") == [bread] }
        #expect(model.liveItems(in: "todo.dasha") == [milk, bread])

        // A tick anywhere shows at once in the count.
        await model.toggle(milk.uid, in: "todo.dasha")
        #expect(model.liveItems(in: "todo.dasha")?.first?.isDone == true)

        // Offline: the count goes rather than show a stale one.
        await link.push(.offline(.unreachable), to: "todo.dasha")
        await eventually { model.connection(of: "todo.dasha") == .offline }
        #expect(model.liveItems(in: "todo.dasha") == nil)
        following.cancel()
    }

    @Test func saysWhyAListShowsNothingOrCannotBeTicked() async {
        let model = ToDoModel(link: link)
        #expect(model.statusMessage(in: "todo.dasha") == String(localized: "Connecting to Home Assistant…"))

        let following = Task { await model.follow("todo.dasha") }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.live([]), to: "todo.dasha")
        await eventually { model.connection(of: "todo.dasha") == .live }
        #expect(model.statusMessage(in: "todo.dasha") == String(localized: "Nothing on this list."))

        await link.push(.live([milk]), to: "todo.dasha")
        await eventually { !model.items(in: "todo.dasha").isEmpty }
        #expect(model.statusMessage(in: "todo.dasha") == nil)

        await link.failTicks(with: .failed(code: "unauthorized"))
        await model.toggle(milk.uid, in: "todo.dasha")
        #expect(model.statusMessage(in: "todo.dasha") == String(localized: "Home Assistant didn't accept the tick."))

        await link.push(.offline(.failed(code: "not_found")), to: "todo.dasha")
        await eventually { model.connection(of: "todo.dasha") == .missing }
        #expect(model.statusMessage(in: "todo.dasha") == String(localized: "Home Assistant has no such list, or the panel may not read it."))
        following.cancel()
    }

    @Test func aListFollowedAgainAfterANewSignInGoesLive() async {
        let (model, following) = await liveModel()
        let before = model.generation

        model.signInChanged()
        // The old follow ends at its first update from the earlier sign-in.
        await link.push(.live([milk]), to: "todo.family")
        await following.value
        #expect(model.generation != before)
        #expect(model.connection(of: "todo.family") == .connecting)

        // What a view keyed on `generation` does next.
        let again = Task { await model.follow("todo.family") }
        await eventually { await link.subscribed.count == 2 }
        await link.push(.live([bread]), to: "todo.family")
        await eventually { model.connection(of: "todo.family") == .live }
        #expect(model.items(in: "todo.family") == [bread])
        again.cancel()
    }

    @Test func aListHADoesNotHaveShowsAsMissing() async {
        let model = ToDoModel(link: link)
        let following = Task { await model.follow("todo.dasha") }
        await eventually { await !link.subscribed.isEmpty }
        await link.push(.offline(.failed(code: "not_found")), to: "todo.dasha")
        await eventually { model.connection(of: "todo.dasha") == .missing }
        #expect(model.items(in: "todo.dasha").isEmpty)
        following.cancel()
    }

    @Test func aTickShowsAtOnceAndStaysOnceHAConfirms() async {
        let (model, following) = await liveModel()
        await link.holdTheTicks()

        let tick = Task { await model.toggle("u1", in: "todo.family") }
        await eventually { await link.heldTicks == 1 }
        // Shown done before HA answers, and can't be tapped again meanwhile.
        #expect(model.items(in: "todo.family").first?.isDone == true)
        #expect(model.isPending("u1", in: "todo.family"))
        await model.toggle("u1", in: "todo.family")
        #expect(await link.ticks.count == 1)

        await link.answerTick()
        await tick.value
        #expect(await link.ticks.map(\.status) == [.completed])
        #expect(await link.ticks.first?.list == "todo.family")
        #expect(!model.isPending("u1", in: "todo.family"))
        // HA's update hasn't come yet: still shown done.
        #expect(model.items(in: "todo.family").first?.isDone == true)

        await link.push(.live([done(milk), bread]), to: "todo.family")
        await eventually { model.items(in: "todo.family") == [done(milk), bread] }
        #expect(model.problem(in: "todo.family") == nil)
        following.cancel()
    }

    @Test func untickingADoneItemOpensItAgain() async {
        let (model, following) = await liveModel()
        await model.toggle("u2", in: "todo.family")
        #expect(await link.ticks.map(\.status) == [.needsAction])
        #expect(model.items(in: "todo.family").last?.isDone == false)
        following.cancel()
    }

    @Test func aTickHARefusesIsRolledBack() async {
        let (model, following) = await liveModel()
        await link.failTicks(with: .failed(code: "unauthorized"))

        await model.toggle("u1", in: "todo.family")
        #expect(model.items(in: "todo.family").first?.isDone == false)
        #expect(model.problem(in: "todo.family") == .refused)
        #expect(!model.isPending("u1", in: "todo.family"))
        following.cancel()
    }

    @Test func aTickThatDoesNotReachHAIsRolledBack() async {
        let (model, following) = await liveModel()
        await link.failTicks(with: .offline)

        await model.toggle("u1", in: "todo.family")
        #expect(model.items(in: "todo.family").first?.isDone == false)
        #expect(model.problem(in: "todo.family") == .unreachable)
        following.cancel()
    }

    @Test func anUpdateWhileATickIsOnItsWayKeepsTheTickShown() async {
        let (model, following) = await liveModel()
        await link.holdTheTicks()
        let tick = Task { await model.toggle("u1", in: "todo.family") }
        await eventually { await link.heldTicks == 1 }

        // Someone added an item on a phone meanwhile.
        let eggs = HAToDoItem(uid: "u3", summary: "Eggs", status: .needsAction)
        await link.push(.live([milk, bread, eggs]), to: "todo.family")
        await eventually { model.items(in: "todo.family").count == 3 }
        #expect(model.items(in: "todo.family").first?.isDone == true)

        await link.answerTick()
        await tick.value
        following.cancel()
    }

    @Test func aTickThatFailsAfterTheSignInChangedLeavesNoProblem() async {
        let (model, following) = await liveModel()
        await link.holdTheTicks()
        await link.failTicks(with: .offline)
        let tick = Task { await model.toggle("u1", in: "todo.family") }
        await eventually { await link.heldTicks == 1 }

        model.signInChanged()
        await link.answerTick()
        await tick.value
        #expect(model.problem(in: "todo.family") == nil)
        following.cancel()
    }

    @Test func noTicksWhileTheListIsNotLive() async {
        let (model, following) = await liveModel()
        await link.push(.offline(.unreachable), to: "todo.family")
        await eventually { model.connection(of: "todo.family") == .offline }

        await model.toggle("u1", in: "todo.family")
        #expect(await link.ticks.isEmpty)
        following.cancel()
    }

    @Test func aSignedOutLinkTellsTheSignInAndForgetsTheItems() async {
        var signedOut = 0
        let (model, following) = await liveModel(onSignedOut: { signedOut += 1 })
        await link.push(.signedOut, to: "todo.family")
        await eventually { model.connection(of: "todo.family") == .signedOut }
        #expect(signedOut == 1)

        model.signInChanged()
        #expect(model.items(in: "todo.family").isEmpty)
        following.cancel()
    }

    @Test func aListThatGoesMissingDropsItsItems() async {
        let (model, following) = await liveModel()
        await link.failTicks(with: .failed(code: "not_found"))
        await model.toggle("u1", in: "todo.family")
        #expect(model.problem(in: "todo.family") == .refused)

        await link.push(.offline(.failed(code: "not_found")), to: "todo.family")
        await eventually { model.connection(of: "todo.family") == .missing }
        #expect(model.items(in: "todo.family").isEmpty)
        #expect(model.problem(in: "todo.family") == nil)
        following.cancel()
    }

    @Test func aFailedTickShowsOnlyOnItsList() async {
        let (model, following) = await liveModel()
        await link.failTicks(with: .failed(code: "unauthorized"))
        await model.toggle("u1", in: "todo.family")
        #expect(model.problem(in: "todo.family") == .refused)
        #expect(model.problem(in: "todo.shopping_list") == nil)
        following.cancel()
    }

    @Test func anUpdateFromBeforeTheSignInChangedIsNotShown() async {
        let (model, following) = await liveModel()
        model.signInChanged()
        await link.push(.live([milk]), to: "todo.family")
        // The follow ends instead of showing the old server's items.
        await following.value
        #expect(model.items(in: "todo.family").isEmpty)
        #expect(model.connection(of: "todo.family") == .connecting)
    }

    @Test func aCatalogFromBeforeTheSignInChangedIsNotShown() async {
        let family = HAToDoList(entityID: "todo.family", name: "Family")
        await link.set(catalog: .success([family]))
        await link.holdTheCatalog()
        let model = ToDoModel(link: link)
        let loading = Task { await model.loadCatalog() }
        await eventually { await link.catalogHeld }

        model.signInChanged()
        await link.answerCatalog()
        await loading.value
        #expect(model.catalog == .idle)
    }

    @Test func listsHAsToDoListsForSettings() async {
        let family = HAToDoList(entityID: "todo.family", name: "Family")
        await link.set(catalog: .success([family]))
        let model = ToDoModel(link: link)

        await model.loadCatalog()
        #expect(model.catalog == .loaded([family]))

        await link.set(catalog: .failure(.unreachable))
        await model.loadCatalog()
        #expect(model.catalog == .failed)
    }
}
