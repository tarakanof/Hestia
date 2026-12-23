import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The week's chores on Frame's Home (#110). The chores are made up.
@MainActor
@Suite(.serialized)
struct HomeChoresTests {
    nonisolated private static let glance = CGSize(width: 1024, height: 768)
    nonisolated private static let active = CGSize(width: 1024 - 61, height: 768)
    /// Friday 11 September 2026, before school.
    private static var now: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 11, hour: 8, minute: 20))!
    }

    private static let three = Array(FamilySample.items.prefix(3))

    private static func list(_ items: [HAToDoItem], canTick: Bool = true, status: String? = nil, stars: ChoreStars? = nil) -> PersonToDo {
        PersonToDo(items: items, status: status, pending: [], canTick: canTick, stars: stars)
    }

    /// Mila's Home, `offset` days from today.
    private static func home(_ chores: PersonToDo, day offset: Int = 0, member: FamilyMember = FamilySample.mila) -> GlanceContent {
        let family = FamilySample.school()
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: offset, to: now)!
        return GlanceContent(
            now: now, access: .granted,
            days: HomeLayout.days(
                [], family: family, member: member.id, theme: .frame, browsed: offset == 0 ? nil : day,
                count: CalendarModel.dayCount, now: now, calendar: calendar
            ),
            calendar: calendar, weather: SampleWeather.report(now: now), family: family,
            members: family.members.map { MemberTile(member: $0) }, filter: member.id, chores: chores
        )
    }

    private static func hosted(
        _ view: some View, _ size: CGSize, _ body: (UIView) async throws -> Void
    ) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea())
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 500_000_000)
        try await body(host.view)
    }

    private static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .app, locale: .app)
    }

    private static func labels(_ view: UIView) -> [String] {
        AccessibilityTree.elements(in: view).compactMap(\.accessibilityLabel)
    }

    /// Three ordinary chores show whole, above the next school day, with the
    /// menu button's rail shut and open.
    @Test(arguments: [glance, active], [false, true])
    func threeChoresFitAboveTheNextSchoolDay(size: CGSize, withStars: Bool) async throws {
        let found = Found()
        let stars = withStars ? ChoreStars(banked: 11, today: 1, goal: 20, reward: "Cinema") : nil
        let home = Self.home(Self.list(Self.three, stars: stars))
            .environment(\.menuButtonShown, size == Self.glance)
            .onPreferenceChange(ChoreRowFrames.self) { found.rows = $0 }
            .onPreferenceChange(ChoreCardFrame.self) { found.card = $0 }
            .onPreferenceChange(SchoolDayFrames.self) { found.school = $0 }
        try await Self.hosted(home, size) { _ in }

        #expect(found.rows.count == 3)
        let next = try #require(found.school.values.first?.frame)
        for row in found.rows.values {
            #expect(row.height >= 44)
            #expect(row.maxY <= found.card.maxY, "\(row) in \(found.card)")
        }
        #expect(found.card.maxY < next.minY)
        #expect(found.card.minX == next.minX)
        #expect(found.card.width == next.width)
        #expect(next.maxY <= size.height - 14)
    }

    @Test(arguments: [(0, 0), (1, 1), (3, 3)])
    func theHeadingCountsTheDoneOnes(done: Int, total: Int) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let items = (0..<total).map {
            HAToDoItem(uid: "\($0)", summary: "Chore \($0)", status: $0 < done ? .completed : .needsAction)
        }
        try await Self.hosted(Self.home(Self.list(items)), Self.glance) { view in
            let heading = try #require(AccessibilityTree.elements(in: view).first {
                $0.accessibilityLabel?.hasPrefix(Self.text("Chores this week")) == true
            })
            #expect(heading.accessibilityTraits.contains(.header))
            // An empty list has nothing to count.
            #expect((heading.accessibilityValue ?? "") == (total == 0 ? "" : Self.text("\(done) of \(total)")))
        }
    }

    /// A list that isn't live keeps its items, says why, and counts nothing.
    @Test func anOfflineListSaysSoAboveTheItems() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let found = Found()
        let home = Self.home(Self.list(Self.three, canTick: false, status: "Offline for now"))
            .onPreferenceChange(ChoreRowFrames.self) { found.rows = $0 }
        try await Self.hosted(home, Self.glance) { view in
            let elements = AccessibilityTree.elements(in: view)
            let status = try #require(elements.first { $0.accessibilityLabel == "Offline for now" })
            #expect(status.accessibilityFrame.maxY <= (found.rows.values.map(\.minY).min() ?? 0))
            let heading = try #require(elements.first {
                $0.accessibilityLabel?.hasPrefix(Self.text("Chores this week")) == true
            })
            #expect((heading.accessibilityValue ?? "").isEmpty)
        }
    }

    /// Another week, past or coming, still shows this week's list and says so.
    @Test(arguments: [(0, false), (-4, false), (-7, true), (3, true)])
    func anotherWeekIsToldItIsTheCurrentOne(offset: Int, told: Bool) async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        try await Self.hosted(Self.home(Self.list(Self.three), day: offset), Self.glance) { view in
            let labels = Self.labels(view)
            #expect(labels.contains { $0.contains(Self.text("Current week")) } == told, "\(labels)")
            #expect(labels.contains { $0.hasPrefix("Feed the cat") })
        }
    }

    /// The next person's list takes the place at once: nothing of the earlier
    /// one stays, and their finished list is no celebration.
    @Test func switchingPeopleDropsTheEarlierList() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let switcher = Switcher(Self.home(Self.list(Self.three)))
        try await Self.hosted(SwitchedHome(switcher: switcher), Self.glance) { view in
            let finished = [HAToDoItem(uid: "9", summary: "Water the plants", status: .completed)]
            switcher.home = Self.home(Self.list(finished), member: FamilySample.dad)
            try await Task.sleep(nanoseconds: 50_000_000)
            let labels = Self.labels(view)
            #expect(!labels.contains { $0.hasPrefix("Feed the cat") }, "\(labels)")
            #expect(labels.contains { $0.hasPrefix("Water the plants") })
            #expect(!labels.contains(Self.text("All done!")))
        }
    }
}

private final class Found {
    var rows: [String: CGRect] = [:]
    var card = CGRect.zero
    var school: [UUID: SchoolDayFrame] = [:]
}

private final class Switcher: ObservableObject {
    @Published var home: GlanceContent
    init(_ home: GlanceContent) { self.home = home }
}

private struct SwitchedHome: View {
    @ObservedObject var switcher: Switcher
    var body: some View { switcher.home }
}
