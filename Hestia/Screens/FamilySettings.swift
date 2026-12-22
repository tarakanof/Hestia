import HestiaKit
import SwiftUI

/// Settings › Family: the row that opens the family's page.
struct FamilySection: View {
    @ObservedObject var panel: PanelSettingsModel
    let calendarSources: CalendarSources?
    @ObservedObject var toDo: ToDoModel
    let people: PeopleModel
    let signedIn: Bool
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsSection(
            footer: Text("Family members get a button on Home that opens their page, and a chip on the Calendar screen that shows only their calendars.")
        ) {
            SettingsLink("Family", value: "\(panel.settings.family.members.count)") {
                FamilySettings(
                    panel: panel, calendarSources: calendarSources, toDo: toDo, people: people,
                    signedIn: signedIn, onActivity: onActivity
                )
            }
        }
    }
}

/// The members, in chip order, and the calendars everyone shares.
struct FamilySettings: View {
    @ObservedObject var panel: PanelSettingsModel
    let calendarSources: CalendarSources?
    @ObservedObject var toDo: ToDoModel
    let people: PeopleModel
    let signedIn: Bool
    var onActivity: () -> Void = {}
    @State private var calendars: [CalendarChoice]?
    @State private var newMember = Self.blank(in: Family())

    private var family: Family { panel.settings.family }

    var body: some View {
        SettingsPage(title: Text("Family")) {
            SettingsSection(
                title: "Members",
                footer: Text("Up to \(Family.maxMembers) members. The arrows change the order of the chips.")
            ) {
                let members = family.members
                ForEach(members) { member in
                    let index = members.firstIndex { $0.id == member.id } ?? 0
                    HStack(spacing: 8) {
                        NavigationLink {
                            editor(for: member, isNew: false)
                        } label: {
                            HStack(spacing: 12) {
                                MemberPicture(member: member, size: 36)
                                Text(member.name)
                                Spacer(minLength: 8)
                                if member.layout == .bigAndSimple {
                                    Text("Big & simple").font(Frame.serif(16))
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 15, weight: .heavy))
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 8)
                        SettingsOrderButtons(index: index, count: members.count) { from, to in
                            onActivity()
                            update { $0.members.move(fromOffsets: from, toOffset: to) }
                        }
                    }
                    .settingsRow()
                }
                if members.count < Family.maxMembers {
                    SettingsLink {
                        editor(for: newMember, isNew: true)
                    } label: {
                        Label("Add Member", systemImage: "plus")
                    }
                }
            }
            SettingsSection(
                title: "Shared Calendars",
                footer: Text("Calendars the whole family shares. They stay on the Calendar, faded, while a member's chip is on.")
            ) {
                calendarToggles { id in
                    Binding(
                        get: { family.sharedCalendars.contains(id) },
                        set: { on in
                            onActivity()
                            update { family in
                                family.sharedCalendars.removeAll { $0 == id }
                                if on { family.sharedCalendars.append(id) }
                            }
                        }
                    )
                }
            }
        }
        .task { calendars = await calendarSources?.choices() }
        // Fresh each visit and after each add, so it suggests a colour nobody has.
        .onAppear { newMember = Self.blank(in: family) }
        .onChange(of: family.members.count) { _ in newMember = Self.blank(in: family) }
    }

    @ViewBuilder
    private func calendarToggles(_ binding: @escaping (String) -> Binding<Bool>) -> some View {
        if let calendars {
            if calendars.isEmpty {
                SettingsNote(text: Text("No calendars to choose from."))
            }
            ForEach(calendars.adding(family.sharedCalendars)) { choice in
                Toggle(choice.name, isOn: binding(choice.id))
                    .toggleStyle(FrameToggleStyle())
                    .settingsRow()
            }
        } else if calendarSources == nil {
            SettingsNote(text: Text("No calendars to choose from."))
        } else {
            SettingsWait()
        }
    }

