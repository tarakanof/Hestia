import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// Every theme's Home puts a button on screen for every family member (#80),
/// and reports where it is, so one touch on Glance opens that member's page.
@MainActor
@Suite(.serialized)
struct ThemedHomeTests {
    /// The wall iPad, and what Active leaves beside the rail.
    private static let glance = CGSize(width: 1024, height: 768)
    private static let active = CGSize(width: 1024 - PanelRail.width - PanelRail.ruleWidth, height: 768)

    @Test(arguments: Theme.allCases, [0, 1, 4, 8])
    func homeShowsAButtonForEveryMember(theme: Theme, count: Int) async throws {
        for size in [Self.glance, Self.active] {
            let tiles = MemberSample.tiles(count)
            let frames = try await Self.memberFrames(theme: theme, family: Family(members: tiles.map(\.member)), size: size)

            #expect(frames.count == count, "\(theme) at \(size.width)")
            #expect(Set(frames.keys) == Set(tiles.map(\.id)))
            for frame in frames.values {
                if theme == .frame {
                    // Everyone and the names on the top right (#107), clear
                    // of the date row's buttons under them.
                    #expect(frame.width >= 100 && frame.height >= 43)
                    #expect(frame.height <= HomePeople.roomy)
                    let dateRow = HomeLayout.headerHeight(screen: size.height) - HomeDateRow.height / 2
                    #expect(frame.maxY <= dateRow)
                } else {
                    // A child's target, wholly on the screen.
                    #expect(frame.width >= 60 && frame.height >= 60)
                    // One slim row (#84).
                    #expect(frame.height <= 68)
                }
                #expect(frame.minX >= 0 && frame.maxX <= size.width)
                #expect(frame.minY >= 0 && frame.maxY <= size.height)
            }
        }
    }

    /// A long name shrinks or truncates in its button; it never pushes the
    /// button off the column or the screen (#92 review).
    @Test(arguments: Theme.allCases)
    func aLongNameStaysOnTheScreen(theme: Theme) async throws {
        var members = MemberSample.tiles(2).map(\.member)
        members[0].name = "Александра-Мария Константиновна Длинная"
        let size = Self.glance
        let frames = try await Self.memberFrames(theme: theme, family: Family(members: members), size: size)

        #expect(frames.count == 2)
        for frame in frames.values {
            #expect(frame.minX >= 0 && frame.maxX <= size.width, "\(theme): \(frame)")
        }
    }

    @Test func theRailKeepsItsClockOnlyWhereHomesBigClockIsNotShown() {
        #expect(!PanelRail.showsClock(on: .today, memberPage: false))
        // The weather screen is over Home.
        #expect(!PanelRail.showsClock(on: .weather, memberPage: false))
        #expect(PanelRail.showsClock(on: .calendar, memberPage: false))
        #expect(PanelRail.showsClock(on: .dashboard, memberPage: false))
        // A member's page covers Home and shows no time of its own.
        #expect(PanelRail.showsClock(on: .today, memberPage: true))
    }

    /// The rule above reaches the screen: Paper's and Dial's rails (#156).
    @Test(arguments: [Theme.paper, .dial])
    func theDrawnRailHasNoClockOnHome(theme: Theme) async throws {
        #expect(try await Self.railSays(theme: theme, on: .calendar, "25"))
        #expect(try await !Self.railSays(theme: theme, on: .today, "25"))
    }

    /// Whether any text of a rail drawn on a 25th has `text` in it.
    private static func railSays(theme: Theme, on screen: PanelScreen, _ text: String) async throws -> Bool {
        var rail = PanelRail(selected: screen, show: { _ in }, openSettings: {}, theme: theme)
        rail.fixedNow = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 16, minute: 7)))
        let accessibility = try AccessibilityTree()
        defer { accessibility.close() }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: PanelRail.width, height: 768))
        window.rootViewController = UIHostingController(rootView: rail)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 300_000_000)
        window.layoutIfNeeded()
        return AccessibilityTree.elements(in: window).contains { $0.accessibilityLabel?.contains(text) == true }
    }

    /// On Glance the waking touch takes a message's Done (#90 review): Frame's
    /// Home reports where each shown Done is, and the touch finds it there.
    @Test func homeReportsWhereEachMessagesDoneIs() async throws {
        var messages = PanelMessages()
        messages.receive(title: "Kitchen", message: "Dinner is ready", tag: nil, at: Date())
        let id = try #require(messages.all.first?.id)
        let frames = try await Self.memberFrames(
            theme: .frame, family: Family(members: MemberSample.tiles(2).map(\.member)), size: Self.glance,
            messages: messages.all, key: MessageDoneFrames.self
        )
        let done = try #require(frames[id])
        #expect(done.width >= 60 && done.height >= 60)
        #expect(MessageDoneFrames.message(at: CGPoint(x: done.midX, y: done.midY), in: frames) == id)
        #expect(MessageDoneFrames.message(at: .zero, in: frames) == nil)
    }

    private static func memberFrames<Key: PreferenceKey>(
        theme: Theme, family: Family, size: CGSize, messages: [PanelMessage] = [],
        key: Key.Type = MemberFrames.self
    ) async throws -> [UUID: CGRect] where Key.Value == [UUID: CGRect] {
        let session = SampleHomeAssistant.session()
        let found = Found()
        let home = ThemedGlance(
            theme: theme,
            calendar: CalendarSources(session: session).makeModel(),
            weather: WeatherModel.live(session: session),
            family: family,
            people: PeopleModel(link: SamplePeopleLink()),
            toDo: ToDoModel(link: NoLists(), onSignedOut: {}),
            messages: messages
        )
        .frame(width: size.width, height: size.height)
        .onPreferenceChange(key) { found.frames = $0 }
        .ignoresSafeArea()

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: home)
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 500_000_000)
        return found.frames
    }
}

private final class Found {
    var frames: [UUID: CGRect] = [:]
}

private struct NoLists: HAToDoLink {
    func toDoLists() async throws -> [HAToDoList] { [] }
    func toDoItems(in list: String) async throws -> [HAToDoItem] { [] }
    func subscribeToDo(_ list: String) async -> AsyncStream<HAToDoFeed> { AsyncStream { $0.finish() } }
    func setToDo(_ uid: String, in list: String, to status: HAToDoItem.Status) async throws {}
}
