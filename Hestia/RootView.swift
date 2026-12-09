import HestiaKit
import SwiftUI

/// Shows the screen for the current display state.
struct RootView: View {
    @StateObject private var model = DisplayModel()
    /// One per app: the HA session and the calendar sources share it.
    private static let calendarSources = CalendarSources()
    @StateObject private var calendar = Self.calendarSources.makeModel()
    @StateObject private var homeAssistant = HomeAssistantModel(
        session: Self.calendarSources.session, web: SystemWebSignIn()
    )
    @StateObject private var settingsLock = SettingsLock(store: KeychainPinStore(), attempts: DefaultsPinAttempts())
    @State private var showsSettings = false
    /// While Settings is open, its own activity decides when it closes.
    @State private var settingsIdle: SettingsIdle?
    @State private var screenBrightness = ScreenBrightness()
    /// Set once the calendar's source is picked at launch.
    @State private var calendarStarted = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.state {
            case .ambient: AmbientScreen(calendar: calendar)
            case .glance: GlanceScreen(calendar: calendar)
            case .active:
                VStack(spacing: 0) {
                    activeScreen
                    PanelBar(selected: model.screen, show: model.show, openSettings: openSettings)
                }
            case .night: NightScreen()
            }
        }
        .sheet(isPresented: $showsSettings, onDismiss: closedSettings) {
            SettingsSheet(
                lock: settingsLock, homeAssistant: homeAssistant,
                onActivity: { settingsIdle?.activity(at: Date()) },
                calendarSources: Self.calendarSources,
                onCalendarColorChange: { Task { await calendar.reload() } }
            )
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
            if Self.calendarSources.select(for: status, in: calendar) {
                Task { await calendar.start() }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            // Pick HA or the iPad before the first load, so a panel linked to
            // HA never asks for the iPad's calendars.
            await homeAssistant.load()
            _ = Self.calendarSources.select(for: homeAssistant.status, in: calendar)
            // HA refused the panel while reading: show it signed out, which
            // switches the calendar back to the iPad's.
            let link = homeAssistant
            calendar.onSignedOut = { Task { await link.load() } }
            calendarStarted = true
            await calendar.start()
        }
        .task {
            // Its own loop: a slow HA answer mustn't hold up the display's tick.
            while !Task.isCancelled {
                await calendar.tick()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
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
                // Calendar access may have been changed in Settings meanwhile,
                // and HA may have changed while the app was away.
                if calendarStarted { Task { await calendar.start() } }
            }
            applyBrightness(in: phase)
        }
    }

    @ViewBuilder private var activeScreen: some View {
        switch model.screen {
        case .today: GlanceScreen(calendar: calendar)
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
        let level = phase == .active ? DisplayBrightness.defaults.level(for: model.state) : nil
        if screenBrightness.set(level) {
            Log.brightness(level)
        }
    }
}

#Preview {
    RootView()
}
