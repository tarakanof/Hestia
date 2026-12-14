import HestiaKit
import SwiftUI

/// Settings › Family: the row that opens the family's page.
struct FamilySection: View {
    @ObservedObject var panel: PanelSettingsModel
    let calendarSources: CalendarSources?
    @ObservedObject var toDo: ToDoModel
    let signedIn: Bool
    var onActivity: () -> Void = {}

    var body: some View {
        Section {
            NavigationLink {
                FamilySettings(
                    panel: panel, calendarSources: calendarSources, toDo: toDo, signedIn: signedIn,
                    onActivity: onActivity
                )
            } label: {
                LabeledContent("Family", value: "\(panel.settings.family.members.count)")
            }
        } footer: {
            Text("Family members get a chip on the Calendar screen: a tap shows only their calendars, touch and hold opens their page.")
        }
    }
}

/// The members, in chip order, and the calendars everyone shares.
struct FamilySettings: View {
    @ObservedObject var panel: PanelSettingsModel
    let calendarSources: CalendarSources?
    @ObservedObject var toDo: ToDoModel
    let signedIn: Bool
    var onActivity: () -> Void = {}
    @State private var calendars: [CalendarChoice]?
    @State private var newMember = Self.blank(in: Family())

    private var family: Family { panel.settings.family }

