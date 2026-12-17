import HestiaKit
import SwiftUI

/// Settings, opened from the rail's SETUP, behind the PIN: a full Frame page
/// in every theme (#56). One section (or group of sections) per area, each in
/// its own file; this page only lists them.
struct SettingsSheet: View {
    @ObservedObject var lock: SettingsLock
    @ObservedObject var language: LanguageModel
    @ObservedObject var homeAssistant: HomeAssistantModel
    @ObservedObject var presence: PresenceModel
    @ObservedObject var panel: PanelSettingsModel
    @ObservedObject var haButtons: HAButtonsModel
    @ObservedObject var toDo: ToDoModel
    /// The member editor's Home Assistant person picker observes it.
    let people: PeopleModel
    @ObservedObject var haDashboard: HADashboardModel
    /// Its own section observes it.
    let weather: WeatherModel
    /// Typing counts as using Settings (the keyboard's taps never reach Hestia).
    var onActivity: () -> Void = {}
    /// Calendar colours (#18), shown while signed in to Home Assistant.
    var calendarSources: CalendarSources?
    var onCalendarColorChange: () -> Void = {}
    /// Done was tapped.
    var close: () -> Void = {}
    @State private var address = ""
    @FocusState private var addressFocused: Bool
    @StateObject private var finder = HomeAssistantFinder()

    var body: some View {
        NavigationStack {
            Group {
                if lock.stage == .unlocked {
                    page {
                        LanguageSection(language: language)
                        PanelDisplaySections(panel: panel)
                        ThemeSection(panel: panel)
                        FamilySection(
                            panel: panel, calendarSources: calendarSources, toDo: toDo, people: people,
                            signedIn: signedInSession != nil, onActivity: onActivity
                        )
                        CountdownsSection(panel: panel, onActivity: onActivity)
                        PresenceSection(presence: presence, onActivity: onActivity)
                        homeAssistantSection
                        if case .signedIn = homeAssistant.status, let calendarSources {
                            CalendarColorsSection(
                                source: calendarSources.homeAssistant, colors: calendarSources.colors,
                                family: panel.settings.family,
                                onChange: onCalendarColorChange
                            )
                        }
                        WeatherSettingsSection(
                            weather: weather, session: signedInSession, onActivity: onActivity
                        )
                        PinSection(lock: lock, onActivity: onActivity)
                    }
                } else {
                    page {
                        PinEntry(lock: lock, onActivity: onActivity)
                    }
                }
            }
            // Whether the on-screen keyboard came up: the wall iPad can't be
            // watched from the Mac, only read through its log.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                Log.app.notice("keyboard shown")
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                Log.app.notice("keyboard hidden")
            }
        }
    }

    private func page(@ViewBuilder content: () -> some View) -> some View {
        SettingsPage(title: Text("Settings"), isRoot: true) {
            Button("Done", action: close)
                .buttonStyle(FrameButtonStyle())
        } content: {
            content()
        }
    }

    @ViewBuilder private var homeAssistantSection: some View {
        switch homeAssistant.status {
        case .signedIn(let server):
            SettingsSection(title: "Home Assistant", footer: Text(footer)) {
                SettingsValueRow(label: "Connected to", value: server.url.absoluteString)
                SettingsValueRow(label: "Panel device", value: homeAssistant.deviceStatus.message)
                problemText
                Button("Sign Out") {
                    Task { await homeAssistant.signOut() }
                }
                .buttonStyle(FrameButtonStyle(kind: .destructive))
                .settingsRow()
            }
            // How to send the panel a message (#90).
            SettingsSection(footer: Text("Call this action from an automation or Developer tools, with a title and a message. On the Frame theme it stays on Home until someone taps Done; on Paper and Dial it shows for 30 seconds. Add data: tag to replace it later; send clear_notification with the same tag to take it away. With more than one Hestia in Home Assistant, use notify.send_message with this panel's notify entity instead.")) {
                SettingsValueRow(
                    label: "Messages to Home",
                    value: HADeviceInfo.notifyAction(deviceName: HADeviceInfo.defaultName)
                )
            }
            SettingsSection(footer: Text("The buttons on the Home Assistant screen.")) {
                SettingsLink("Buttons", value: "\(haButtons.chosen.ids.count)") {
                    HAButtonsSettings(buttons: haButtons, onActivity: onActivity)
                }
            }
            SettingsSection(footer: Text("Home Assistant's to-do lists. Anyone at the panel can tick items done.")) {
                SettingsLink("To-do Lists") {
                    ToDoListsSettings(toDo: toDo, onActivity: onActivity)
                }
            }
            DashboardPathSection(dashboard: haDashboard, onActivity: onActivity)
        case .signedOut, .signingIn:
            SettingsSection(title: "Home Assistant on this network") {
                foundServers
            }
            .onAppear(perform: finder.start)
            .onDisappear(perform: finder.stop)
            SettingsSection(title: "Or type its address", footer: Text(footer)) {
                TextField("Address", text: $address, prompt: Text("http://homeassistant.local:8123"))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($addressFocused)
                    .submitLabel(.go)
                    .onSubmit(signIn)
                    .onChange(of: address) { [address] new in
                        onActivity()
                        if address.isEmpty != new.isEmpty {
                            Log.app.notice("address \(new.isEmpty ? "cleared" : "typed", privacy: .public)")
                        }
                    }
                    .onChange(of: addressFocused) { focused in
                        Log.app.notice("address field \(focused ? "focused" : "left", privacy: .public)")
                    }
                    .frameField()
                    .settingsRow()
                HStack(spacing: 14) {
                    Button("Sign In", action: signIn)
                        .buttonStyle(FrameButtonStyle())
                        .disabled(homeAssistant.status == .signingIn || address.trimmingCharacters(in: .whitespaces).isEmpty)
                    if homeAssistant.status == .signingIn {
                        ProgressView()
                    }
                }
                .settingsRow()
                problemText
            }
        }
    }

    @ViewBuilder private var foundServers: some View {
        if finder.found.isEmpty {
            switch finder.search {
            case .idle, .searching:
                SettingsWait(text: "Looking for Home Assistant…")
            case .notAllowed:
                SettingsNote(text: Text("Hestia isn't allowed to search your network. Turn on Local Network for Hestia in the iPad's Settings › Privacy & Security, or type the address below."))
            case .failed:
                SettingsNote(text: Text("Couldn't search your network. Type the address below."))
            }
        } else {
            ForEach(finder.found, id: \.self) { found in
                Button {
                    onActivity()
                    Task { await homeAssistant.signIn(server: found.server) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sign in to \(found.name)").font(Frame.text(17, weight: .heavy))
                        Text(found.server.url.absoluteString).font(Frame.serif(15)).foregroundColor(Frame.ink.opacity(0.65))
                    }
                    .settingsRow()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(homeAssistant.status == .signingIn)
            }
        }
    }

    @ViewBuilder private var problemText: some View {
        if let problem = homeAssistant.problem {
            SettingsNote(text: Text(problem.message), isProblem: true)
        }
    }

    private var footer: String {
        String(localized: "Optional. Hestia signs in through Home Assistant's own login page and keeps the sign-in in this iPad's Keychain. Home Assistant brings the family calendars, buttons and the dashboard.", bundle: .app, locale: .app)
    }

    private var signedInSession: HASession? {
        if case .signedIn = homeAssistant.status { return homeAssistant.session }
        return nil
    }

    private func signIn() {
        onActivity()
        guard homeAssistant.status != .signingIn,
              !address.trimmingCharacters(in: .whitespaces).isEmpty
        else { return }
        Task { await homeAssistant.signIn(address: address) }
    }
}

