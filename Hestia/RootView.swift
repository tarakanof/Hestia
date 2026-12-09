import HestiaKit
import SwiftUI

/// Shows the screen for the current display state.
struct RootView: View {
    @StateObject private var model = DisplayModel()
    @StateObject private var calendar: CalendarModel = {
        if DebugOptions.current.sampleCalendar {
            return CalendarModel(source: SampleCalendar(), requestAccess: { true })
        }
        let source = EventKitCalendar()
        return CalendarModel(
            source: source,
            requestAccess: { await source.requestAccess() },
            changes: (.default, EventKitCalendar.changed)
        )
    }()
    @StateObject private var homeAssistant: HomeAssistantModel
    @StateObject private var haButtons: HAButtonsModel
    @StateObject private var haDashboard: HADashboardModel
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
    @State private var showsSettings = false
    /// While Settings is open, its own activity decides when it closes.
    @State private var settingsIdle: SettingsIdle?
    @State private var screenBrightness = ScreenBrightness()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // One session: the sign-in and the buttons' WebSocket share its tokens.
        let transport = URLSessionTransport()
        let session = HASession(store: KeychainCredentialStore(), transport: transport)
        let homeAssistant = HomeAssistantModel.live(session: session, transport: transport)
        _homeAssistant = StateObject(wrappedValue: homeAssistant)
        _haButtons = StateObject(wrappedValue: HAButtonsModel(
            link: HAEntityClient(
                server: { await session.server },
                makeSocket: { server in
                    HAWebSocket(server: server, connector: URLSessionWebSocketConnector()) {
                        // Never another server's token, should the sign-in change meanwhile.
                        try await session.accessToken(for: server)
                    }
                },
                tokenRejected: { await session.expireAccessToken() },
                onEvent: Log.haLink
            ),
            store: DefaultsButtonStore(),
            // HA refused the refresh token: Settings offers the sign-in again.
            onSignedOut: { [weak homeAssistant] in Task { await homeAssistant?.recheck() } }
        ))
        _haDashboard = StateObject(wrappedValue: HADashboardModel(
            grant: { server, renew in try await session.accessGrant(for: server, renew: renew) },
            onSignedOut: { [weak homeAssistant] in Task { await homeAssistant?.recheck() } }
        ))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.state {
            case .ambient: ThemedAmbient(theme: panelSettings.settings.theme, calendar: calendar)
            case .glance: ThemedGlance(theme: panelSettings.settings.theme, calendar: calendar)
            case .active:
                VStack(spacing: 0) {
                    activeScreen
                    PanelBar(selected: model.screen, show: model.show, openSettings: openSettings)
                }
            case .night: ThemedNight(theme: panelSettings.settings.theme)
            }
            if let banner = control.banner {
                VStack {
                    BannerView(banner: banner) {
                        control.dismissBanner()
                        model.send(.touch)
                    }
                    Spacer()
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if DebugOptions.current.presenceOverlay { PresenceOverlay(presence: presence) }
        }
        .sheet(isPresented: $showsSettings, onDismiss: closedSettings) {
            SettingsSheet(lock: settingsLock, homeAssistant: homeAssistant, presence: presence, panel: panelSettings, haButtons: haButtons, haDashboard: haDashboard) {
                settingsIdle?.activity(at: Date())
            }
        }
        .background(TouchObserver {
            model.send(.touch)
            settingsIdle?.activity(at: Date())
        })
        .onChange(of: homeAssistant.status) { status in
            haDashboard.signInChanged(to: status)
            if status != .signingIn { haButtons.signInChanged() }
            if status == .signingIn {
                settingsIdle?.signInStarted(at: Date())
            } else {
                settingsIdle?.signInEnded(at: Date())
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            presence.connect(model)
            // One permission prompt at a time: the calendar's, then the camera's.
            await calendar.start()
            await presence.start()
        }
        .task { await presence.run() }
        .task { await homeAssistant.load() }
        .task {
            if let device = homeAssistant.device { await panelFeed.run(display: model, device: device) }
        }
        .task(id: homeAssistant.status) {
            await homeAssistant.listen { [model, control] command in control.apply(command, to: model) }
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
                await calendar.tick()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onAppear {
            model.apply(panelSettings.settings.display)
            applyBrightness(in: scenePhase)
        }
        .onChange(of: panelSettings.settings) { settings in
            // A brightness saved in Settings replaces Home Assistant's.
            control.displayChanged()
            model.apply(settings.display)
            applyBrightness(in: scenePhase)
        }
        .onChange(of: panelSettings.preview) { _ in applyBrightness(in: scenePhase) }
        .onChange(of: model.state) { state in
            presence.displayStateChanged(state)
            control.displayChanged()
            applyBrightness(in: scenePhase)
            // Nobody touched the panel for a while: close Settings, which locks it.
            if state != .active { showsSettings = false }
        }
        .onChange(of: control.brightness) { _ in applyBrightness(in: scenePhase) }
        .onChange(of: scenePhase) { phase in
            Log.app.notice("scene \(String(describing: phase), privacy: .public)")
            // Catch up on the time spent away before lighting the screen.
            if phase == .active {
                model.send(.tick)
                // Calendar access may have been changed in Settings meanwhile.
                Task { await calendar.start() }
                presence.refreshAccess()
            }
            presence.setInFront(phase == .active)
            applyBrightness(in: phase)
        }
    }

    @ViewBuilder private var activeScreen: some View {
        switch model.screen {
        case .today: ThemedGlance(theme: panelSettings.settings.theme, calendar: calendar)
        case .calendar:
            ComingScreen(title: "Calendar", detail: "Coming soon: Agenda, Week and Month.")
        case .weather:
            ComingScreen(title: "Weather", detail: "Coming soon: now, today by the hour, and the week.")
        case .dashboard:
            HomeAssistantScreen(
                homeAssistant: homeAssistant, buttons: haButtons, dashboard: haDashboard, openSettings: openSettings
            )
        }
    }

    private func openSettings() {
        model.send(.touch)
        settingsIdle = SettingsIdle(openedAt: Date())
        showsSettings = true
        Log.app.notice("settings opened")
    }

    private func closedSettings() {
        Log.app.notice("settings closed")
        settingsIdle = nil
        settingsLock.relock()
    }

    private func applyBrightness(in phase: ScenePhase) {
        // Hands the brightness back while Hestia isn't in front.
        // A slider being dragged in Settings wins; otherwise Home Assistant's
        // brightness holds until the state changes, then the setting's.
        let level: Double? = phase != .active ? nil
            : panelSettings.preview != nil ? panelSettings.brightness(for: model.state)
            : (control.brightness ?? panelSettings.brightness(for: model.state))
        // A slider being dragged changes the level many times a second: log
        // only the levels the panel settles on.
        if screenBrightness.set(level), panelSettings.preview == nil {
            Log.brightness(level)
            // The camera must not take Hestia's own dimming for a person.
            presence.brightnessChanged()
        }
    }
}

#Preview {
    RootView()
}
