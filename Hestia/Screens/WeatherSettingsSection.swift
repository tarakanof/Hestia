import HestiaKit
import SwiftUI

/// Settings › Weather: where the weather comes from, the Home Assistant
/// entity, and the city Apple Weather looks at.
struct WeatherSettingsSection: View {
    @ObservedObject var weather: WeatherModel
    /// Signed in to Home Assistant: lists its weather entities.
    let session: HASession?
    var onActivity: () -> Void = {}
    @State private var cityText = ""
    @State private var finding = false
    @State private var cityProblem: String?
    @State private var entities: [HAWeatherEntity] = []

    var body: some View {
        SettingsSection(title: "Weather", footer: Text(footer)) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Source")
                SettingsSegments(selection: choice, options: [
                    (.automatic, "Automatic"), (.apple, "Apple Weather"), (.homeAssistant, "Home Assistant"),
                ])
            }
            .settingsRow()
            status
            if session != nil, weather.settings.choice != .apple, !entities.isEmpty {
                SettingsMenu(label: "Weather entity", value: entityTitle) {
                    Picker("Weather entity", selection: entity) {
                        Text("First found").tag(String?.none)
                        ForEach(entities) { entity in
                            Text(title(of: entity)).tag(String?.some(entity.id))
                        }
                    }
                }
            }
            if weather.settings.choice != .homeAssistant {
                city
            }
        }
        .task(id: session == nil) { await loadEntities() }
    }

    private func title(of entity: HAWeatherEntity) -> String {
        entity.name.map { "\($0) (\(entity.id))" } ?? entity.id
    }

    private var entityTitle: String {
        guard let chosen = weather.settings.entity else { return String(localized: "First found", bundle: .app, locale: .app) }
        return entities.first { $0.id == chosen }.map(title(of:)) ?? chosen
    }

    @ViewBuilder private var status: some View {
        let now = Date()
        if let report = weather.shown(at: now) {
            SettingsValueRow(label: "Showing", value: [report.provider.title, ageText(weather.age(at: now))]
                .compactMap { $0 }.joined(separator: " · "))
        } else if weather.isLoading {
            SettingsWait(text: "Fetching the weather…")
        }
        ForEach(weather.problemLines, id: \.self) { line in
            SettingsNote(text: Text(line), isProblem: true)
        }
    }

    @ViewBuilder private var city: some View {
        if let chosen = weather.settings.city {
            SettingsValueRow(label: "City", value: chosen.name)
            Button(session == nil ? "Remove City" : "Use Home Assistant's Location") {
                onActivity()
                Task { await weather.update { $0.city = nil } }
            }
            .buttonStyle(FrameButtonStyle(kind: .destructive))
            .settingsRow()
        } else {
            if session != nil {
                SettingsValueRow(label: "Location", value: String(localized: "Home Assistant's home", bundle: .app, locale: .app))
            }
            HStack(spacing: 12) {
                TextField("City", text: $cityText, prompt: Text("City, like Belgrade"))
                    .textContentType(.addressCity)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(findCity)
                    .onChange(of: cityText) { _ in onActivity() }
                    .frameField()
                if finding {
                    ProgressView()
                } else {
                    Button("Find", action: findCity)
                        .buttonStyle(FrameButtonStyle())
                        .disabled(cityText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .settingsRow()
            if let cityProblem {
                SettingsNote(text: Text(cityProblem), isProblem: true)
            }
        }
    }

    private var footer: String {
        String(localized: "Automatic uses Home Assistant's weather when Hestia is signed in, otherwise Apple Weather. Apple Weather needs to know where the panel is: Home Assistant's home location, or a city typed here. Hestia never asks for the iPad's location.", bundle: .app, locale: .app)
    }

    private var choice: Binding<WeatherSourceChoice> {
        Binding(
            get: { weather.settings.choice },
            set: { new in
                onActivity()
                Task { await weather.update { $0.choice = new } }
            }
        )
    }

    private var entity: Binding<String?> {
        Binding(
            get: { weather.settings.entity },
            set: { new in
                onActivity()
                Task { await weather.update { $0.entity = new } }
            }
        )
    }

    private func findCity() {
        onActivity()
        let text = cityText
        guard !finding, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        finding = true
        cityProblem = nil
        Task {
            let found = await CityFinder.find(text)
            finding = false
            if let found {
                cityText = ""
                Log.weather.notice("city set")
                await weather.update { $0.city = found }
            } else {
                cityProblem = String(localized: "Couldn't find that city. Check the spelling, or add the country.", bundle: .app, locale: .app)
                Log.weather.notice("city not found")
            }
        }
    }

    private func loadEntities() async {
        guard let session else {
            entities = []
            return
        }
        entities = (try? await HAWeatherSource(session: session, entity: nil).entities()) ?? []
    }

    private func ageText(_ age: WeatherRefresh.Age?) -> String? {
        switch age {
        case .fresh: String(localized: "up to date", bundle: .app, locale: .app)
        case .minutes(let n): String(localized: "updated \(n) min ago", bundle: .app, locale: .app)
        case .hours(let n): String(localized: "updated \(n) h ago", bundle: .app, locale: .app)
        case .days(let n): String(localized: "updated \(n) d ago", bundle: .app, locale: .app)
        case nil: nil
        }
    }
}
