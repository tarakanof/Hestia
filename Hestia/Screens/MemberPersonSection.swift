import HestiaKit
import SwiftUI

/// Settings › Family › a member: which Home Assistant person is theirs, for
/// Home's People column (#51). The list is HA's `person` entities; the choice
/// can be none.
struct MemberPersonSection: View {
    @Binding var person: String?
    @ObservedObject var people: PeopleModel
    let signedIn: Bool

    var body: some View {
        SettingsSection(
            title: "Home Assistant Person",
            footer: Text("Shown in the People column on Home: at home, away, or the zone they are in.")
        ) {
            picker
        }
        .task { if signedIn { await people.loadCatalog() } }
    }

    @ViewBuilder private var picker: some View {
        if signedIn {
            switch people.catalog {
            case .idle, .loading:
                SettingsWait()
            case .failed:
                SettingsNote(text: Text("Couldn't get the people from Home Assistant."), isProblem: true)
                if let person { SettingsNote(text: Text(verbatim: person)) }
            case .loaded(let persons):
                SettingsMenu(label: "Person", value: title(in: persons)) {
                    Picker("Person", selection: $person) {
                        Text("None").tag(String?.none)
                        ForEach(persons) { entity in
                            Text(verbatim: entity.name).tag(Optional(entity.entityID))
                        }
                        // A person HA no longer has stays chosen until changed.
                        if let person, !persons.contains(where: { $0.entityID == person }) {
                            Text(verbatim: person).tag(Optional(person))
                        }
                    }
                }
            }
        } else {
            SettingsNote(text: Text("People come from Home Assistant. Sign in to choose one."))
        }
    }

    private func title(in persons: [HAEntityState]) -> String {
        guard let person else { return String(localized: "None", bundle: .app, locale: .app) }
        return persons.first { $0.entityID == person }?.name ?? person
    }
}
