import Foundation
import HestiaKit

/// A change of display state and the input that caused it.
struct DisplayChange: Equatable {
    let from: DisplayState
    let to: DisplayState
    let cause: DisplayInput
}

/// The screens the panel shows while it is Active. Settings is a
/// sheet on top of them, not one of them.
enum PanelScreen: String, CaseIterable, Identifiable {
    case today, calendar, weather, dashboard

    var id: String { rawValue }
}

/// Feeds inputs, stamped with the current time, to the display state machine and
/// publishes the state it computes.
@MainActor
final class DisplayModel: ObservableObject {
    @Published private(set) var state: DisplayState
    /// It is night (night hours, or Home Assistant's word), whatever the state.
    @Published private(set) var isNight: Bool
    /// The screen shown while Active; back to Today whenever Active ends.
    @Published private(set) var screen: PanelScreen = .today {
        didSet {
            // The weather screen is over Home, which stays as it was.
            if screen.railItem != .today, reading.showsSchoolWeek { reading.closeSchoolWeek() }
        }
    }
    /// The family member whose page is open over Home (#78): opened by one
    /// tap on their button, closed by its ✕, any rail tap, and when Active
    /// ends, so the panel never sits on a child's page.
    @Published private(set) var member: UUID?
    /// Whose plans and which day Frame's Home and Calendar show (#107).
    /// Everyone and today again whenever Active ends.
    @Published var reading = ReadingContext()
    /// Frame's rail on the right (#106): shut until asked for, and again
    /// whenever Active ends.
    @Published private(set) var menuOpen = false
    /// Frame's Home has its time scale (#112): until it is put away, and then
    /// until it is asked for, across launches.
    @Published private(set) var showsScale: Bool {
        didSet { defaults?.set(showsScale, forKey: Self.scaleKey) }
    }
    /// For the HA presence sensor: unlocked, or the camera's latest result on
    /// the screensaver. Never with presence off.
    @Published private(set) var personSeen = false
    private var cameraSees = false

    private var machine: DisplayStateMachine
    private let now: () -> Date
    private let onChange: (DisplayChange) -> Void
    /// Where the scale's choice is kept; nil keeps it for this run only.
    private let defaults: UserDefaults?
    static let scaleKey = "home.timeScale"

    init(
        settings: DisplaySettings = .init(),
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { Date() },
        defaults: UserDefaults? = nil,
        onChange: @escaping (DisplayChange) -> Void = Log.displayChange
    ) {
        self.defaults = defaults
        showsScale = defaults?.object(forKey: Self.scaleKey) as? Bool ?? true
        self.now = now
        self.onChange = onChange
        machine = DisplayStateMachine(settings: settings, calendar: calendar, now: now())
        state = machine.state
        isNight = machine.isNight
    }

    func send(_ input: DisplayInput) {
        // Time first: a touch long after Active ran out (the app was away)
        // starts a new Active, not the one before with its screen and person.
        if input != .tick {
            machine.handle(.tick, at: now())
            publish(cause: .tick)
        }
        // A look still running when the panel unlocked changes nothing.
        if case .presence(let seen) = input, !machine.state.isUnlocked { cameraSees = seen }
        machine.handle(input, at: now())
        publish(cause: input)
    }

    /// Settings changed: they apply now, without a restart.
    func apply(_ settings: DisplaySettings) {
        // Presence comes from PresenceModel (its switches and the camera
        // permission), not from the panel settings.
        var settings = settings
        settings.presence = machine.settings.presence
        guard settings != machine.settings else { return }
        machine.update(settings, at: now())
        publish(cause: .tick)
    }

    private func publish(cause: DisplayInput) {
        // Publish changes only, so the once-a-second tick doesn't redraw.
        if isNight != machine.isNight { isNight = machine.isNight }
        if state != machine.state {
            let change = DisplayChange(from: state, to: machine.state, cause: cause)
            state = machine.state
            if state != .active {
                screen = .today
                menuOpen = false
                if reading != ReadingContext() { reading.displayChanged(to: state) }
                if member != nil {
                    member = nil
                    Log.display.notice("member page closed: active ended")
                }
            }
            onChange(change)
        }
        // Unlocked, someone has it; once it locks that stands until the
        // camera looks and says otherwise.
        if state.isUnlocked { cameraSees = true }
        let seen = presence != .off && cameraSees
        if seen != personSeen { personSeen = seen }
    }

