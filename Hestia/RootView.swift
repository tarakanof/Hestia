import HestiaKit
import SwiftUI

/// Shows the screen for the current display state.
struct RootView: View {
    @StateObject private var model = DisplayModel(defaults: .standard)
    /// One per app: the HA session is shared by the sign-in, the panel
    /// device, the calendars, the buttons' WebSocket and the dashboard.
    private static let transport = URLSessionTransport()
    private static let calendarSources = CalendarSources(
        session: DebugOptions.current.sampleHomeAssistant
            ? SampleHomeAssistant.session()
            : HASession(store: KeychainCredentialStore(), transport: transport)
    )
    @StateObject private var calendar = Self.calendarSources.makeModel()
    @StateObject private var homeAssistant: HomeAssistantModel
    @StateObject private var haButtons: HAButtonsModel
    @StateObject private var toDo: ToDoModel
    @StateObject private var people: PeopleModel
    @StateObject private var haDashboard: HADashboardModel
    @StateObject private var weather: WeatherModel
    @StateObject private var panelFeed = PanelFeed()
    @StateObject private var control = PanelControl()
    @StateObject private var presence: PresenceModel = {
        let debug = DebugOptions.current
        if debug.fakeCamera {
            let camera = FakeCamera(fallback: debug.simulatePerson ? "person" : "nobody")
            return PresenceModel(camera: camera, permission: FakeCameraPermission())
        }
        return PresenceModel(camera: FrontCamera(), permission: SystemCameraPermission())
    }()
    @StateObject private var settingsLock = SettingsLock(store: KeychainPinStore(), attempts: DefaultsPinAttempts())
    @StateObject private var panelSettings = PanelSettingsModel()
    @StateObject private var language = LanguageModel()
    @State private var showsSettings = false
    /// `showsSettings`, once the panel under it may be drawn for it.
    @State private var panelIsCovered = false
    /// What Settings works with; made each time it opens.
    @State private var settingsContext: SettingsContext?
    /// Where Home's member buttons are, for a touch on Glance.
    @State private var memberFrames: [UUID: CGRect] = [:]
    /// Where the messages' Done buttons are on Glance (#90).
    @State private var messageDoneFrames: [UUID: CGRect] = [:]
    /// Where the day arrows are on Glance (#107).
    @State private var dayStepFrames: [Int: CGRect] = [:]
    /// Where the next school day's cards are on Glance (#109).
    @State private var schoolDayFrames: [UUID: SchoolDayFrame] = [:]
    /// Where the menu button is on Glance (#106).
    @State private var menuButtonFrame = CGRect.zero
    /// The last touch landed on a screen that was already showing, so a swipe
    /// of it may act: from Ambient or Night it only wakes.
    @State private var swipeMayAct = false
    /// While Settings is open, its own activity decides when it closes.
    @State private var settingsIdle: SettingsIdle?
    @State private var screenBrightness = ScreenBrightness()
    /// Logs where the panel stalls, for the wall iPad's log (#98).
    @State private var stallWatch = StallWatch()
    /// Set once the calendar's source is picked at launch.
    @State private var calendarStarted = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let session = Self.calendarSources.session
        // The pretend HA of -sample-home-assistant gets no panel device: it
        // would register at the sample address over the real network.
        let homeAssistant = DebugOptions.current.sampleHomeAssistant
            ? HomeAssistantModel(session: session, web: SystemWebSignIn())
            : HomeAssistantModel.live(session: session, transport: Self.transport)
        _homeAssistant = StateObject(wrappedValue: homeAssistant)
        // One WebSocket link for the buttons, the to-do lists and the people.
        let link = HAEntityClient(
            server: { await session.server },
            makeSocket: { server in
                HAWebSocket(server: server, connector: URLSessionWebSocketConnector()) {
                    // Never another server's token, should the sign-in change meanwhile.
                    try await session.accessToken(for: server)
                }
            },
            tokenRejected: { await session.expireAccessToken() },
            onEvent: Log.haLink
        )
        _haButtons = StateObject(wrappedValue: HAButtonsModel(
            link: link,
            store: DefaultsButtonStore(),
            // HA refused the refresh token: Settings offers the sign-in again.
            onSignedOut: { [weak homeAssistant] in Task { await homeAssistant?.recheck() } }
        ))
        _toDo = StateObject(wrappedValue: ToDoModel(
            link: link,
            // The children's star helpers (#65) come over the same link.
            stars: link,
            onSignedOut: { [weak homeAssistant] in Task { await homeAssistant?.recheck() } }
        ))
        _people = StateObject(wrappedValue: PeopleModel(
            // The pretend HA has no WebSocket: its people come from samples.
            link: DebugOptions.current.sampleHomeAssistant ? SamplePeopleLink() : link,
            onSignedOut: { [weak homeAssistant] in Task { await homeAssistant?.recheck() } }
        ))
        _haDashboard = StateObject(wrappedValue: HADashboardModel(
            grant: { server, renew in try await session.accessGrant(for: server, renew: renew) },
            onSignedOut: { [weak homeAssistant] in Task { await homeAssistant?.recheck() } }
        ))
        _weather = StateObject(wrappedValue: WeatherModel.live(session: session))
    }

    var body: some View {
        // Settings is a layer beside the panel, not a sheet: the screen under
        // it stays in the window, and with it the touch observer below.
        ZStack {
            // Still while Settings covers it: a setting changed there must not
            // draw Home again underneath, on a page nobody sees. It is drawn
            // once after Settings opened and once after it closed, not in the
            // same frame: on the wall iPad that froze both (#134).
            Held(isHeld: showsSettings || panelIsCovered, version: panelIsCovered ? 1 : 0) {
                panel.weatherEffects(weather.settings.effects)
            }
                .equatable()
                .appLanguage(language.language)
                // A screen too tall for the room above Settings' keyboard must
                // not size the stack: that pushes Settings off the top.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .ignoresSafeArea(.keyboard)
            if showsSettings, let settingsContext {
                SettingsScreen(context: settingsContext)
                    // Light whatever the iPad's appearance, as Frame is.
                    .environment(\.colorScheme, .light)
                    .appLanguage(language.language)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        // It fades in, but goes at once: closing locks it, and a page still
        // fading out would show the PIN prompt and bring the keyboard up.
        .animation(showsSettings ? .easeInOut(duration: Motion.tab) : nil, value: showsSettings)
        .overlay(alignment: .bottomLeading) {
            if DebugOptions.current.presenceOverlay { PresenceOverlay(presence: presence) }
        }
        .onPreferenceChange(MemberFrames.self) { memberFrames = $0 }
        .onPreferenceChange(MessageDoneFrames.self) { messageDoneFrames = $0 }
        .onPreferenceChange(DayStepFrames.self) { dayStepFrames = $0 }
        .onPreferenceChange(SchoolDayFrames.self) { schoolDayFrames = $0 }
        .onPreferenceChange(MenuButtonFrame.self) { menuButtonFrame = $0 }
        .background(TouchObserver { point in
            swipeMayAct = model.state == .glance || model.state == .active
            // On Glance the touch that wakes the panel also does what is
            // under it: Active replaces Glance before a button there sees it.
            let target = model.state != .glance ? nil : GlanceTarget.at(
                point, messages: messageDoneFrames, members: memberFrames, days: dayStepFrames,
                school: schoolDayFrames, menu: menuButtonFrame
            )
            model.send(.touch)
            // Awake first: only Active keeps a person or a day.
            if let target { take(target) }
            settingsIdle?.activity(at: Date())
        })
        .background(RailSwipeObserver(
            swipe: { point, width in
                guard !showsSettings else { return nil }
                return RailSwipe(
                    start: RailPoint(x: point.x, y: point.y), screenWidth: width, isOpen: model.menuOpen
                )
            },
            swiped: { verdict in
                guard swipeMayAct else { return }
                if verdict == .open { model.openMenu() } else { model.closeMenu() }
                Log.display.notice("menu swipe")
            }
        ))
        .onChange(of: homeAssistant.status) { status in
            haDashboard.signInChanged(to: status)
            if status != .signingIn {
                haButtons.signInChanged()
                control.signInChanged()
                toDo.signInChanged()
                people.signInChanged()
            }
            if status == .signingIn {
                settingsIdle?.signInStarted(at: Date())
            } else {
                settingsIdle?.signInEnded(at: Date())
            }
            let switched = Self.calendarSources.select(for: status, in: calendar)
            // Not started at launch, when the sign-in couldn't be read.
            let waited = !calendarStarted && status != .unread && status != .signingIn
            if switched || waited {
                calendarStarted = true
                Task { await calendar.start() }
            }
        }
        .onChange(of: homeAssistant.status) { status in
            if status != .signingIn { Task { await weather.signInChanged() } }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            presence.connect(model)
            // Pick HA or the iPad before the first load, so a panel linked to
            // HA never asks for the iPad's calendars.
            await homeAssistant.load()
            _ = Self.calendarSources.select(for: homeAssistant.status, in: calendar)
            // HA refused the panel while reading: show it signed out, which
            // switches the calendar back to the iPad's.
            let link = homeAssistant
            calendar.onSignedOut = { Task { await link.recheck() } }
            // Not known yet whether it is HA or the iPad: the calendar starts
            // once it is (`onChange(of: homeAssistant.status)`).
            calendarStarted = homeAssistant.status != .unread
            // One permission prompt at a time: the calendar's, then the camera's.
            if calendarStarted { await calendar.start() }
            await presence.start()
        }
        .task {
            // Its own loop: a slow HA answer mustn't hold up the display's tick.
            while !Task.isCancelled {
                await calendar.tick()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .task { await presence.run() }
        .task(id: showsSettings) {
            // Opening: once the fade is over.
            try? await Task.sleep(nanoseconds: showsSettings ? UInt64((Motion.tab + 0.1) * 1e9) : SettingsStep.frame)
            if !Task.isCancelled { panelIsCovered = showsSettings }
        }
        .task {
            if let device = homeAssistant.device { await panelFeed.run(display: model, device: device) }
        }
        // Here, not on Home: Home comes and goes with every walk-by, and each
        // new subscription after a refused token costs two failed logins.
        .task(id: PeopleFollowing(persons: panelSettings.settings.family.personIDs, generation: people.generation)) {
            await people.follow(panelSettings.settings.family.personIDs)
        }
        // Every member's list, for as long as the panel runs: Home's chore
        // counts and the pages stay live, and a walk-by subscribes nothing new.
        .task(id: ToDoFollowing(
            lists: panelSettings.settings.family.toDoLists, starLists: panelSettings.settings.family.choreLists,
            generation: toDo.generation
        )) {
            await toDo.follow(lists: panelSettings.settings.family.toDoLists, starLists: panelSettings.settings.family.choreLists)
        }
        .task(id: homeAssistant.status) { await homeAssistant.readAgain() }
        .task(id: homeAssistant.status) {
            let signIn = homeAssistant.status
            await homeAssistant.listen { [model, control, homeAssistant, haDashboard] command in
                // A command from the listener of an earlier sign-in, still
                // finishing, is dropped (#90 review).
                guard homeAssistant.status == signIn else { return }
                control.apply(command, to: model, reload: haDashboard.reload)
            }
        }
        .task {
            while !Task.isCancelled {
                // Typing and HA's login page are other windows whose touches
                // Hestia never sees, so while Settings is open its own activity
                // keeps the panel awake, and closes (locks) it when it runs out.
                if showsSettings, let idle = settingsIdle {
                    switch idle.decide(now: Date()) {
                    case .keepAwake: model.send(.touch)
                    case .close:
                        showsSettings = false
                        Log.app.notice("settings closed: unused")
                    }
                }
                model.send(.tick)
                haDashboard.tick(now: Date())
                control.tick()
                Task { await weather.tick() }
                Task { await weather.warnings.tick() }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onAppear {
            stallWatch.start(model)
            stallWatch.setActive(model.state == .active)
            model.apply(panelSettings.settings.display)
            applyBrightness(in: scenePhase)
        }
        .onChange(of: panelSettings.settings) { [old = panelSettings.settings] settings in
            control.settingsChanged(from: old, to: settings)
            model.apply(settings.display)
            applyBrightness(in: scenePhase)
        }
        .onReceive(panelSettings.previewChanged) {
            // Let go: the level just saved replaces Home Assistant's now, not
            // at the next update, or the screen would flash back to it.
            if panelSettings.preview == nil { control.displayChanged() }
            applyBrightness(in: scenePhase)
        }
        .onChange(of: panelSettings.settings.family) { [family = panelSettings.settings.family] new in
            model.reading.familyChanged(to: new)
            // A member's colour, or which calendars are theirs, changed: their
            // calendars take the colour (HA's calendars, chosen on each load).
            if family.calendarColors(over: [:]) != new.calendarColors(over: [:]) {
                Task { await calendar.reload() }
            }
        }
        .onChange(of: showsSettings) { shows in
            stallWatch.settingsOpen = shows
            if !shows { closedSettings() }
        }
        .onChange(of: model.state) { state in
            stallWatch.setActive(state == .active)
            presence.displayStateChanged(state)
            control.displayChanged()
            applyBrightness(in: scenePhase)
            // Nobody touched the panel for a while: close Settings, which locks it.
            if state != .active { showsSettings = false }
        }
        // Night began or ended with the panel in use: no change of state.
        .onChange(of: model.isNight) { _ in applyBrightness(in: scenePhase) }
        .onChange(of: control.brightness) { _ in applyBrightness(in: scenePhase) }
        .onChange(of: scenePhase) { phase in
            Log.app.notice("scene \(String(describing: phase), privacy: .public)")
            // Catch up on the time spent away before lighting the screen.
            if phase == .active {
                model.send(.tick)
                // Calendar access may have been changed in Settings meanwhile,
                // and HA may have changed while the app was away.
                if calendarStarted { Task { await calendar.start() } }
                presence.refreshAccess()
            }
            presence.setInFront(phase == .active)
            stallWatch.setInFront(phase == .active)
            applyBrightness(in: phase)
        }
    }

    private var backdrop: Color {
        Motion.backdrop(model.state, screen: model.screen, theme: panelSettings.settings.theme)
    }

    @ViewBuilder private var stateScreen: some View {
        switch model.state {
        case .ambient: ThemedAmbient(theme: panelSettings.settings.theme, calendar: calendar, weather: weather)
        case .glance:
            ThemedGlance(
                theme: panelSettings.settings.theme, calendar: calendar, weather: weather,
                family: panelSettings.settings.family, people: people, toDo: toDo,
                countdowns: panelSettings.settings.countdowns,
                showsScale: model.showsScale, scaleMoves: false,
                openMember: openMember,
                messages: control.messages.all, dismissMessage: control.dismissMessage
            )
            // Glance's Home is the same page as Active's, menu button and all.
            .frameMenuButton(shown: true, open: model.openMenu)
            .environment(\.pageLook, PageLook(panelSettings.settings.theme))
        case .active:
            RailLayout(rail: PanelRail(
                selected: model.screen, show: model.showPlace, openSettings: openSettings,
                theme: panelSettings.settings.theme,
                actions: railActions, close: model.closeMenu
            ), menuOpen: model.menuOpen, openMenu: model.openMenu) {
                ZStack {
                    activeScreen
                        .transition(.opacity)
                        // Weather lies over Home, which stays as it is.
                        .id(model.screen.railItem)
                    if model.screen == .weather {
                        ThemedWeather(theme: panelSettings.settings.theme, weather: weather) { model.show(.today) }
                            // Home's sky stands still under it; this one moves.
                            .environment(\.headerMotion, scenePhase == .active && !showsSettings ? .live : .paused)
                            .transition(.opacity)
                            .zIndex(1)
                    }
                    // A member's page over Home, opened by a long press on their name.
                    if model.screen == .today, let member = panelSettings.settings.family.member(model.member) {
                        PersonScreen(
                            member: member, family: panelSettings.settings.family,
                            theme: panelSettings.settings.theme, calendar: calendar, toDo: toDo,
                            close: { model.closeMember() }
                        )
                        .transition(.opacity)
                        .zIndex(2)
                    }
                }
                .background(backdrop)
                .animation(.easeInOut(duration: Motion.tab), value: model.screen)
                .animation(.easeInOut(duration: Motion.tab), value: model.member)
            }
        case .night: ThemedNight(theme: panelSettings.settings.theme)
        }
    }

    /// The time scale; and the school week, while there is a timetable in
    /// what is being read.
    private var railActions: [RailAction] {
        let family = panelSettings.settings.family
        let scale = RailAction.timeScale(isOpen: model.scaleOnScreen) { model.toggleScale() }
        guard HomeSchool.isAvailable(in: family, for: model.reading.filter.member) else { return [scale] }
        return [scale, .schoolWeek(isOpen: model.schoolWeekOnScreen) { model.toggleSchoolWeek(in: family) }]
    }

    /// What the display state shows, with any banner over it.
    private var panel: some View {
        ZStack {
            stateScreen
                .environment(\.headerMotion, Motion.header(
                    model.state, screen: model.screen, memberOpen: model.member != nil,
                    settingsOpen: showsSettings, inFront: scenePhase == .active
                ))
                // VoiceOver reads only Settings while it is open.
                .accessibilityHidden(showsSettings)
                .transition(.opacity)
                .id(model.state)
            if let banner = control.banner, !homeShowsMessages {
                VStack {
                    BannerView(banner: banner) {
                        control.dismissBanner()
                        model.send(.touch)
                    }
                    Spacer()
                }
                // Above a screen that is still fading out.
                .zIndex(1)
            }
        }
        .background(backdrop.ignoresSafeArea())
        .animation(.easeInOut(duration: Motion.screen(to: model.state)), value: model.state)
    }

    /// Home is on screen and shows HA's messages as cards (#90):
    /// no banner over it as well.
    private var homeShowsMessages: Bool {
        guard !showsSettings else { return false }
        switch model.state {
        case .glance: return true
        case .active: return model.screen == .today && model.member == nil
        case .ambient, .night: return false
        }
    }

    @ViewBuilder private var activeScreen: some View {
        switch model.screen {
        case .today, .weather:
            ThemedGlance(
                theme: panelSettings.settings.theme, calendar: calendar, weather: weather,
                family: panelSettings.settings.family, people: people, toDo: toDo,
                countdowns: panelSettings.settings.countdowns,
                reading: $model.reading, showsScale: model.showsScale,
                openWeather: { model.show(.weather) },
                openMember: openMember,
                messages: control.messages.all, dismissMessage: control.dismissMessage
            )
        case .calendar:
            CalendarScreen(
                calendar: calendar, toDo: toDo, theme: panelSettings.settings.theme,
                family: panelSettings.settings.family, reading: $model.reading
            )
        case .dashboard:
            HomeAssistantScreen(
                homeAssistant: homeAssistant, buttons: haButtons, dashboard: haDashboard, openSettings: openSettings,
                theme: panelSettings.settings.theme
            )
        }
    }

    /// What the touch that woke Glance landed on: a message's Done takes it
    /// away (#90), a name picks them (#91), an arrow turns the day
    /// (#107), a school card opens that day (#109).
    private func take(_ target: GlanceTarget) {
        switch target {
        case .menu: model.openMenu()
        case .message(let message): control.dismissMessage(message)
        case .member(let member):
            model.reading.tap(member, in: panelSettings.settings.family)
            Log.display.notice("home filter on from glance")
        case .day(let step):
            model.reading.step(step, now: Date(), calendar: calendar.calendar)
            Log.display.notice("home day stepped from glance")
        case .schoolDay(let day):
            model.reading.open(day, now: Date(), calendar: calendar.calendar)
            Log.display.notice("home school day opened from glance")
        }
    }

    /// A long press on a member's name on Home: their page, over Home.
    private func openMember(_ id: UUID) {
        // Glance's fading button may also see the touch end: one opening.
        guard model.member != id, let member = panelSettings.settings.family.member(id) else { return }
        model.openMember(id)
        // No name: the layout and whether chores show, for the owner's check.
        Log.display.notice("member page opened from Home: \(member.layout.rawValue, privacy: .public), chores \(member.hasChores ? "on" : "off", privacy: .public)")
    }

    private func openSettings() {
        model.send(.touch)
        model.leaveForSettings()
        settingsIdle = SettingsIdle(openedAt: Date())
        settingsContext = SettingsContext(
            lock: settingsLock, language: language, panel: panelSettings, presence: presence,
            homeAssistant: homeAssistant, buttons: haButtons, dashboard: haDashboard, toDo: toDo,
            people: people, weather: weather, calendarSources: Self.calendarSources,
            reloadCalendar: { Task { await calendar.reload() } },
            onActivity: { settingsIdle?.activity(at: Date()) },
            close: { showsSettings = false }
        )
        showsSettings = true
        Log.app.notice("settings opened")
    }

    private func closedSettings() {
        Log.app.notice("settings closed")
        settingsIdle = nil
        settingsContext = nil
        settingsLock.relock()
    }

    private func applyBrightness(in phase: ScenePhase) {
        let setting = panelSettings.brightness(for: model.state, isNight: model.isNight)
        // Hands the brightness back while Hestia isn't in front.
        // A slider being dragged in Settings wins; otherwise Home Assistant's
        // brightness holds until the state changes, then the setting's.
        let level: Double? = phase != .active ? nil
            : panelSettings.preview != nil ? setting
            : (control.brightness ?? setting)
        // A slider being dragged changes the level many times a second: log
        // only the levels the panel settles on.
        if screenBrightness.set(level), panelSettings.preview == nil {
            Log.brightness(level)
            // The camera must not take Hestia's own dimming for a person.
            presence.brightnessChanged()
        }
    }
}

/// Content that isn't drawn again while it is held, except once for each new
/// `version`; views inside that observe a model of their own still follow it.
struct Held<Content: View>: View, Equatable {
    let isHeld: Bool
    var version = 0
    @ViewBuilder let content: () -> Content
    @State private var kept = Kept()

    /// Just after it first appears, SwiftUI may draw it again without asking
    /// `==`. A draw while held then gets the content it already had.
    var body: some View { kept.content(isHeld: isHeld, version: version, content) }

    nonisolated static func == (old: Held, new: Held) -> Bool {
        old.isHeld && new.isHeld && old.version == new.version
    }

    @MainActor private final class Kept {
        private var last: (version: Int, content: Content)?

        func content(isHeld: Bool, version: Int, _ make: () -> Content) -> Content {
            if isHeld, let last, last.version == version { return last.content }
            let new = make()
            last = (version, new)
            return new
        }
    }
}

/// What the to-do feed follows: a new set of lists or a new sign-in starts
/// it again.
private struct ToDoFollowing: Equatable {
    let lists: [String]
    /// The children's chore lists, whose star helpers are followed (#65).
    let starLists: [String]
    let generation: Int
}

/// What the People feed follows: a new list of persons or a new sign-in
/// starts it again.
private struct PeopleFollowing: Equatable {
    let persons: [String]
    let generation: Int
}

#Preview {
    RootView()
}
