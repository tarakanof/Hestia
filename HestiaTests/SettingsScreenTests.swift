import HestiaKit
import SwiftUI
import Testing
import UIKit
@testable import Hestia

/// The rules of ADR 0009 that code can hold to.
@MainActor
struct SettingsScreenTests {
    /// A draft must not be lost to a tap on another area or on Done.
    @Test func pagesWithADraftHoldTheListOfAreas() {
        #expect(SettingsRoute.member(nil).isEditor)
        #expect(SettingsRoute.timetable(UUID()).isEditor)
        #expect(SettingsRoute.countdown(UUID()).isEditor)
        #expect(!SettingsRoute.buttons.isEditor)
        #expect(!SettingsRoute.pin.isEditor)
    }

    /// The log says which page, never whose.
    @Test func theLogNamesNoOne() {
        let id = UUID()
        for route in [SettingsRoute.member(id), .timetable(id), .countdown(id)] {
            #expect(!route.logName.contains(id.uuidString))
        }
    }

    /// Held, the panel under Settings doesn't get a setting's change; let go,
    /// it shows the latest. Draws aren't counted: the system may ask for one of
    /// its own.
    @Test func thePanelUnderSettingsIsHeld() throws {
        let probe = Probe()
        let window = try Self.window(HeldProbe(probe: probe))
        defer { window.isHidden = true }
        try Self.change(probe, in: window) { probe.value = 1 }
        #expect(probe.shown == [0, 1])

        try Self.change(probe, in: window) { probe.isHeld = true }
        try Self.change(probe, in: window) { probe.value = 2 }
        try Self.change(probe, in: window) { probe.value = 3 }
        #expect(probe.shown == [0, 1])

        try Self.change(probe, in: window) { probe.isHeld = false }
        #expect(probe.shown == [0, 1, 3])
    }

    /// Drawing Home in the frame that opens Settings makes both late: it is
    /// held as it is, and drawn once when asked to.
    @Test func aHeldPanelIsDrawnOnlyWhenAsked() throws {
        let probe = Probe()
        let window = try Self.window(HeldProbe(probe: probe))
        defer { window.isHidden = true }
        try Self.change(probe, in: window) { (probe.isHeld, probe.value) = (true, 1) }
        #expect(probe.shown == [0])

        try Self.change(probe, in: window) { probe.version = 1 }
        #expect(probe.shown == [0, 1])
        try Self.change(probe, in: window) { probe.value = 2 }
        #expect(probe.shown == [0, 1])
    }

    /// A page is built a part a frame (#134), and gets all of its parts: also
    /// those that come later, such as a list from Home Assistant.
    @Test func aPageIsBuiltAPartAtATime() async throws {
        let probe = StepProbe()
        let window = try Self.window(StepPage(probe: probe))
        defer { window.isHidden = true }
        await Self.wait(until: { probe.steps.last == 3 })
        #expect(probe.steps == [1, 2, 3])

        probe.count = 5
        await Self.wait(until: { probe.steps.last == 5 })
        #expect(probe.steps == [1, 2, 3, 4, 5])

        // Other rows: those are built again a part at a time, the rest stays.
        probe.steps = []
        probe.rows = "times"
        await Self.wait(until: { probe.steps.last == 5 })
        #expect(probe.steps == [2, 3, 4, 5])
    }

    /// Another shift or weekday puts other controls in every lesson's row.
    @Test(arguments: [(control: 0, segment: 1, prefix: "Late"), (control: 1, segment: 1, prefix: "Tue")])
    func otherLessonsAreBuiltAPartAtATime(_ choice: (control: Int, segment: Int, prefix: String)) async throws {
        func lessons(_ shift: String) -> [SchoolPeriod] {
            (0..<6).map { n in
                SchoolPeriod(
                    start: TimeOfDay(hour: 8 + n, minute: 0), end: TimeOfDay(hour: 8 + n, minute: 45),
                    subjects: ["\(shift) \(n)", "Tue \(n)", "", "", ""]
                )
            }
        }
        let timetable = SchoolTimetable(
            first: lessons("Early"), second: lessons("Late"), referenceWeek: CountdownDay(year: 2026, month: 9, day: 7)
        )
        let context = try await SettingsSample.context(timetable: timetable)
        let window = try Self.window(NavigationStack {
            SchoolTimetableEditor(panel: context.panel, member: FamilySample.mila.id)
        })
        defer { window.isHidden = true }
        func fields(_ prefix: String) -> Int {
            Self.views(UITextField.self, in: window).filter { $0.text?.hasPrefix(prefix) == true }.count
        }
        await Self.wait(until: { fields("Early") >= 5 })
        #expect(fields("Early") >= 5)

        let control = Self.views(UISegmentedControl.self, in: window)[choice.control]
        control.selectedSegmentIndex = choice.segment
        control.sendActions(for: .valueChanged)
        // Doesn't suspend, so the steps wait: this is the first frame.
        Self.draw(window)
        #expect(fields(choice.prefix) == 0)
        await Self.wait(until: { fields(choice.prefix) >= 5 })
        #expect(fields(choice.prefix) >= 5)
    }

    /// Where people look for it first; a new member has nobody to give it to.
    @Test func aMembersPageOpensTheirTimetable() async throws {
        let tree = try AccessibilityTree()
        defer { tree.close() }
        let context = try await SettingsSample.context()
        let title = String(localized: "School Timetable", bundle: .app, locale: .app)
        for id in [FamilySample.mila.id, nil] {
            let window = try Self.window(NavigationStack { MemberEditor(context: context, id: id) })
            defer { window.isHidden = true }
            func hasRow() -> Bool { AccessibilityTree.elements(in: window).contains { $0.accessibilityLabel == title } }
            if id == nil {
                try await Task.sleep(nanoseconds: 1_000_000_000)
                #expect(!hasRow())
            } else {
                await Self.wait(until: hasRow)
                #expect(hasRow())
            }
        }
    }

