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
    @State private var showsSettings = false
    @State private var screenBrightness = ScreenBrightness()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.state {
            case .ambient: AmbientScreen(calendar: calendar)
            case .glance: GlanceScreen(calendar: calendar)
            // Until the Calendar screens (Agenda / Week / Month) arrive, a touch
            // shows the same agenda.
            case .active: GlanceScreen(calendar: calendar)
            case .night: NightScreen()
            }
        }
        .overlay(alignment: .topTrailing) {
            SettingsCorner { showsSettings = true }
        }
        .sheet(isPresented: $showsSettings, onDismiss: settingsLock.relock) {
            SettingsSheet(lock: settingsLock, homeAssistant: homeAssistant)
        }
        .background(TouchObserver { model.send(.touch) })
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
                // HA's login page and the keyboard are other windows whose
                // touches Hestia never sees: hold Active while a sign-in runs,
                // so Settings doesn't close under it. At most 10 minutes, so an
                // abandoned login page still lets Settings time out and lock.
                if let started = homeAssistant.signInStarted, Date().timeIntervalSince(started) < 600 {
                    model.send(.touch)
                }
                model.send(.tick)
                await calendar.tick()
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
