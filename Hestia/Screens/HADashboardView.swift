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
