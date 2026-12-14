import HestiaKit
import SwiftUI

/// Settings › Home Assistant › Buttons: the chosen entities in order, with
/// reorder and remove, and a way to add more.
struct HAButtonsSettings: View {
    @ObservedObject var buttons: HAButtonsModel
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsPage(title: Text("Buttons")) {
            SettingsSection(
                title: "On the Home Assistant screen",
                footer: Text("Up to \(HAButtonList.limit). Lights, switches, fans and toggles switch on and off; scenes and scripts run; covers open and close. Other entities show their state.")
            ) {
                let ids = buttons.chosen.ids
                if ids.isEmpty {
                    SettingsNote(text: Text("No buttons yet."))
                }
                ForEach(ids, id: \.self) { id in
                    let index = ids.firstIndex(of: id) ?? 0
                    HStack(spacing: 12) {
                        EntityRow(entity: entity(id), id: id)
                        Spacer(minLength: 8)
                        SettingsOrderButtons(index: index, count: ids.count) { from, to in
                            onActivity()
                            buttons.move(from: from, to: to)
                        }
                        SettingsIconButton(symbol: "xmark", label: "Remove") {
                            onActivity()
                            buttons.remove(at: [index])
                        }
                    }
                    .settingsRow()
                }
            }
            SettingsSection {
                SettingsLink {
                    HAEntityPicker(buttons: buttons, onActivity: onActivity)
                } label: {
                    Label("Add Buttons", systemImage: "plus")
                }
                .disabled(buttons.chosen.isFull)
                .opacity(buttons.chosen.isFull ? 0.35 : 1)
            }
        }
        // Fresh each time, so entities added in HA since can be picked.
        .task { await buttons.loadCatalog() }
    }

    private func entity(_ id: String) -> HAEntityState? {
        guard case .loaded(let all) = buttons.catalog else { return nil }
        return all.first { $0.entityID == id }
    }
}

/// Every entity Home Assistant has, searchable by name; a tap adds or removes it.
struct HAEntityPicker: View {
    @ObservedObject var buttons: HAButtonsModel
    var onActivity: () -> Void = {}
    @State private var query = ""

    var body: some View {
        SettingsPage(title: Text("Add Buttons")) {
            TextField("Search by name", text: $query)
                .autocorrectionDisabled()
                .frameField()
            switch buttons.catalog {
            case .idle, .loading:
                SettingsSection {
                    SettingsWait(text: "Asking Home Assistant…")
                }
            case .failed:
                SettingsSection {
                    SettingsNote(text: Text("Couldn't get the list from Home Assistant."), isProblem: true)
                    Button("Try Again") { Task { await buttons.loadCatalog() } }
                        .buttonStyle(FrameButtonStyle(kind: .outline))
                        .settingsRow()
                }
            case .loaded(let all):
                let found = HAButtonList.search(all, for: query)
                SettingsSection(
                    footer: Text("\(buttons.chosen.ids.count) of \(HAButtonList.limit) chosen."), lazy: true
                ) {
                    if found.isEmpty {
                        SettingsNote(text: Text("Nothing matches."))
                    }
                    ForEach(found) { entity in
                        row(entity)
                    }
                }
            }
        }
        .onChange(of: query) { _ in onActivity() }
        .refreshable { await buttons.loadCatalog() }
        .task {
            if case .loaded = buttons.catalog { return }
            await buttons.loadCatalog()
        }
    }

    private func row(_ entity: HAEntityState) -> some View {
        let chosen = buttons.chosen.ids.contains(entity.entityID)
        let blocked = !chosen && buttons.chosen.isFull
        return Button {
            onActivity()
            buttons.toggle(entity.entityID)
        } label: {
            HStack {
                EntityRow(entity: entity, id: entity.entityID)
                Spacer()
                Image(systemName: chosen ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 24, weight: .semibold))
            }
            .settingsRow(background: chosen ? Frame.lit : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(blocked)
        .opacity(blocked ? 0.35 : 1)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

private struct EntityRow: View {
    let entity: HAEntityState?
    let id: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: entity?.symbol ?? "questionmark.square.dashed")
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(entity?.name ?? id)
                Text(id).font(Frame.serif(14)).foregroundColor(Frame.ink.opacity(0.65))
            }
        }
    }
}