    /// What presence may change: off (touch only), by day, or also at night.
    var presence: DisplayPresence { machine.settings.presence }

    func setPresence(_ presence: DisplayPresence) {
        guard presence != machine.settings.presence else { return }
        machine.settings.presence = presence
        // Applies now, not with the next tick.
        send(.tick)
    }

    /// The menu button, or a swipe in from the right edge: that is a touch,
    /// and opens the rail.
    func openMenu() {
        send(.touch)
        setMenu(open: true)
    }

    /// The rail's Hide, or a swipe out on it.
    func closeMenu() {
        send(.touch)
        setMenu(open: false)
    }

    private func setMenu(open: Bool) {
        guard state == .active, menuOpen != open else { return }
        menuOpen = open
        Log.display.notice("menu \(open ? "opened" : "closed", privacy: .public)")
    }

    /// Home Assistant woke the panel, on a screen when given.
    func wake(on screen: PanelScreen?) {
        send(.wake)
        if screen != nil, member != nil { member = nil }
        if let screen, state == .active, self.screen != screen {
            self.screen = screen
            Log.display.notice("screen \(screen.rawValue, privacy: .public)")
        }
    }

    /// Leaving for Settings (the rail's SETUP), over whatever screen: a
    /// window over Home and a member's page close, as with any rail item.
    func leaveForSettings() {
        if screen != .today, screen.railItem == .today { show(.today) }
        closeMember()
    }

    /// A tap that leads to a screen: that is a touch, and opens it.
    func show(_ screen: PanelScreen) {
        send(.touch)
        if member != nil { member = nil }
        if self.screen != screen {
            self.screen = screen
            Log.display.notice("screen \(screen.rawValue, privacy: .public)")
        }
    }

    /// A place on the rail: HOME is the day, so it ends the school week. The
    /// weather screen's × goes through `show` and leaves it.
    func showPlace(_ screen: PanelScreen) {
        show(screen)
        if screen == .today, reading.showsSchoolWeek { reading.closeSchoolWeek() }
    }

    /// The school week is what is on screen: no member's page or Weather over it.
    var schoolWeekOnScreen: Bool { reading.showsSchoolWeek && screen == .today && member == nil }

    /// The rail's school week: Home's week from any screen, or the day again
    /// when the week is on screen.
    func toggleSchoolWeek(in family: Family) {
        send(.touch)
        let closes = schoolWeekOnScreen
        show(.today)
        if closes { reading.closeSchoolWeek() } else { reading.openSchoolWeek(in: family) }
        Log.display.notice("school week \(self.reading.showsSchoolWeek ? "opened" : "closed", privacy: .public)")
    }

    /// The time scale is on screen: Home shows a day, with nothing over it.
    var scaleOnScreen: Bool { showsScale && screen == .today && member == nil && !reading.showsSchoolWeek }

    /// The rail's time scale: put away when it is on screen, else Home with it.
    /// The day and the person stay.
    func toggleScale() {
        send(.touch)
        let hides = scaleOnScreen
        if !hides { showPlace(.today) }
        showsScale = !hides
        Log.display.notice("time scale \(hides ? "hidden" : "shown", privacy: .public)")
    }

    /// One tap on a member's button on Home: that is a touch, and opens their
    /// page over Home.
    func openMember(_ id: UUID) {
        send(.touch)
        if screen != .today {
            screen = .today
            Log.display.notice("screen \(PanelScreen.today.rawValue, privacy: .public)")
        }
        member = id
    }

    /// The page's ✕.
    func closeMember() {
        guard member != nil else { return }
        member = nil
        Log.display.notice("member page closed")
    }
}
