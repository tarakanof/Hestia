import HestiaKit
import SwiftUI

/// The Home Assistant screen (Frame theme): big buttons for the entities chosen
/// in Settings, readable from across the room, or the HA dashboard.
struct HomeAssistantScreen: View {
    enum Mode: String {
        case buttons, dashboard
    }

    @ObservedObject var homeAssistant: HomeAssistantModel
    @ObservedObject var buttons: HAButtonsModel
    @ObservedObject var dashboard: HADashboardModel
    let openSettings: () -> Void
    @AppStorage("ha.screenMode") private var mode = Mode.buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 20) {
                Text("Home Assistant").font(Frame.number(64))
                Spacer()
                if isSignedIn {
                    if mode == .buttons, !buttons.chosen.ids.isEmpty {
                        connectionText
                    }
                    ModeSwitch(mode: $mode)
                }
            }
            .padding(.bottom, 10)
            FrameRule()
            Group {
                if mode == .dashboard, isSignedIn, case .signedIn(let server) = homeAssistant.status {
                    HADashboardView(dashboard: dashboard, server: server)
                } else {
                    content
                }
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, 36)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Frame.paper.ignoresSafeArea())
        .foregroundColor(Frame.ink)
        // A new choice, or a new sign-in, starts a new subscription.
        // The dashboard has its own connection: the buttons' only runs while
        // they show.
        .task(id: FollowKey(signedIn: isSignedIn, ids: buttons.chosen.ids, mode: mode)) {
            guard isSignedIn, mode == .buttons, !buttons.chosen.ids.isEmpty else { return }
            await buttons.follow()
        }
    }

    private struct FollowKey: Equatable {
        let signedIn: Bool
        let ids: [String]
        let mode: Mode
    }

    private var isSignedIn: Bool {
        if case .signedIn = homeAssistant.status { return true }
        return false
    }

    @ViewBuilder private var content: some View {
        if !isSignedIn || buttons.connection == .signedOut {
            ScreenMessage(
                title: "Sign in to Home Assistant in Settings",
                detail: "Then choose the buttons this screen shows.",
                action: openSettings
            )
        } else if buttons.chosen.ids.isEmpty {
            ScreenMessage(
                title: "No buttons yet",
                detail: "Choose them in Settings › Home Assistant › Buttons.",
                action: openSettings
            )
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if let note {
                    Text(note).font(Frame.serif(24)).foregroundColor(Frame.alert)
                }
                ButtonGrid(buttons: buttons)
            }
        }
    }

    private var connectionText: some View {
        Group {
            switch buttons.connection {
            case .live: Text("Connected").foregroundColor(Frame.mute)
            case .connecting: Text("Connecting…").foregroundColor(Frame.mute)
            case .offline, .signedOut, .refused: Text("Offline").foregroundColor(Frame.alert)
            }
        }
        .font(Frame.serif(26))
    }

    private var note: LocalizedStringKey? {
        switch buttons.connection {
        case .offline: return "Lost the connection to Home Assistant. Trying again…"
        case .refused: return "Home Assistant refused Hestia's sign-in. Open this screen again to retry, or sign in again in Settings."
        default: break
        }
        switch buttons.problem {
        case .unreachable: return "That didn't reach Home Assistant. Try again."
        case .refused: return "Home Assistant couldn't do that."
        case nil: return nil
        }
    }
}

/// Buttons | Dashboard, like the button bar.
private struct ModeSwitch: View {
    @Binding var mode: HomeAssistantScreen.Mode

    var body: some View {
        HStack(spacing: 0) {
            item("Buttons", .buttons)
            item("Dashboard", .dashboard)
        }
        .padding(4)
        .background(Frame.card, in: Capsule())
        .overlay(Capsule().stroke(Frame.ink, lineWidth: 2))
    }

