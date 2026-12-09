import HestiaKit
import SwiftUI

/// Settings › Home Assistant › Buttons: the chosen entities in order, with
/// reorder and remove, and a way to add more.
struct HAButtonsSettings: View {
    @ObservedObject var buttons: HAButtonsModel
    var onActivity: () -> Void = {}

    var body: some View {
        List {
            Section {
                if buttons.chosen.ids.isEmpty {
                    Text("No buttons yet.").foregroundColor(.secondary)
                }
                ForEach(buttons.chosen.ids, id: \.self) { id in
                    EntityRow(entity: entity(id), id: id)
                }
                .onDelete { buttons.remove(at: $0) }
                .onMove { buttons.move(from: $0, to: $1) }
            } header: {
                Text("On the Home Assistant screen")
            } footer: {
                Text("Up to \(HAButtonList.limit). Lights, switches, fans and toggles switch on and off; scenes and scripts run; covers open and close. Other entities show their state.")
            }
            Section {
                NavigationLink {
                    HAEntityPicker(buttons: buttons, onActivity: onActivity)
                } label: {
                    Label("Add Buttons", systemImage: "plus")
                }
                .disabled(buttons.chosen.isFull)
            }
        }
        .navigationTitle("Buttons")
        .toolbar { EditButton() }
        .task { await loadIfNeeded() }
    }

    private func entity(_ id: String) -> HAEntityState? {
        guard case .loaded(let all) = buttons.catalog else { return nil }
        return all.first { $0.entityID == id }
    }

    private func loadIfNeeded() async {
        if case .loaded = buttons.catalog { return }
        await buttons.loadCatalog()
    }
}

/// Every entity Home Assistant has, searchable by name; a tap adds or removes it.
struct HAEntityPicker: View {
    @ObservedObject var buttons: HAButtonsModel
    var onActivity: () -> Void = {}
    @State private var query = ""

    var body: some View {
        List {
            switch buttons.catalog {
            case .idle, .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Asking Home Assistant…").foregroundColor(.secondary)
                }
            case .failed:
                Text("Couldn't get the list from Home Assistant.").foregroundColor(.red)
                Button("Try Again") { Task { await buttons.loadCatalog() } }
            case .loaded(let all):
                let found = HAButtonList.search(all, for: query)
                Section {
                    if found.isEmpty {
                        Text("Nothing matches.").foregroundColor(.secondary)
                    }
                    ForEach(found) { entity in
                        let chosen = buttons.chosen.ids.contains(entity.entityID)
                        Button {
                            onActivity()
                            buttons.toggle(entity.entityID)
                        } label: {
                            HStack {
                                EntityRow(entity: entity, id: entity.entityID)
                                Spacer()
                                Image(systemName: chosen ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundColor(chosen ? .accentColor : .secondary)
                                    .font(.title3)
                            }
                        }
                        .disabled(!chosen && buttons.chosen.isFull)
                    }
                } footer: {
                    Text("\(buttons.chosen.ids.count) of \(HAButtonList.limit) chosen.")
                }
            }
        }
        .searchable(text: $query, prompt: "Search by name")
        .onChange(of: query) { _ in onActivity() }
        .navigationTitle("Add Buttons")
        .task {
            if case .loaded = buttons.catalog { return }
            await buttons.loadCatalog()
        }
    }
}

private struct EntityRow: View {
    let entity: HAEntityState?
    let id: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: entity?.symbol ?? "questionmark.square.dashed")
                .frame(width: 28)
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entity?.name ?? id).foregroundColor(.primary)
                Text(id).font(.footnote).foregroundColor(.secondary)
            }
        }
    }
}
