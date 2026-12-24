import HestiaKit
import SwiftUI

/// Settings › Calendar: whose each calendar is and its colour, and the
/// countdowns.
struct CalendarSettingsPage: View {
    private let context: SettingsContext
    @ObservedObject private var panel: PanelSettingsModel
    @ObservedObject private var colors: CalendarColorChoices
    @State private var calendars: [CalendarChoice]?
    @State private var isLoading = true

    init(context: SettingsContext) {
        self.context = context
        panel = context.panel
        colors = context.calendarSources.colors
    }

    private var family: Family { panel.settings.family }
    /// Each has two menus.
    private static let rowsAStep = 2

    var body: some View {
        let listed = calendars?.adding(family.usedCalendars) ?? []
        SettingsForm(steps: 2 + listed.count / Self.rowsAStep) { step in
            Section {
                if let calendars {
                    if listed.isEmpty { Text("No calendars to choose from.").foregroundColor(.secondary) }
                    // The iPad's own calendars bring their colours.
                    let assigned = context.calendarSources.kind == .homeAssistant
                        ? CalendarPalette.assign(calendars.map(\.id), chosen: family.calendarColors(over: colors.chosen))
                        : [:]
                    ForEach(listed.prefix(step * Self.rowsAStep)) { calendar in
                        CalendarRow(
                            name: calendar.name, color: assigned[calendar.id], members: family.members,
                            assignment: assignment(of: calendar.id), chosenColor: color(of: calendar.id)
                        )
                    }
                } else if isLoading {
                    ProgressView()
                } else {
                    SettingsProblem(String(localized: "The calendars can't be read right now.", bundle: .app, locale: .app))
                }
            } header: {
                Text("Calendars")
            } footer: {
                Text("A member's calendars show in their own view, in their colour. Everyone's are the whole family's.")
            }
            if step > 1 {
                Section {
                    ForEach(Countdowns.byDate(panel.settings.countdowns)) { countdown in
                        NavigationLink(value: SettingsRoute.countdown(countdown.id)) {
                            LabeledContent {
                                Text(countdown.day.date(in: .autoupdatingCurrent) ?? .now, format: .appDateTime.day().month().year())
                            } label: {
                                Text(verbatim: [countdown.emoji, countdown.title].compactMap { $0 }.joined(separator: " "))
                            }
                        }
                    }
                    if panel.settings.countdowns.count < Countdown.maxCount {
                        NavigationLink("Add Countdown", value: SettingsRoute.countdown(nil))
                    }
                } header: {
                    Text("Countdowns")
                } footer: {
                    Text("Home shows the nearest one. A countdown hides by itself the day after its date.")
                }
            }
        }
        .task {
            calendars = await context.calendarSources.choices()
            isLoading = false
        }
    }

    private func assignment(of calendar: String) -> Binding<CalendarAssignment> {
        Binding {
            family.assignment(of: calendar)
        } set: { new in
            var family = family
            family.assign(calendar, to: new)
            panel.settings.family = family.validated()
        }
    }

    private func color(of calendar: String) -> Binding<Int?> {
        Binding {
            colors.chosen[calendar]
        } set: { new in
            colors.choose(new, for: calendar)
            context.reloadCalendar()
        }
    }
}

/// A calendar in one row: its colour, its name, whose it is and, when it is no
/// member's, which colour.
private struct CalendarRow: View {
    let name: String
    let color: Int?
    let members: [FamilyMember]
    @Binding var assignment: CalendarAssignment
    @Binding var chosenColor: Int?

    var body: some View {
        HStack(spacing: 10) {
            if let color {
                Circle().fill(CalendarPalette.swatches[color].color.color).frame(width: 14, height: 14)
            }
            Text(verbatim: name).lineLimit(1)
            Spacer(minLength: 8)
            if color != nil, !isAMembers {
                ColorPickerRow(title: "Colour", selection: $chosenColor, offersAutomatic: true)
            }
            Picker("Whose", selection: $assignment) {
                Text("No one").tag(CalendarAssignment.nobody)
                Text("Everyone").tag(CalendarAssignment.everyone)
                ForEach(members) { Text(verbatim: $0.name).tag(CalendarAssignment.member($0.id)) }
                if assignment == .several { Text("Several people").tag(CalendarAssignment.several) }
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private var isAMembers: Bool {
        switch assignment {
        case .member, .several: true
        case .nobody, .everyone: false
        }
    }
}
