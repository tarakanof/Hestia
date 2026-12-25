import HestiaKit
import SwiftUI

/// Settings › Family: the members, in chip order, and their timetables.
struct FamilySettingsPage: View {
    @ObservedObject private var panel: PanelSettingsModel

    init(context: SettingsContext) {
        panel = context.panel
    }

    private var members: [FamilyMember] { panel.settings.family.members }

    var body: some View {
        SettingsForm(steps: 2) { step in
            Section {
                ForEach(members) { member in
                    NavigationLink(value: SettingsRoute.member(member.id)) {
                        HStack(spacing: 12) {
                            MemberPicture(member: member, size: 32)
                            Text(verbatim: member.name)
                        }
                    }
                }
                .onMove { panel.settings.family.members.move(fromOffsets: $0, toOffset: $1) }
                if members.count < Family.maxMembers {
                    NavigationLink("Add Member", value: SettingsRoute.member(nil))
                }
            } header: {
                Text("Members")
            } footer: {
                Text("Give each person their calendars in Calendar.")
            }
            if step > 1, !members.isEmpty {
                Section("School Timetables") {
                    ForEach(members) { member in
                        NavigationLink(value: SettingsRoute.timetable(member.id)) {
                            LabeledContent {
                                Text(panel.settings.family.activeTimetable(of: member.id) == nil ? "Off" : "On")
                            } label: {
                                Text(verbatim: member.name)
                            }
                        }
                    }
                }
            }
        }
        .reorderButton(shown: members.count > 1)
    }
}

/// One member: name, picture, colour, page layout and what is theirs in Home
/// Assistant. Their calendars are given in Calendar; the timetable has its own
/// page, which opens from here too.
struct MemberEditor: View {
    private let panel: PanelSettingsModel
    @ObservedObject private var toDo: ToDoModel
    @ObservedObject private var people: PeopleModel
    @ObservedObject private var homeAssistant: HomeAssistantModel
    private let isNew: Bool
    /// State too: a new member's ID must outlive this value, which is made
    /// again on every redraw.
    @State private var original: FamilyMember
    @State private var draft: FamilyMember

    init(context: SettingsContext, id: UUID?) {
        panel = context.panel
        toDo = context.toDo
        people = context.people
        homeAssistant = context.homeAssistant
        let family = context.panel.settings.family
        let member = family.member(id) ?? Self.blank(in: family)
        isNew = id == nil
        _original = State(initialValue: member)
        _draft = State(initialValue: member)
    }

    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SettingsForm(steps: 5) { step in
            Section {
                HStack(spacing: 14) {
                    MemberPicture(member: draft, size: 44)
                    TextField("Name", text: $draft.name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .tappableField()
                }
                LabeledContent("Picture") {
                    TextField("Picture", text: emoji, prompt: Text("Type an emoji"))
                        .multilineTextAlignment(.trailing)
                        .tappableField()
                }
                if step > 1 {
                    ColorPickerRow(title: "Colour", selection: Binding { draft.color } set: { draft.color = $0 ?? 0 })
                }
            } footer: {
                Text("Their calendars take this colour.")
            }
            if step > 2 { page(lists: step > 3, person: step > 4) }
            if step > 4, !isNew {
                // People look for it here (ADR 0009). It has its own Save, and
                // this page's changes wait underneath.
                Section {
                    NavigationLink("School Timetable", value: SettingsRoute.timetable(original.id))
                }
                SettingsRemoveButton(title: "Remove Member", question: Text("Remove \(original.name)?")) {
                    change { $0.members.removeAll { $0.id == original.id } }
                }
            }
        }
        .settingsEditor(
            isNew ? Text("New Member") : Text(verbatim: original.name),
            isChanged: draft != original, canSave: !name.isEmpty
        ) {
            change { family in
                if let index = family.members.firstIndex(where: { $0.id == draft.id }) {
                    family.members[index] = draft
                } else {
                    family.members.append(draft)
                }
            }
            return true
        }
        .task {
            guard homeAssistant.isSignedIn else { return }
            async let lists: Void = toDo.loadCatalog()
            async let persons: Void = people.loadCatalog()
            _ = await (lists, persons)
        }
    }

    private func page(lists showsLists: Bool, person showsPerson: Bool) -> some View {
        Section {
            Picker("Their Page", selection: $draft.layout) {
                Text("Standard").tag(FamilyMember.Layout.standard)
                Text("Big & simple").tag(FamilyMember.Layout.bigAndSimple)
            }
            if homeAssistant.isSignedIn {
                if showsLists { EntityPicker(title: "To-do List", selection: $draft.toDoList, catalog: lists) }
                if showsPerson { EntityPicker(title: "Home Assistant Person", selection: $draft.person, catalog: persons) }
            }
        } footer: {
            if draft.choresNeedBigLayout {
                // A list on the standard page is a plain to-do list (#78).
                Text("Chores with the progress bar and the celebration show on Big & simple.")
            } else {
                Text("Big & simple is for a child: larger type, today first, fewer details.")
            }
        }
    }

    /// Emptied, it goes back to the symbol the member had, if any: Settings no
    /// longer offers symbols.
    private var emoji: Binding<String> {
        Binding {
            if case .emoji(let text) = draft.picture { text } else { "" }
        } set: { text in
            if let emoji = FamilyMember.Picture.typedEmoji(text) {
                draft.picture = .emoji(emoji)
            } else if case .symbol = original.picture {
                draft.picture = original.picture
            } else {
                draft.picture = .default
            }
        }
    }

    private var lists: SettingsCatalog {
        switch toDo.catalog {
        case .idle, .loading: .loading
        case .failed: .failed
        case .loaded(let lists): .loaded(lists.map { .init(id: $0.entityID, name: $0.name) })
        }
    }

    private var persons: SettingsCatalog {
        switch people.catalog {
        case .idle, .loading: .loading
        case .failed: .failed
        case .loaded(let persons): .loaded(persons.map { .init(id: $0.entityID, name: $0.name) })
        }
    }

    private func change(_ change: (inout Family) -> Void) {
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
