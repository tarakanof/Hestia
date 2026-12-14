import HestiaKit
import SwiftUI
import WebKit

/// The dashboard's web view, with a loading and a retry state over it.
struct HADashboardView: View {
    @ObservedObject var dashboard: HADashboardModel
    let server: HAServer
    @State private var viewID = UUID()

    var body: some View {
        ZStack {
            WebViewHost(webView: dashboard.webView)
                .opacity(dashboard.load == .loaded ? 1 : 0)
            switch dashboard.load {
            case .idle, .loading:
                VStack(spacing: 16) {
                    ProgressView().scaleEffect(1.6).tint(Frame.ink)
                    Text("Opening the dashboard…").font(Frame.serif(28)).foregroundColor(Frame.mute)
                }
            case .failed:
                VStack(alignment: .leading, spacing: 18) {
                    Text("The dashboard didn't open").font(Frame.serif(44))
                    Text("Home Assistant didn't answer, or that page doesn't exist. Check the dashboard in Settings › Home Assistant.")
                        .font(Frame.serif(28)).foregroundColor(Frame.mute)
                    Button(action: dashboard.retry) {
                        Label("Try Again", systemImage: "arrow.clockwise")
                            .font(Frame.text(22))
                            .padding(.horizontal, 26)
                            .frame(minHeight: 60)
                            .foregroundColor(Frame.paper)
                            .background(Frame.ink, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .loaded:
                EmptyView()
            }
        }
        .onAppear { dashboard.show(server: server, by: viewID) }
        .onDisappear { dashboard.hide(at: Date(), by: viewID) }
    }
}

/// Holds whichever web view the model has now.
private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView?

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        guard container.subviews.first !== webView else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        guard let webView else { return }
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
    }
}

/// Settings › Home Assistant › Dashboard: which dashboard the screen opens.
struct DashboardPathSection: View {
    @ObservedObject var dashboard: HADashboardModel
    var onActivity: () -> Void = {}
    @State private var text = ""
    @State private var refused = false
    @FocusState private var focused: Bool

    var body: some View {
        SettingsSection(
            title: "Dashboard",
            footer: Text("The path after the address, as in your browser. Empty opens Home Assistant's default dashboard. Anyone at the panel can use the dashboard, so sign Hestia in as a Home Assistant user without admin rights.")
        ) {
            TextField("Dashboard", text: $text, prompt: Text("Default dashboard"))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(save)
                // Kept however the field is left: Return, another field, Done.
                .onChange(of: focused) { isFocused in if !isFocused { save() } }
                .onChange(of: text) { _ in
                    onActivity()
                    refused = false
                }
                .frameField()
                .settingsRow()
            if refused {
                SettingsNote(text: Text("Use the dashboard's path, like /lovelace/0 or /dashboard-kitchen."), isProblem: true)
            }
        }
        .onAppear { text = dashboard.path }
        .onDisappear(perform: save)
    }

    private func save() {
        guard text != dashboard.path else { return }
        refused = !dashboard.setPath(text)
    }
}
