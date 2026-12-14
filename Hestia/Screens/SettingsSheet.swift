import HestiaKit
import SwiftUI

/// Settings, opened from the Settings button in the bar, behind the PIN. One
/// section (or group of sections) per area, each in its own file; this sheet
/// only lists them.
struct SettingsSheet: View {
    @ObservedObject var lock: SettingsLock
    @ObservedObject var homeAssistant: HomeAssistantModel
    @ObservedObject var presence: PresenceModel
    @ObservedObject var panel: PanelSettingsModel
    @ObservedObject var haButtons: HAButtonsModel
    @ObservedObject var toDo: ToDoModel
    @ObservedObject var haDashboard: HADashboardModel
    /// Its own section observes it.
    let weather: WeatherModel
    /// Typing counts as using Settings (the keyboard's taps never reach Hestia).
    var onActivity: () -> Void = {}
    /// Calendar colours (#18), shown while signed in to Home Assistant.
    var calendarSources: CalendarSources?
    var onCalendarColorChange: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @FocusState private var addressFocused: Bool
    @StateObject private var finder = HomeAssistantFinder()

    var body: some View {
        NavigationStack {
            Group {
                if lock.stage == .unlocked {
                    Form {
                        PanelDisplaySections(panel: panel)
                        ThemeSection(panel: panel)
                        FamilySection(
                            panel: panel, calendarSources: calendarSources, toDo: toDo,
                            signedIn: signedInSession != nil, onActivity: onActivity
                        )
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
                    PinEntry(lock: lock, onActivity: onActivity)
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
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var homeAssistantSection: some View {
        switch homeAssistant.status {
        case .signedIn(let server):
            Section {
                LabeledContent("Connected to", value: server.url.absoluteString)
                LabeledContent("Panel device", value: homeAssistant.deviceStatus.message)
                Button("Sign Out", role: .destructive) {
                    Task { await homeAssistant.signOut() }
                }
                problemText
            } header: {
                Text("Home Assistant")
            } footer: {
                Text(footer)
            }
            Section {
                NavigationLink {
                    HAButtonsSettings(buttons: haButtons, onActivity: onActivity)
                } label: {
                    LabeledContent("Buttons", value: "\(haButtons.chosen.ids.count)")
                }
            } footer: {
                Text("The buttons on the Home Assistant screen.")
            }
            Section {
                NavigationLink("To-do Lists") {
                    ToDoListsSettings(toDo: toDo, onActivity: onActivity)
                }
            } footer: {
                Text("Home Assistant's to-do lists. Anyone at the panel can tick items done.")
            }
            DashboardPathSection(dashboard: haDashboard, onActivity: onActivity)
        case .signedOut, .signingIn:
            Section {
                foundServers
            } header: {
                Text("Home Assistant on this network")
            }
            .onAppear(perform: finder.start)
            .onDisappear(perform: finder.stop)
            Section {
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
                Button(action: signIn) {
                    HStack {
                        Text("Sign In")
                        if homeAssistant.status == .signingIn {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(homeAssistant.status == .signingIn || address.trimmingCharacters(in: .whitespaces).isEmpty)
                problemText
            } header: {
                Text("Or type its address")
            } footer: {
                Text(footer)
            }
        }
    }

    @ViewBuilder private var foundServers: some View {
        if finder.found.isEmpty {
            switch finder.search {
            case .idle, .searching:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking for Home Assistant…").foregroundColor(.secondary)
                }
            case .notAllowed:
                Text("Hestia isn't allowed to search your network. Turn on Local Network for Hestia in the iPad's Settings › Privacy & Security, or type the address below.")
                    .foregroundColor(.secondary)
            case .failed:
                Text("Couldn't search your network. Type the address below.")
                    .foregroundColor(.secondary)
            }
        } else {
            ForEach(finder.found, id: \.self) { found in
                Button {
                    onActivity()
                    Task { await homeAssistant.signIn(server: found.server) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sign in to \(found.name)")
                        Text(found.server.url.absoluteString).font(.footnote).foregroundColor(.secondary)
                    }
                }
                .disabled(homeAssistant.status == .signingIn)
            }
        }
    }

    @ViewBuilder private var problemText: some View {
        if let problem = homeAssistant.problem {
            Text(problem.message).foregroundColor(.red)
        }
    }

    private var footer: String {
        String(localized: "Optional. Hestia signs in through Home Assistant's own login page and keeps the sign-in in this iPad's Keychain. Home Assistant brings the family calendars, buttons and the dashboard.")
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
        VStack(spacing: 20) {
            Text(title).font(.title2.weight(.semibold))
            SecureField("PIN", text: $entry)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .multilineTextAlignment(.center)
                .font(.title)
                .frame(maxWidth: 240)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(submit)
                .onChange(of: entry) { _ in onActivity() }
            Button("Continue", action: submit)
                .buttonStyle(.borderedProminent)
                .disabled(entry.isEmpty)
            Text(lock.message ?? hint)
                .foregroundColor(lock.message == nil ? .secondary : .red)
                .multilineTextAlignment(.center)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        case .choose: String(localized: "4 to 8 digits. Anyone at the panel will need it to change settings.")
        case .enter: String(localized: "Forgot the PIN? Delete Hestia and install it again from the Mac that set up this iPad.")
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
