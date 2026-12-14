import HestiaKit
import SwiftUI

/// Settings › Calendars: Home Assistant's calendars with their colours. Each
/// starts with one from the palette; tapping a swatch keeps that one.
struct CalendarColorsSection: View {
    let source: HomeAssistantCalendar
    @ObservedObject var colors: CalendarColorChoices
    /// A member's calendars take their colour.
    var family = Family()
    /// A colour changed: reload so the screens show it.
    var onChange: () -> Void = {}
    @State private var calendars: [HACalendar]?
    @State private var unreachable = false

    var body: some View {
        SettingsSection(
            title: "Calendars",
            footer: Text("Calendars come from Home Assistant. Each gets a colour; tap another to change it.")
        ) {
            if let calendars {
                if calendars.isEmpty {
                    SettingsNote(text: Text(unreachable ? "Home Assistant can't be reached right now." : "Home Assistant has no calendars yet."))
                }
                let assigned = CalendarPalette.assign(
                    calendars.map(\.entityID), chosen: family.calendarColors(over: colors.chosen)
                )
                ForEach(calendars, id: \.entityID) { calendar in
                    row(calendar, selected: assigned[calendar.entityID] ?? 0)
                }
                let picked = calendars.map(\.entityID).filter { colors.chosen[$0] != nil && family.owner(of: $0) == nil }
                if !picked.isEmpty {
                    Button("Use Automatic Colours") {
                        for id in picked { colors.choose(nil, for: id) }
                        onChange()
                    }
                    .buttonStyle(FrameButtonStyle(kind: .outline))
                    .settingsRow()
                }
            } else {
                SettingsWait()
            }
        }
        .task {
            // Fresh from HA; the last load's list when HA can't be reached.
            if let listed = try? await source.listCalendars() {
                calendars = listed
            } else {
                calendars = await source.calendars
                unreachable = true
            }
        }
    }

    private func row(_ calendar: HACalendar, selected: Int) -> some View {
        HStack(spacing: 10) {
            Text(calendar.name).lineLimit(1)
            Spacer(minLength: 12)
            if let owner = family.owner(of: calendar.entityID) {
                Text("\(owner.name)'s colour").font(Frame.serif(16)).lineLimit(1)
                Circle().fill(owner.swatch).frame(width: 30, height: 30).padding(4)
            } else {
                swatches(calendar, selected: selected)
            }
        }
        .settingsRow()
    }

    private func swatches(_ calendar: HACalendar, selected: Int) -> some View {
        ForEach(CalendarPalette.swatches.indices, id: \.self) { index in
            let swatch = CalendarPalette.swatches[index]
            Button {
                colors.choose(index, for: calendar.entityID)
                onChange()
            } label: {
                Circle()
                    .fill(swatch.color.color)
                    .frame(width: 30, height: 30)
                    .overlay(Circle().stroke(Frame.ink, lineWidth: index == selected ? 3 : 0).padding(-4))
                    .padding(4)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(swatch.localizedName))
            .accessibilityAddTraits(index == selected ? .isSelected : [])
        }
    }
}

extension CalendarPalette.Swatch {
    /// The colour's name for VoiceOver; HestiaKit keeps it in English.
    var localizedName: String {
        switch name {
        case "Blue": String(localized: "Blue")
        case "Pink": String(localized: "Pink")
        case "Green": String(localized: "Green")
        case "Violet": String(localized: "Violet")
        case "Orange": String(localized: "Orange")
        case "Teal": String(localized: "Teal")
        case "Brown": String(localized: "Brown")
        case "Slate": String(localized: "Slate")
        default: name
        }
    }
}
