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
        Section {
            Picker("Source", selection: choice) {
                Text("Automatic").tag(WeatherSourceChoice.automatic)
                Text("Apple Weather").tag(WeatherSourceChoice.apple)
                Text("Home Assistant").tag(WeatherSourceChoice.homeAssistant)
            }
            status
            if session != nil, weather.settings.choice != .apple, !entities.isEmpty {
                Picker("Weather entity", selection: entity) {
                    Text("First found").tag(String?.none)
                    ForEach(entities) { entity in
                        Text(entity.name.map { "\($0) (\(entity.id))" } ?? entity.id).tag(String?.some(entity.id))
                    }
                }
            }
            if weather.settings.choice != .homeAssistant {
                city
            }
        } header: {
            Text("Weather")
        } footer: {
            Text(footer)
        }
        .task(id: session == nil) { await loadEntities() }
    }

    @ViewBuilder private var status: some View {
        let now = Date()
        if let report = weather.shown(at: now) {
            LabeledContent("Showing", value: [report.provider.title, ageText(weather.age(at: now))]
                .compactMap { $0 }.joined(separator: " · "))
        } else if weather.isLoading {
            HStack(spacing: 12) {
                ProgressView()
                Text("Fetching the weather…").foregroundColor(.secondary)
            }
        }
        ForEach(weather.problemLines, id: \.self) { line in
            Text(line).foregroundColor(.red)
        }
    }

    @ViewBuilder private var city: some View {
        if let chosen = weather.settings.city {
            LabeledContent("City", value: chosen.name)
            Button(session == nil ? "Remove City" : "Use Home Assistant's Location", role: .destructive) {
                onActivity()
                Task { await weather.update { $0.city = nil } }
            }
        } else {
            if session != nil {
                LabeledContent("Location", value: String(localized: "Home Assistant's home"))
            }
            HStack {
                TextField("City", text: $cityText, prompt: Text("City, like Belgrade"))
                    .textContentType(.addressCity)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(findCity)
                    .onChange(of: cityText) { _ in onActivity() }
                if finding {
                    ProgressView()
                } else {
                    Button("Find", action: findCity)
                        .disabled(cityText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let cityProblem {
                Text(cityProblem).foregroundColor(.red)
            }
        }
    }

    private var footer: String {
        String(localized: "Automatic uses Home Assistant's weather when Hestia is signed in, otherwise Apple Weather. Apple Weather needs to know where the panel is: Home Assistant's home location, or a city typed here. Hestia never asks for the iPad's location.")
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
                cityProblem = String(localized: "Couldn't find that city. Check the spelling, or add the country.")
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
        case .fresh: String(localized: "up to date")
        case .minutes(let n): String(localized: "updated \(n) min ago")
        case .hours(let n): String(localized: "updated \(n) h ago")
        case .days(let n): String(localized: "updated \(n) d ago")
        case nil: nil
        }
    }
}
