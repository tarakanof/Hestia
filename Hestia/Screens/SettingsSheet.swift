import HestiaKit
import SwiftUI

/// Settings, opened by holding the top-right corner. For now only the Home
/// Assistant link; the PIN, brightness and night hours come with #8.
struct SettingsSheet: View {
    @ObservedObject var homeAssistant: HomeAssistantModel
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""

    var body: some View {
        NavigationStack {
            Form {
                homeAssistantSection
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
        Section {
            switch homeAssistant.status {
            case .signedIn(let server):
                LabeledContent("Connected to", value: server.url.absoluteString)
                Button("Sign Out", role: .destructive) {
                    Task { await homeAssistant.signOut() }
                }
            case .signedOut, .signingIn:
                TextField("Address", text: $address, prompt: Text("http://homeassistant.local:8123"))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(signIn)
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
            }
            if let problem = homeAssistant.problem {
                Text(problem.message).foregroundColor(.red)
            }
        } header: {
            Text("Home Assistant")
        } footer: {
            Text("Optional. Hestia signs in through Home Assistant's own login page and keeps the sign-in in this iPad's Keychain. Home Assistant brings the family calendars and, later, the dashboard.")
        }
    }

    private func signIn() {
        guard homeAssistant.status != .signingIn else { return }
        Task { await homeAssistant.signIn(address: address) }
    }
}

/// An invisible corner that opens Settings when held, so a passing touch never
/// does.
struct SettingsCorner: View {
    let open: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 120, height: 120)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 2, perform: open)
            .accessibilityLabel("Settings")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
    }
}
