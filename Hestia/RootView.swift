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
    @StateObject private var homeAssistant = HomeAssistantModel.live()
    @StateObject private var panelFeed = PanelFeed()
    @StateObject private var control = PanelControl()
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
        .sheet(isPresented: $showsSettings, onDismiss: closedSettings) {
            SettingsSheet(lock: settingsLock, homeAssistant: homeAssistant) {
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
        .task {
            if let device = homeAssistant.device { await panelFeed.run(display: model, device: device) }
        }
        .task(id: homeAssistant.status) {
            await homeAssistant.listen { [model, control] command in control.apply(command, to: model) }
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
                control.tick()
                await calendar.tick()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onAppear { applyBrightness(in: scenePhase) }
        .onChange(of: model.state) { state in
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
        let level = phase == .active ? (control.brightness ?? DisplayBrightness.defaults.level(for: model.state)) : nil
        if screenBrightness.set(level) {
            Log.brightness(level)
        }
    }
}

#Preview {
    RootView()
}