    private func item(_ title: LocalizedStringKey, _ value: HomeAssistantScreen.Mode) -> some View {
        Button {
            if mode != value {
                mode = value
                Log.display.notice("home assistant \(value.rawValue, privacy: .public)")
            }
        } label: {
            Text(title)
                .font(Frame.text(19))
                .padding(.horizontal, 20)
                .frame(minHeight: 48)
                .foregroundColor(mode == value ? Frame.paper : Frame.ink)
                .background(mode == value ? Frame.ink : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
}

/// Up to 12 buttons, four across.
private struct ButtonGrid: View {
    @ObservedObject var buttons: HAButtonsModel
    private let spacing: CGFloat = 16
    private let columns = 4

    var body: some View {
        GeometryReader { space in
            let rows = 3
            let height = (space.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns),
                spacing: spacing
            ) {
                ForEach(buttons.buttons) { button in
                    EntityButton(
                        button: button,
                        live: buttons.connection == .live,
                        pending: buttons.pending.contains(button.entityID)
                    ) {
                        Task { await buttons.tap(button.entityID) }
                    }
                    .frame(height: max(height, 120))
                }
            }
        }
    }
}

private struct EntityButton: View {
    let button: HAButtonsModel.Button
    let live: Bool
    let pending: Bool
    let action: () -> Void

    private var entity: HAEntityState? { button.state }
    private var on: Bool { live && entity?.isOn == true }
    private var tappable: Bool { live && entity?.tapAction != nil }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Image(systemName: entity?.symbol ?? "questionmark.square.dashed")
                        .font(.system(size: 36, weight: .semibold))
                    Spacer()
                    if pending {
                        ProgressView().tint(on ? Frame.paper : Frame.ink)
                    }
                }
                Spacer(minLength: 8)
                Text(entity?.name ?? button.entityID)
                    .font(Frame.text(24))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(entity?.stateText ?? String(localized: "Not in Home Assistant"))
                    .font(Frame.serif(22))
                    .foregroundColor(on ? Frame.paper.opacity(0.75) : Frame.mute)
                    .lineLimit(1)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundColor(on ? Frame.paper : Frame.ink)
            .background(on ? Frame.ink : (tappable ? Frame.card : Frame.fill), in: shape)
            .overlay(shape.stroke(Frame.ink, lineWidth: tappable ? 3 : 0))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!tappable || pending)
        .opacity(live ? 1 : 0.4)
        .accessibilityValue(Text(entity?.stateText ?? String(localized: "Not in Home Assistant")))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }
}

/// A screen-filling message with a way to Settings.
private struct ScreenMessage: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(Frame.serif(44))
            Text(detail).font(Frame.serif(28)).foregroundColor(Frame.mute)
            Button(action: action) {
                Label("Open Settings", systemImage: "gearshape")
                    .font(Frame.text(22))
                    .padding(.horizontal, 26)
                    .frame(minHeight: 60)
                    .foregroundColor(Frame.paper)
                    .background(Frame.ink, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension HAEntityState {
    /// An SF Symbol for the entity's domain (and state).
    var symbol: String {
        switch domain {
        case "light": isOn ? "lightbulb.fill" : "lightbulb"
        case "switch": "power"
        case "fan": isOn ? "fanblades.fill" : "fanblades"
        case "input_boolean": "switch.2"
        case "scene": "sparkles"
        case "script": "play.circle"
        case "cover": isOn ? "blinds.vertical.open" : "blinds.vertical.closed"
        case "lock": state == "unlocked" ? "lock.open" : "lock"
        case "sensor":
            switch deviceClass {
            case "temperature": "thermometer"
            case "humidity": "humidity"
            default: "gauge"
            }
        case "binary_sensor": state == "on" ? "circle.inset.filled" : "circle"
        case "climate": "thermometer"
        case "media_player": "play.rectangle"
        case "vacuum": "circle.circle"
        default: "square.grid.2x2"
        }
    }

    /// The state in words, as a button shows it.
    var stateText: String {
        switch state {
        case "unavailable": return String(localized: "Unavailable")
        case "unknown": return String(localized: "Unknown")
        default: break
        }
        switch domain {
        case "light", "switch", "fan", "input_boolean", "binary_sensor":
            if state == "on" { return String(localized: "On") }
            if state == "off" { return String(localized: "Off") }
        case "scene":
            return String(localized: "Tap to start")
        case "script":
            return state == "on" ? String(localized: "Running") : String(localized: "Tap to run")
        case "cover":
            switch state {
            case "open": return String(localized: "Open")
            case "closed": return String(localized: "Closed")
            case "opening": return String(localized: "Opening…")
            case "closing": return String(localized: "Closing…")
            default: break
            }
        default:
            break
        }
        if let unit, !unit.isEmpty { return "\(state) \(unit)" }
        return state.prefix(1).uppercased() + state.dropFirst().replacingOccurrences(of: "_", with: " ")
    }
}
