import HestiaKit
import SwiftUI

/// Settings, opened by holding the top-right corner, behind the PIN. For now
/// only the Home Assistant link; brightness, night hours and the rest come
/// with #8.
struct SettingsSheet: View {
    @ObservedObject var lock: SettingsLock
    @ObservedObject var homeAssistant: HomeAssistantModel
    /// Typing counts as using Settings (the keyboard's taps never reach Hestia).
    var onActivity: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @FocusState private var addressFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if lock.stage == .unlocked {
                    Form { homeAssistantSection }
                } else {
                    PinEntry(lock: lock, onActivity: onActivity)
                }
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
                    .focused($addressFocused)
                    // The PIN's keyboard is still up: carry it on to the address.
                    .onAppear { addressFocused = address.isEmpty }
                    .submitLabel(.go)
                    .onSubmit(signIn)
                    .onChange(of: address) { _ in onActivity() }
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

    private var title: String {
        switch lock.stage {
        case .choose: "Choose a Settings PIN"
        case .confirm: "Enter the PIN again"
        case .enter, .unlocked: "Enter the Settings PIN"
        }
    }

    private var hint: String {
        lock.stage == .choose ? "4 to 8 digits. Anyone at the panel will need it to change settings." : " "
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
