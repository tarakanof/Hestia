import HestiaKit
import SwiftUI

/// Home Assistant › Choose Buttons: every entity Home Assistant has, searchable
/// by name; a tap adds or removes it.
struct HAButtonPicker: View {
    @ObservedObject var buttons: HAButtonsModel
    @State private var query = ""
    private static let rowsAStep = 3
    private static let screenful = 12

    var body: some View {
        // A screenful a few rows at a time; the rest the list makes as they
        // are scrolled to. Counted from when the list is there: Home Assistant
        // may take longer than the steps.
        SettingsForm(steps: Self.screenful / Self.rowsAStep + 2, rebuilding: hasList) { step in
            Section {
                TextField("Search by name", text: $query).autocorrectionDisabled().tappableField()
            }
            switch buttons.catalog {
            case .idle, .loading:
                ProgressView()
            case .failed:
                SettingsProblem(String(localized: "Couldn't get the list from Home Assistant.", bundle: .app, locale: .app))
                Button("Try Again") { Task { await buttons.loadCatalog() } }
            case .loaded(let all):
                let found = HAButtonList.search(all, for: query)
                Section {
                    if found.isEmpty { Text("Nothing matches.").foregroundColor(.secondary) }
                    let built = (step - 1) * Self.rowsAStep
                    ForEach(built > Self.screenful ? found[...] : found.prefix(built)) { row($0) }
                } header: {
                    Text("\(buttons.chosen.ids.count) of \(HAButtonList.limit) chosen.")
                }
            }
        }
        .navigationTitle(Text("Choose Buttons"))
        // Fresh each time, so entities added in HA since can be picked.
        .task { await buttons.loadCatalog() }
    }

    private var hasList: Bool {
        if case .loaded = buttons.catalog { return true } else { return false }
    }

    private func row(_ entity: HAEntityState) -> some View {
        let chosen = buttons.chosen.ids.contains(entity.entityID)
        return Button { buttons.toggle(entity.entityID) } label: {
            HStack {
                EntityLabel(entity: entity, id: entity.entityID)
                Spacer()
                if chosen { Image(systemName: "checkmark").foregroundColor(.accentColor) }
            }
            .contentShape(Rectangle())
        }
        .foregroundColor(.primary)
        .disabled(!chosen && buttons.chosen.isFull)
    }
}

/// An entity's symbol, name and ID; only the ID when Home Assistant has no
/// such entity.
struct EntityLabel: View {
    let entity: HAEntityState?
    let id: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: entity?.symbol ?? "questionmark.square.dashed").frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entity?.name ?? id)
                Text(verbatim: id).font(.footnote).foregroundColor(.secondary)
            }
        }
    }
}