    var body: some View {
        List {
            Section {
                ForEach(family.members) { member in
                    NavigationLink {
                        editor(for: member, isNew: false)
                    } label: {
                        HStack(spacing: 12) {
                            MemberPicture(member: member, size: 32)
                            Text(member.name)
                            if member.layout == .bigAndSimple {
                                Spacer()
                                Text("Big & simple").foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .onMove { from, to in
                    update { $0.members.move(fromOffsets: from, toOffset: to) }
                }
                .onDelete { offsets in
                    update { $0.members.remove(atOffsets: offsets) }
                }
                if family.members.count < Family.maxMembers {
                    NavigationLink {
                        editor(for: newMember, isNew: true)
                    } label: {
                        Label("Add Member", systemImage: "plus")
                    }
                }
            } header: {
                Text("Members")
            } footer: {
                Text("Up to \(Family.maxMembers) members. Drag to change the order of the chips.")
            }
            Section {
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
            } header: {
                Text("Shared Calendars")
            } footer: {
                Text("Calendars the whole family shares. They stay on the Calendar, faded, while a member's chip is on.")
            }
        }
        .navigationTitle("Family")
        .toolbar { EditButton() }
        .task { calendars = await calendarSources?.choices() }
        // Fresh each visit and after each add, so it suggests a colour nobody has.
        .onAppear { newMember = Self.blank(in: family) }
        .onChange(of: family.members.count) { _ in newMember = Self.blank(in: family) }
    }

    @ViewBuilder
    private func calendarToggles(_ binding: @escaping (String) -> Binding<Bool>) -> some View {
        if let calendars {
            if calendars.isEmpty {
                Text("No calendars to choose from.").foregroundColor(.secondary)
            }
            ForEach(calendars) { choice in
                Toggle(choice.name, isOn: binding(choice.id))
            }
        } else if calendarSources == nil {
            Text("No calendars to choose from.").foregroundColor(.secondary)
        } else {
            ProgressView()
        }
    }

    private func editor(for member: FamilyMember, isNew: Bool) -> some View {
        MemberEditor(
            member: member, isNew: isNew, calendars: calendars, toDo: toDo, signedIn: signedIn,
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

/// One member: name, picture, colour, calendars, to-do list and page layout.
/// Nothing is kept until Save.
struct MemberEditor: View {
    let isNew: Bool
    let calendars: [CalendarChoice]?
    @ObservedObject var toDo: ToDoModel
    let signedIn: Bool
    var onActivity: () -> Void = {}
    let save: (FamilyMember) -> Void
    let remove: (() -> Void)?
    @State private var draft: FamilyMember
    @State private var emoji: String
    @State private var confirmsRemove = false
    @Environment(\.dismiss) private var dismiss

    init(
        member: FamilyMember, isNew: Bool, calendars: [CalendarChoice]?, toDo: ToDoModel, signedIn: Bool,
        onActivity: @escaping () -> Void, save: @escaping (FamilyMember) -> Void, remove: (() -> Void)?
    ) {
        self.isNew = isNew
        self.calendars = calendars
        self.toDo = toDo
        self.signedIn = signedIn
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
        Form {
            Section {
                HStack(spacing: 14) {
                    MemberPicture(member: draft, size: 44)
                    TextField("Name", text: $draft.name)
                        .font(.title3)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onChange(of: draft.name) { _ in onActivity() }
                }
            }
            Section {
                TextField("Emoji", text: $emoji, prompt: Text("Type an emoji"))
                    .onChange(of: emoji) { text in
                        onActivity()
                        if let first = text.first {
                            draft.picture = .emoji(String(first))
                        } else if case .emoji = draft.picture {
                            draft.picture = .default
                        }
                    }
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
            } header: {
                Text("Picture")
            }
            Section {
                HStack(spacing: 6) {
                    ForEach(CalendarPalette.swatches.indices, id: \.self) { index in
                        let swatch = CalendarPalette.swatches[index]
                        Button {
                            draft.color = index
                        } label: {
                            Circle()
                                .fill(swatch.color.color)
                                .frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Color.primary, lineWidth: index == draft.color ? 3 : 0).padding(-4))
                                .padding(5)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(swatch.localizedName))
                        .accessibilityAddTraits(index == draft.color ? .isSelected : [])
                    }
                }
            } header: {
                Text("Colour")
            } footer: {
                Text("Their calendars take this colour.")
            }
            Section {
                if let calendars {
                    if calendars.isEmpty {
                        Text("No calendars to choose from.").foregroundColor(.secondary)
                    }
                    ForEach(calendars) { choice in
                        Toggle(choice.name, isOn: Binding(
                            get: { draft.calendars.contains(choice.id) },
                            set: { on in
                                draft.calendars.removeAll { $0 == choice.id }
                                if on { draft.calendars.append(choice.id) }
                            }
                        ))
                    }
                } else {
                    Text("The calendars can't be read right now.").foregroundColor(.secondary)
                }
            } header: {
                Text("Their Calendars")
            }
            Section {
                toDoPicker
            } header: {
                Text("To-do List")
            } footer: {
                Text("Shown on their page; anyone at the panel can tick items done. Use a Local To-do list, which reaches the panel at once.")
            }
            Section {
                Picker("Page", selection: $draft.layout) {
                    Text("Standard").tag(FamilyMember.Layout.standard)
                    Text("Big & simple").tag(FamilyMember.Layout.bigAndSimple)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Their Page")
            } footer: {
                Text("Big & simple is for a child: larger type, today first, fewer details.")
            }
            if let remove {
                Section {
                    Button("Remove Member", role: .destructive) { confirmsRemove = true }
                }
                .confirmationDialog("Remove \(trimmedName)?", isPresented: $confirmsRemove, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) {
                        remove()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(isNew ? Text("New Member") : Text(trimmedName))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save(draft)
                    dismiss()
                }
                .disabled(trimmedName.isEmpty)
            }
        }
        .task { if signedIn { await toDo.loadCatalog() } }
    }

    @ViewBuilder private var toDoPicker: some View {
        if signedIn {
            switch toDo.catalog {
            case .idle, .loading:
                ProgressView()
            case .failed:
                Text("Couldn't get the lists from Home Assistant.").foregroundColor(.red)
                if let list = draft.toDoList { Text(verbatim: list).foregroundColor(.secondary) }
            case .loaded(let lists):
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
        } else {
            Text("To-do lists come from Home Assistant. Sign in to choose one.").foregroundColor(.secondary)
        }
    }
}