    private func editor(for member: FamilyMember, isNew: Bool) -> some View {
        MemberEditor(
            member: member, isNew: isNew, calendars: calendars?.adding(member.calendars), toDo: toDo, people: people, signedIn: signedIn,
            panel: panel,
            onActivity: onActivity,
            save: { saved in
                update { family in
                    if let index = family.members.firstIndex(where: { $0.id == saved.id }) {
                        family.members[index] = saved
                    } else {
                        family.members.append(saved)
                    }
                }
            },
            remove: isNew ? nil : {
                update { $0.members.removeAll { $0.id == member.id } }
            }
        )
    }

    private func update(_ change: (inout Family) -> Void) {
        var family = panel.settings.family
        change(&family)
        panel.settings.family = family.validated()
    }

    /// A new member with the first colour nobody has yet.
    static func blank(in family: Family) -> FamilyMember {
        let taken = Set(family.members.map(\.color))
        let color = CalendarPalette.swatches.indices.first { !taken.contains($0) } ?? 0
        return FamilyMember(name: "", color: color, picture: .default)
    }
}

/// One member: name, picture, colour, calendars, to-do list, Home Assistant
/// person and page layout. Nothing is kept until Save, except the school
/// timetable, which has its own.
struct MemberEditor: View {
    let isNew: Bool
    let calendars: [CalendarChoice]?
    @ObservedObject var toDo: ToDoModel
    let people: PeopleModel
    let signedIn: Bool
    let panel: PanelSettingsModel
    var onActivity: () -> Void = {}
    let save: (FamilyMember) -> Void
    let remove: (() -> Void)?
    @State private var draft: FamilyMember
    @State private var emoji: String
    @State private var confirmsRemove = false
    @Environment(\.dismiss) private var dismiss

    init(
        member: FamilyMember, isNew: Bool, calendars: [CalendarChoice]?, toDo: ToDoModel, people: PeopleModel,
        signedIn: Bool, panel: PanelSettingsModel,
        onActivity: @escaping () -> Void, save: @escaping (FamilyMember) -> Void, remove: (() -> Void)?
    ) {
        self.isNew = isNew
        self.calendars = calendars
        self.toDo = toDo
        self.people = people
        self.signedIn = signedIn
        self.panel = panel
        self.onActivity = onActivity
        self.save = save
        self.remove = remove
        _draft = State(initialValue: member)
        if case .emoji(let text) = member.picture {
            _emoji = State(initialValue: text)
        } else {
            _emoji = State(initialValue: "")
        }
    }