    /// Choose Buttons may wait for Home Assistant longer than its steps take.
    @Test func aLateListIsBuiltAPartAtATime() async throws {
        let link = LateEntities()
        let buttons = HAButtonsModel(link: link, store: NoButtons())
        let window = try Self.window(NavigationStack { HAButtonPicker(buttons: buttons) })
        defer { window.isHidden = true }
        func rows() -> Int { Self.views(UICollectionView.self, in: window).map(\.visibleCells.count).max() ?? 0 }
        await Self.wait(until: { if case .failed = buttons.catalog { return true } else { return false } })
        // Its steps have run out over the message.
        try await Task.sleep(nanoseconds: 500_000_000)

        await link.answer()
        await buttons.loadCatalog()
        Self.draw(window)
        #expect(rows() < 5)
        await Self.wait(until: { rows() > 6 })
        #expect(rows() > 6)
    }

    /// The keyboard is another window, whose taps Hestia never sees.
    @Test func typingCountsAsUsingSettings() async throws {
        var activity = 0
        let sample = try await SettingsSample.context()
        let context = SettingsContext(
            lock: sample.lock, language: sample.language, panel: sample.panel, presence: sample.presence,
            homeAssistant: sample.homeAssistant, buttons: sample.buttons, dashboard: sample.dashboard,
            toDo: sample.toDo, people: sample.people, weather: sample.weather,
            calendarSources: sample.calendarSources, onActivity: { activity += 1 }
        )
        let window = try Self.window(SettingsScreen(context: context))
        defer { window.isHidden = true }
        NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: UITextField())
        Self.draw(window)
        #expect(activity == 1)
    }

    /// Above the wall iPad's keyboard there is less room than the areas need.
    /// They must not make Settings taller than it: Cancel and Save would leave
    /// the top of the screen.
    @Test(.tags(.good)) func settingsFitTheRoomAboveTheKeyboard() async throws {
        let context = try await SettingsSample.context()
        let host = UIHostingController(rootView: SettingsBrowser(context: context))
        let room = CGSize(width: 1024, height: 340)
        #expect(host.sizeThatFits(in: room).height <= room.height)
    }

    @Test func entitiesWithTheSameNameShowTheirIDs() {
        let labels = SettingsCatalog.labels([
            .init(id: "weather.home", name: "Home"), .init(id: "weather.home_2", name: "Home"),
            .init(id: "weather.city", name: "City"),
        ])
        #expect(labels.map(\.label) == ["Home (weather.home)", "Home (weather.home_2)", "City"])
    }

    private static func window(_ view: some View) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        draw(window)
        return window
    }

    /// Changes the probe and waits until the view around `Held` has been
    /// redrawn for it: a busy Mac takes longer than any fixed pause.
    private static func change(_ probe: Probe, in window: UIWindow, _ change: () -> Void) throws {
        let before = probe.redrawn
        change()
        let deadline = Date().addingTimeInterval(10)
        while probe.redrawn == before, Date() < deadline { draw(window) }
        try #require(probe.redrawn > before)
        draw(window)
    }

    /// Suspends, unlike `draw`: the page's own task needs the main actor.
    private static func wait(until done: () -> Bool) async {
        let deadline = Date().addingTimeInterval(10)
        while !done(), Date() < deadline { try? await Task.sleep(nanoseconds: 20_000_000) }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }

    private static func views<V: UIView>(_ type: V.Type, in view: UIView) -> [V] {
        ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    private static func draw(_ window: UIWindow) {
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
}

@MainActor
private final class Probe: ObservableObject {
    @Published var isHeld = false
    @Published var value = 0
    @Published var version = 0
    /// The values the content inside `Held` has shown, without repeats.
    var shown: [Int] = []
    /// Times the view around `Held` was drawn.
    var redrawn = 0
}

private struct HeldProbe: View {
    @ObservedObject var probe: Probe

    var body: some View {
        probe.redrawn += 1
        // Read here, not in the content: a draw while held shows the old one.
        let value = probe.value
        return Held(isHeld: probe.isHeld, version: probe.version) { content(value) }.equatable()
    }

    private func content(_ value: Int) -> some View {
        if probe.shown.last != value { probe.shown.append(value) }
        return Text(verbatim: "\(value)")
    }
}

private struct NoButtons: HAButtonStore {
    func load() -> [String] { [] }
    func save(_ ids: [String]) {}
}

/// Fails until told to answer.
private actor LateEntities: HAEntityLink {
    private var answers = false

    func answer() { answers = true }
    func states() async throws -> [HAEntityState] {
        guard answers else { throw CancellationError() }
        return (0..<30).map { HAEntityState(entityID: "light.n\($0)", state: "on") }
    }
    func subscribe(_ entityIDs: [String]) async -> AsyncStream<HAEntityFeed> { AsyncStream { $0.finish() } }
    func callService(_ call: HAServiceCall) async throws {}
    func areas() async throws -> HAAreas { HAAreas(all: [], byEntity: [:]) }
}

@MainActor
private final class StepProbe: ObservableObject {
    @Published var count = 3
    @Published var rows = "subjects"
    /// The steps the page was drawn at, without repeats.
    var steps: [Int] = []
}

private struct StepPage: View {
    @ObservedObject var probe: StepProbe

    var body: some View {
        SettingsForm(steps: probe.count, rebuilding: probe.rows, from: 2) { step in row(step) }
    }

    private func row(_ step: Int) -> some View {
        if probe.steps.last != step { probe.steps.append(step) }
        return Text(verbatim: "\(step)")
    }
}
