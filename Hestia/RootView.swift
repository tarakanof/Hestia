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
    @StateObject private var homeAssistant = HomeAssistantModel(
        session: HASession(store: KeychainCredentialStore(), transport: URLSessionTransport()),
        web: SystemWebSignIn()
    )
    @StateObject private var settingsLock = SettingsLock(store: KeychainPinStore(), attempts: DefaultsPinAttempts())
    @StateObject private var panelSettings = PanelSettingsModel()
    @State private var showsSettings = false
    /// While Settings is open, its own activity decides when it closes.
    @State private var settingsIdle: SettingsIdle?
    @State private var screenBrightness = ScreenBrightness()
    @Environment(\.scenePhase) private var scenePhase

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
        }
        .sheet(isPresented: $showsSettings, onDismiss: closedSettings) {
            SettingsSheet(lock: settingsLock, homeAssistant: homeAssistant, panel: panelSettings) {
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
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onAppear {
            model.apply(panelSettings.settings.display)
            applyBrightness(in: scenePhase)
        }
        .onChange(of: panelSettings.settings) { settings in
            model.apply(settings.display)
            applyBrightness(in: scenePhase)
        }
        .onChange(of: panelSettings.preview) { _ in applyBrightness(in: scenePhase) }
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
        case .today: ThemedGlance(theme: panelSettings.settings.theme, calendar: calendar)
        case .calendar:
            ComingScreen(title: "Calendar", detail: "Coming soon: Agenda, Week and Month.")
        case .weather:
            ComingScreen(title: "Weather", detail: "Coming soon: now, today by the hour, and the week.")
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
        let level = phase == .active ? panelSettings.brightness(for: model.state) : nil
        // A slider being dragged changes the level many times a second: log
        // only the levels the panel settles on.
        if screenBrightness.set(level), panelSettings.preview == nil {
            Log.brightness(level)
        }
    }
}

#Preview {
    RootView()
}