    private var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SettingsPage(title: isNew ? Text("New Member") : Text(trimmedName)) {
            Button("Save") {
                save(draft)
                dismiss()
            }
            .buttonStyle(FrameButtonStyle())
            .disabled(trimmedName.isEmpty)
        } content: {
            SettingsSection {
                HStack(spacing: 14) {
                    MemberPicture(member: draft, size: 44)
                    TextField("Name", text: $draft.name)
                        .font(Frame.serif(22))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onChange(of: draft.name) { _ in onActivity() }
                        .frameField()
                }
                .settingsRow()
            }
            SettingsSection(title: "Picture") {
                TextField("Emoji", text: $emoji, prompt: Text("Type an emoji"))
                    .onChange(of: emoji) { text in
                        onActivity()
                        if let first = text.first {
                            draft.picture = .emoji(String(first))
                        } else if case .emoji = draft.picture {
                            draft.picture = .default
                        }
                    }
                    .frameField()
                    .settingsRow()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                    ForEach(FamilyMember.Picture.symbols, id: \.self) { symbol in
                        let selected = draft.picture == .symbol(symbol)
                        Button {
                            emoji = ""
                            draft.picture = .symbol(symbol)
                        } label: {
                            Image(systemName: symbol)
                                .font(.title2)
                                .frame(width: 48, height: 48)
                                .background(selected ? draft.swatch.opacity(0.25) : Color.clear, in: Circle())
                                .overlay(Circle().stroke(selected ? draft.swatch : .clear, lineWidth: 2))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: symbol))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
                .settingsRow()
            }
            SettingsSection(title: "Colour", footer: Text("Their calendars take this colour.")) {
                HStack(spacing: 6) {
                    ForEach(CalendarPalette.swatches.indices, id: \.self) { index in
                        let swatch = CalendarPalette.swatches[index]
                        Button {
                            draft.color = index
                        } label: {
                            Circle()
                                .fill(swatch.color.color)
                                .frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Frame.ink, lineWidth: index == draft.color ? 3 : 0).padding(-4))
                                .padding(5)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(swatch.localizedName))
                        .accessibilityAddTraits(index == draft.color ? .isSelected : [])
                    }
                }
                .settingsRow()
            }
            SettingsSection(title: "Their Calendars") {
                if let calendars {
                    if calendars.isEmpty {
                        SettingsNote(text: Text("No calendars to choose from."))
                    }
                    ForEach(calendars) { choice in
                        Toggle(choice.name, isOn: Binding(
                            get: { draft.calendars.contains(choice.id) },
                            set: { on in
                                onActivity()
                                draft.calendars.removeAll { $0 == choice.id }
                                if on { draft.calendars.append(choice.id) }
                            }
                        ))
                        .toggleStyle(FrameToggleStyle())
                        .settingsRow()
                    }
                } else {
                    SettingsNote(text: Text("The calendars can't be read right now."))
                }
            }
            SettingsSection(
                title: "To-do List",
                footer: Text("Shown on their page; anyone at the panel can tick items done. Use a Local To-do list, which reaches the panel at once.")
            ) {
                toDoPicker
            }
            MemberPersonSection(person: $draft.person, people: people, signedIn: signedIn)
            SchoolSection(member: draft, isNew: isNew, panel: panel, onActivity: onActivity)
            SettingsSection(
                title: "Their Page",
                footer: Text("Big & simple is for a child: larger type, today first, fewer details.")
            ) {
                SettingsSegments(selection: $draft.layout, options: [
                    (.standard, "Standard"), (.bigAndSimple, "Big & simple"),
                ])
                .settingsRow()
                // A list on the standard page is a plain to-do list (#78).
                if draft.choresNeedBigLayout {
                    SettingsNote(text: Text("Chores with the progress bar and the celebration show on Big & simple."))
                }
            }
            if let remove {
                Button("Remove Member") { confirmsRemove = true }
                    .buttonStyle(FrameButtonStyle(kind: .destructive))
                    .confirmationDialog("Remove \(trimmedName)?", isPresented: $confirmsRemove, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) {
                            remove()
                            dismiss()
                        }
                    }
            }
        }
        .task { if signedIn { await toDo.loadCatalog() } }
    }

    @ViewBuilder private var toDoPicker: some View {
        if signedIn {
            switch toDo.catalog {
            case .idle, .loading:
                SettingsWait()
            case .failed:
                SettingsNote(text: Text("Couldn't get the lists from Home Assistant."), isProblem: true)
                if let list = draft.toDoList { SettingsNote(text: Text(verbatim: list)) }
            case .loaded(let lists):
                SettingsMenu(label: "List", value: listTitle(in: lists)) {
                    Picker("List", selection: $draft.toDoList) {
                        Text("None").tag(String?.none)
                        ForEach(lists) { list in
                            Text(list.name).tag(Optional(list.entityID))
                        }
                        // A list HA no longer has stays chosen until changed.
                        if let chosen = draft.toDoList, !lists.contains(where: { $0.entityID == chosen }) {
                            Text(verbatim: chosen).tag(Optional(chosen))
                        }
                    }
                }
            }
        } else {
            SettingsNote(text: Text("To-do lists come from Home Assistant. Sign in to choose one."))
        }
    }

    private func listTitle(in lists: [HAToDoList]) -> String {
        guard let chosen = draft.toDoList else { return String(localized: "None", bundle: .app, locale: .app) }
        return lists.first { $0.entityID == chosen }?.name ?? chosen
    }
}
