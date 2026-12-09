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
    @StateObject private var presence: PresenceModel = {
        let debug = DebugOptions.current
        if debug.fakeCamera {
            let camera = FakeCamera(fallback: debug.simulatePerson ? "person" : "nobody")
            return PresenceModel(camera: camera, permission: FakeCameraPermission())
        }
        return PresenceModel(camera: FrontCamera(), permission: SystemCameraPermission())
    }()
    @StateObject private var settingsLock = SettingsLock(store: KeychainPinStore(), attempts: DefaultsPinAttempts())
    @State private var showsSettings = false
    /// While Settings is open, its own activity decides when it closes.
    @State private var settingsIdle: SettingsIdle?
    @State private var screenBrightness = ScreenBrightness()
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
        .overlay(alignment: .bottomLeading) {
            if DebugOptions.current.presenceOverlay { PresenceOverlay(presence: presence) }
        }
        .sheet(isPresented: $showsSettings, onDismiss: closedSettings) {
            SettingsSheet(lock: settingsLock, homeAssistant: homeAssistant, presence: presence) {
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
        .task {
            presence.connect(model)
            // One permission prompt at a time: the calendar's, then the camera's.
            await calendar.start()
            await presence.start()
        }
        .task { await presence.run() }
        .task { await homeAssistant.load() }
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
        .onAppear { applyBrightness(in: scenePhase) }
        .onChange(of: model.state) { state in
            presence.displayStateChanged(state)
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
                presence.refreshAccess()
            }
            presence.setInFront(phase == .active)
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
            // The camera must not take Hestia's own dimming for a person.
            presence.brightnessChanged()
        }
    }
}

#Preview {
    RootView()
}
