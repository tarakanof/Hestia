import HestiaKit
import SwiftUI

/// Settings › Home Assistant: the sign-in; signed in, also the House screen's
/// buttons and dashboard.
struct HomeAssistantSettingsPage: View {
    private let context: SettingsContext
    @ObservedObject private var homeAssistant: HomeAssistantModel
    @ObservedObject private var buttons: HAButtonsModel

    init(context: SettingsContext) {
        self.context = context
        buttons = context.buttons
        homeAssistant = context.homeAssistant
    }

    var body: some View {
        if case .signedIn(let server) = homeAssistant.status {
            SettingsForm(steps: 3) { step in
                Section {
                    LabeledContent("Connected to", value: server.url.absoluteString)
                    LabeledContent("Panel device", value: homeAssistant.deviceStatus.message)
                    if let problem = homeAssistant.problem { SettingsProblem(problem.message) }
                    Button("Sign Out", role: .destructive) { Task { await homeAssistant.signOut() } }
                }
                if step > 1 { HouseButtonsSection(buttons: buttons) }
                if step > 2 { DashboardSection(dashboard: context.dashboard) }
            }
            // For the buttons' names; the list of IDs is Hestia's own.
            .task {
                if case .loaded = buttons.catalog { return }
                await buttons.loadCatalog()
            }
            .reorderButton(shown: buttons.chosen.ids.count > 1)
        } else {
            SignInForm(homeAssistant: homeAssistant)
        }
    }
}

extension HomeAssistantModel {
    var isSignedIn: Bool {
        if case .signedIn = status { return true }
        return false
    }
}

/// The servers found on this network, or an address typed.
private struct SignInForm: View {
    @ObservedObject var homeAssistant: HomeAssistantModel
    @StateObject private var finder = HomeAssistantFinder()
    @State private var address = ""

    var body: some View {
        Form {
            Section {
                ForEach(finder.found, id: \.self) { found in
                    Button("Sign in to \(found.name)") {
                        Task { await homeAssistant.signIn(server: found.server) }
                    }
                    .disabled(homeAssistant.status == .signingIn)
                }
                if finder.found.isEmpty {
                    switch finder.search {
                    case .idle, .searching:
                        LabeledContent("Looking for Home Assistant…") { ProgressView() }
                    case .notAllowed:
                        Text("Hestia isn't allowed to search your network. Turn on Local Network for Hestia in the iPad's Settings › Privacy & Security, or type the address below.")
                    case .failed:
                        Text("Couldn't search your network. Type the address below.")
                    }
                }
            } header: {
                Text("Home Assistant on this network")
            }
            Section {
                HStack(spacing: 14) {
                    TextField("Address", text: $address, prompt: Text("http://homeassistant.local:8123"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(signIn)
                        .tappableField()
                    if homeAssistant.status == .signingIn {
                        ProgressView()
                    } else {
                        Button("Sign In", action: signIn)
                            // Otherwise a tap anywhere in the row is the button's.
                            .buttonStyle(.borderless)
                            .disabled(isBlank)
                    }
                }
                if let problem = homeAssistant.problem { SettingsProblem(problem.message) }
            } header: {
                Text("Or type its address")
            } footer: {
                Text("Optional. Hestia signs in through Home Assistant's own login page and keeps the sign-in in this iPad's Keychain. Home Assistant brings the family calendars, buttons and the dashboard.")
            }
        }
        // On the form: on a section they would run for each of its rows.
        .onAppear(perform: finder.start)
        .onDisappear(perform: finder.stop)
    }

    private var isBlank: Bool { address.trimmingCharacters(in: .whitespaces).isEmpty }

    private func signIn() {
        guard homeAssistant.status != .signingIn, !isBlank else { return }
        Task { await homeAssistant.signIn(address: address) }
    }
}

/// The House screen's buttons, in order: hold one to move it, swipe to remove.
private struct HouseButtonsSection: View {
    @ObservedObject var buttons: HAButtonsModel

    var body: some View {
        Section {
            ForEach(buttons.chosen.ids, id: \.self) { id in
                EntityLabel(entity: entities[id], id: id)
            }
            .onMove(perform: buttons.move)
            .onDelete(perform: buttons.remove)
            NavigationLink("Choose Buttons", value: SettingsRoute.buttons)
        } header: {
            Text("Buttons")
        } footer: {
            Text("Hold a button and drag to move it. Swipe left to remove it.")
        }
    }

    private var entities: [String: HAEntityState] {
        guard case .loaded(let all) = buttons.catalog else { return [:] }
        let chosen = Set(buttons.chosen.ids)
        return Dictionary(all.filter { chosen.contains($0.entityID) }.map { ($0.entityID, $0) }) { first, _ in first }
    }
}

/// Which of Home Assistant's dashboards the House screen opens.
private struct DashboardSection: View {
    @ObservedObject var dashboard: HADashboardModel
    @State private var text = ""
    @State private var refused = false
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            TextField("Dashboard", text: $text, prompt: Text("Default dashboard"))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(save)
                // Kept however the field is left: Return, another field, Done.
                .onChange(of: focused) { isFocused in if !isFocused { save() } }
                .onChange(of: text) { _ in refused = false }
                .onAppear { text = dashboard.path }
                .onDisappear(perform: save)
                .tappableField()
            if refused {
                SettingsProblem(String(localized: "Use the dashboard's path, like /lovelace/0 or /dashboard-kitchen.", bundle: .app, locale: .app))
            }
        } header: {
            Text("Dashboard")
        } footer: {
            Text("The path after the address, as in your browser. Empty opens Home Assistant's default dashboard. Anyone at the panel can use the dashboard, so sign Hestia in as a Home Assistant user without admin rights.")
        }
    }

    private func save() {
        guard text != dashboard.path else { return }
        refused = !dashboard.setPath(text)
    }
}
