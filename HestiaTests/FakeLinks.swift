import Foundation
import HestiaKit
@testable import Hestia

/// Plays Home Assistant's side of the link: the test pushes feed updates and
/// sees the service calls.
actor FakeEntityLink: HAEntityLink {
    private(set) var subscribed: [[String]] = []
    private(set) var calls: [HAServiceCall] = []
    /// Every subscription's feed, oldest first.
    private var feeds: [AsyncStream<HAEntityFeed>.Continuation] = []
    private var catalog: Result<[HAEntityState], HALinkError> = .success([])
    private var callResult: HALinkError?
    private(set) var catalogReads = 0
    private var house: Result<HAAreas, HALinkError> = .success(HAAreas(all: [], byEntity: [:]))
    private(set) var areaReads = 0
    /// While held, `areas()` and `states()` don't answer.
    private var held = false

    /// Like the real link, a cancelled request ends as an unreachable one.
    func states() async throws -> [HAEntityState] {
        catalogReads += 1
        let answer = catalog
        while held {
            if Task.isCancelled { throw HALinkError.unreachable }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        return try answer.get()
    }

    func areas() async throws -> HAAreas {
        areaReads += 1
        let answer = house
        while held { try? await Task.sleep(nanoseconds: 2_000_000) }
        return try answer.get()
    }

    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> {
        subscribed.append(entityIDs)
        let (stream, continuation) = AsyncStream<HAEntityFeed>.makeStream()
        feeds.append(continuation)
        return stream
    }

    func callService(_ call: HAServiceCall) async throws {
        calls.append(call)
        if let callResult { throw callResult }
    }

    /// To the newest subscription, or to the one at `index`.
    func push(_ update: HAEntityFeed, to index: Int? = nil) {
        (index.map { feeds[$0] } ?? feeds.last)?.yield(update)
    }
    func set(house: Result<HAAreas, HALinkError>) { self.house = house }
    func set(catalog: Result<[HAEntityState], HALinkError>) { self.catalog = catalog }
    func hold(_ on: Bool) { held = on }
    func failCalls(with problem: HALinkError) { callResult = problem }
}

/// A Home Assistant without to-do lists.
struct NoLists: HAToDoLink {
    func toDoLists() async throws -> [HAToDoList] { [] }
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> { AsyncStream { $0.finish() } }
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {}
}