/// Asks for the PIN, or to choose one the first time.
struct PinEntry: View {
    @ObservedObject var lock: SettingsLock
    var onActivity: () -> Void = {}
    @State private var entry = ""
    @FocusState private var focused: Bool

    var body: some View {
        PinCard(
            title: title, note: lock.message ?? hint, isProblem: lock.message != nil,
            entry: $entry, focused: $focused, submit: submit
        )
        .onChange(of: entry) { _ in onActivity() }
        .onAppear { focused = true }
    }

    private var title: LocalizedStringKey {
        switch lock.stage {
        case .choose: "Choose a Settings PIN"
        case .confirm: "Enter the PIN again"
        case .enter, .unlocked: "Enter the Settings PIN"
        }
    }

    private var hint: String {
        switch lock.stage {
        case .choose: String(localized: "4 to 8 digits. Anyone at the panel will need it to change settings.", bundle: .app, locale: .app)
        case .enter: String(localized: "Forgot the PIN? Delete Hestia and install it again from the Mac that set up this iPad.", bundle: .app, locale: .app)
        case .confirm, .unlocked: " "
        }
    }

    private func submit() {
        guard !entry.isEmpty else { return }
        lock.submit(entry)
        entry = ""
        // Keep the keyboard up for the next step (confirm, or another try).
        // Return ends editing after this handler, so refocus on the next turn.
        DispatchQueue.main.async { focused = true }
    }
}
