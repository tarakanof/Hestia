import HestiaKit
import SwiftUI

/// The House screen in the chosen theme: the entities chosen in Settings as
/// cards by area, readable from across the room, or the HA dashboard.
struct HomeAssistantScreen: View {
    enum Mode: String {
        case buttons, dashboard
    }

    @ObservedObject var homeAssistant: HomeAssistantModel
    @ObservedObject var buttons: HAButtonsModel
    @ObservedObject var dashboard: HADashboardModel
    let openSettings: () -> Void
    var theme: Theme = .frame
    @AppStorage("ha.screenMode") private var mode = Mode.buttons
    @Environment(\.menuButtonShown) private var menuButtonShown

    private var look: HouseLook { .of(theme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HouseHeader(look: look) {
                if isSignedIn {
                    if mode == .buttons, !buttons.chosen.ids.isEmpty {
                        connectionText
                    }
                    HouseModeSwitch(mode: $mode, look: look)
                }
            }
            Group {
                if mode == .dashboard, isSignedIn, case .signedIn(let server) = homeAssistant.status {
                    HADashboardView(dashboard: dashboard, server: server)
                        // The dashboard's own controls stay clear of the menu button.
                        .padding(.bottom, menuButtonShown ? FrameMenuButton.clearance - 8 : 0)
                } else {
                    content
                }
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(look.background.ignoresSafeArea())
        .foregroundColor(look.ink)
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
            HouseMessage(
                title: "Sign in to Home Assistant in Settings",
                detail: "Then choose the buttons this screen shows.",
                look: look,
                action: openSettings
            )
        } else if buttons.chosen.ids.isEmpty {
            HouseMessage(
                title: "No buttons yet",
                detail: "Choose them in Settings › Home Assistant › Buttons.",
                look: look,
                action: openSettings
            )
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if let note {
                    Text(note).font(look.note(24)).foregroundColor(look.alert)
                }
                HouseSections(
                    sections: buttons.sections,
                    buttons: Dictionary(uniqueKeysWithValues: buttons.buttons.map { ($0.id, $0) }),
                    live: buttons.connection == .live,
                    pending: buttons.pending,
                    look: look
                ) { id in
                    Task { await buttons.tap(id) }
                }
            }
        }
    }

    private var connectionText: some View {
        Group {
            switch buttons.connection {
            case .live: Text("Connected").foregroundColor(look.mute)
            case .connecting: Text("Connecting…").foregroundColor(look.mute)
            case .offline, .signedOut, .refused: Text("Offline").foregroundColor(look.alert)
            }
        }
        .font(look.note(26))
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

/// Buttons | Dashboard: Frame's an outlined capsule with the choice in ink,
/// Paper's text tabs with an underline, Dial's pills.
struct HouseModeSwitch: View {
    @Binding var mode: HomeAssistantScreen.Mode
    var look: HouseLook = .frame

    var body: some View {
        switch look.theme {
        case .frame:
            HStack(spacing: 0) {
                item("Buttons", .buttons)
                item("Dashboard", .dashboard)
            }
            .padding(4)
            .background(Frame.card, in: Capsule())
            .overlay(Capsule().stroke(Frame.ink, lineWidth: 2))
        case .paper, .dial:
            HStack(spacing: look.theme == .dial ? 6 : 0) {
                item("Buttons", .buttons)
                item("Dashboard", .dashboard)
            }
        }
    }

    private func item(_ title: LocalizedStringKey, _ value: HomeAssistantScreen.Mode) -> some View {
        let selected = mode == value
        return Button {
            if mode != value {
                mode = value
                Log.display.notice("home assistant \(value.rawValue, privacy: .public)")
            }
        } label: {
            switch look.theme {
            case .frame:
                Text(title)
                    .font(Frame.text(19))
                    .padding(.horizontal, 20)
                    .frame(minHeight: 48)
                    .foregroundColor(selected ? Frame.paper : Frame.ink)
                    .background(selected ? Frame.ink : Color.clear, in: Capsule())
                    .contentShape(Capsule())
            case .paper:
                Text(title)
                    .font(look.control(19, selected: selected))
                    .foregroundColor(selected ? Paper.ink : Paper.mute)
                    .fixedSize()
                    .padding(.bottom, 4)
                    .overlay(alignment: .bottom) {
                        if selected { Rectangle().fill(Paper.ink).frame(height: 2) }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            case .dial:
                Text(title)
                    .font(look.control(19))
                    .fixedSize()
                    .padding(.horizontal, 18)
                    .frame(minHeight: 48)
                    .foregroundColor(selected ? DialPalette.day.background : DialPalette.day.dim)
                    .background(selected ? DialPalette.day.ink : Color.clear, in: Capsule())
                    .overlay(Capsule().stroke(selected ? Color.clear : HouseLook.dialBorder, lineWidth: 1))
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
        case "unavailable": return String(localized: "Unavailable", bundle: .app, locale: .app)
        // A scene is unknown until its first start.
        case "unknown" where domain != "scene" && domain != "script": return String(localized: "Unknown", bundle: .app, locale: .app)
        default: break
        }
        switch domain {
        case "light", "switch", "fan", "input_boolean", "binary_sensor":
            if state == "on" { return String(localized: "On", bundle: .app, locale: .app) }
            if state == "off" { return String(localized: "Off", bundle: .app, locale: .app) }
        case "scene":
            return String(localized: "Tap to start", bundle: .app, locale: .app)
        case "script":
            return state == "on" ? String(localized: "Running", bundle: .app, locale: .app) : String(localized: "Tap to run", bundle: .app, locale: .app)
        case "climate":
            switch state {
            case "off": return String(localized: "Off", bundle: .app, locale: .app)
            case "heat": return String(localized: "Heat", bundle: .app, locale: .app)
            case "cool": return String(localized: "Cool", bundle: .app, locale: .app)
            case "heat_cool": return String(localized: "Heat/Cool", bundle: .app, locale: .app)
            case "auto": return String(localized: "Auto", bundle: .app, locale: .app)
            case "dry": return String(localized: "Dry", bundle: .app, locale: .app)
            case "fan_only": return String(localized: "Fan only", bundle: .app, locale: .app)
            default: break
            }
        case "cover":
            switch state {
            case "open": return String(localized: "Open", bundle: .app, locale: .app)
            case "closed": return String(localized: "Closed", bundle: .app, locale: .app)
            case "opening": return String(localized: "Opening…", bundle: .app, locale: .app)
            case "closing": return String(localized: "Closing…", bundle: .app, locale: .app)
            default: break
            }
        default:
            break
        }
        if let unit, !unit.isEmpty { return "\(state) \(unit)" }
        return state.prefix(1).uppercased() + state.dropFirst().replacingOccurrences(of: "_", with: " ")
    }
}
