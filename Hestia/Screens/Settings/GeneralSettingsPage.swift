import HestiaKit
import SwiftUI

/// Settings › General: the language (#85) and the PIN. The supervised wall
/// iPad runs only Hestia, so there is no other place to change the language.
struct GeneralSettingsPage: View {
    @ObservedObject private var language: LanguageModel

    init(context: SettingsContext) {
        language = context.language
    }

    var body: some View {
        Form {
            Picker("Language", selection: Binding { language.language } set: { language.choose($0) }) {
                Text("System").tag(AppLanguage.system)
                // A language is named in itself, to be found by its reader.
                Text(verbatim: "English").tag(AppLanguage.english)
                Text(verbatim: "Русский").tag(AppLanguage.russian)
            }
            NavigationLink("Change PIN", value: SettingsRoute.pin)
        }
    }
}
