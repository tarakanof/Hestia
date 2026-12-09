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
    @StateObject private var weather: WeatherModel
    @StateObject private var settingsLock = SettingsLock(store: KeychainPinStore(), attempts: DefaultsPinAttempts())
    @State private var showsSettings = false
    /// While Settings is open, its own activity decides when it closes.
    @State private var settingsIdle: SettingsIdle?
    @State private var screenBrightness = ScreenBrightness()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // One Home Assistant session, shared by the sign-in and the weather.
        let session = HASession(store: KeychainCredentialStore(), transport: URLSessionTransport())
        _homeAssistant = StateObject(wrappedValue: HomeAssistantModel(session: session, web: SystemWebSignIn()))
        _weather = StateObject(wrappedValue: WeatherModel.live(session: session))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.state {
            case .ambient: AmbientScreen(calendar: calendar, weather: weather)
            case .glance: GlanceScreen(calendar: calendar, weather: weather)
            case .active:
                VStack(spacing: 0) {
                    activeScreen
                    PanelBar(selected: model.screen, show: model.show, openSettings: openSettings)
                }
            case .night: NightScreen()
            }
        }
        .sheet(isPresented: $showsSettings, onDismiss: closedSettings) {
            SettingsSheet(lock: settingsLock, homeAssistant: homeAssistant, weather: weather) {
                settingsIdle?.activity(at: Date())
            }
        }
        .background(TouchObserver {
            model.send(.touch)
            settingsIdle?.activity(at: Date())
        })
        .onChange(of: homeAssistant.status) { status in
            if status == .signingIn {
                settingsIdle?.signInStarted(at: Date())
            } else {
                settingsIdle?.signInEnded(at: Date())
            }
        }
        .onChange(of: homeAssistant.status) { status in
            if status != .signingIn { Task { await weather.signInChanged() } }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task { await calendar.start() }
        .task { await homeAssistant.load() }
        .onAppear {
            if DebugOptions.current.simulatePerson {
                model.send(.presence(personSeen: true))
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
                await calendar.tick()
                Task { await weather.tick() }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onAppear { applyBrightness(in: scenePhase) }
        .onChange(of: model.state) { state in
            applyBrightness(in: scenePhase)
            // Nobody touched the panel for a while: close Settings, which locks it.
            if state != .active { showsSettings = false }
        }
        .onChange(of: scenePhase) { phase in
            Log.app.notice("scene \(String(describing: phase), privacy: .public)")
            // Catch up on the time spent away before lighting the screen.
            if phase == .active {
                model.send(.tick)
                // Calendar access may have been changed in Settings meanwhile.
                Task { await calendar.start() }
            }
            applyBrightness(in: phase)
        }
    }

    @ViewBuilder private var activeScreen: some View {
        switch model.screen {
        case .today: GlanceScreen(calendar: calendar, weather: weather)
        case .calendar:
            ComingScreen(title: "Calendar", detail: "Coming soon: Agenda, Week and Month.")
        case .weather: WeatherScreen(weather: weather)
        case .dashboard:
            ComingScreen(
                title: "Home Assistant",
                detail: "Coming soon: your Home Assistant dashboard, signed in from Settings."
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
        let level = phase == .active ? DisplayBrightness.defaults.level(for: model.state) : nil
        if screenBrightness.set(level) {
            Log.brightness(level)
        }
    }
}

#Preview {
    RootView()
}
