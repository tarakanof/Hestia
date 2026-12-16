import HestiaKit
import SwiftUI

/// Settings › Language (#85). The supervised wall iPad runs only Hestia, so
/// there is no other place to change it. It applies at once.
struct LanguageSection: View {
    @ObservedObject var language: LanguageModel

    var body: some View {
        SettingsSection(title: "Language") {
            SettingsSegments(
                selection: Binding(get: { language.language }, set: { language.choose($0) }),
                // A language is named in itself, to be found by its reader.
                options: [(.system, "System"), (.english, "English"), (.russian, "Русский")]
            )
            .settingsRow()
        }
    }
}
