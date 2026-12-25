import HestiaKit
import SwiftUI

/// Settings › Weather: the form of its screen, where it comes from, the Home Assistant entity, and the
/// city Apple Weather looks at.
struct WeatherSettingsPage: View {
    @ObservedObject private var weather: WeatherModel
    @ObservedObject private var homeAssistant: HomeAssistantModel
    @State private var cityText = ""
    @State private var finding = false
    @State private var cityProblem: String?
    @State private var entities: [HAWeatherEntity] = []

    init(context: SettingsContext) {
        weather = context.weather
        homeAssistant = context.homeAssistant
    }

    var body: some View {
        SettingsForm(steps: 4) { step in
            Section {
                Picker("Weather screen", selection: Binding { weather.settings.screen } set: { weather.show(as: $0) }) {
                    ForEach(WeatherScreenStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("What opens when you tap the weather on Home.")
            }
            Section {
                Picker("Effects", selection: Binding { weather.settings.effects } set: { weather.show(effects: $0) }) {
                    ForEach(WeatherEffects.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Calm leaves out leaves, petals, trees, smoke, lying snow and lightning. Still is a picture that doesn't move.")
            }
            if step > 1 {
                Section {
                    Picker("Source", selection: choice) {
                        Text("Automatic").tag(WeatherSourceChoice.automatic)
                        Text("Apple Weather").tag(WeatherSourceChoice.apple)
                        Text("Home Assistant").tag(WeatherSourceChoice.homeAssistant)
                    }
                    if weather.settings.choice != .apple, !entities.isEmpty {
                        EntityPicker(
                            title: "Weather entity", none: "First found", selection: entity,
                            catalog: .loaded(entities.map { .init(id: $0.id, name: $0.name ?? $0.id) })
                        )
                    }
                    status
                } footer: {
                    Text("Automatic uses Home Assistant's weather when Hestia is signed in, otherwise Apple Weather.")
                }
            }
            if step > 2 { WarningSettingsSection(weather: weather) }
            if step > 3, weather.settings.choice != .homeAssistant {
                Section {
                    city
                } header: {
                    Text("Location")
                } footer: {
                    Text("Where Apple Weather looks: Home Assistant's home location, or a city typed here. Hestia never asks for the iPad's location.")
                }
            }
        }
        .task(id: homeAssistant.isSignedIn) { await loadEntities() }
    }

    @ViewBuilder private var status: some View {
        let now = Date()
        if let report = weather.shown(at: now) {
            LabeledContent("Showing", value: [report.provider.title, ageText(weather.age(at: now))]
                .compactMap { $0 }.joined(separator: " · "))
            WeatherAttributionView(report: report)
        } else if weather.isLoading {
            LabeledContent("Fetching the weather…") { ProgressView() }
        }
        ForEach(weather.problemLines, id: \.self) { SettingsProblem($0) }
    }

    @ViewBuilder private var city: some View {
        if let chosen = weather.settings.city {
            LabeledContent("City", value: chosen.name)
            Button(homeAssistant.isSignedIn ? "Use Home Assistant's Location" : "Remove City", role: .destructive) {
                Task { await weather.update { $0.city = nil } }
            }
        } else {
            if homeAssistant.isSignedIn {
                LabeledContent("Location", value: String(localized: "Home Assistant's home", bundle: .app, locale: .app))
            }
            HStack(spacing: 12) {
                TextField("City", text: $cityText, prompt: Text("City, like Belgrade"))
                    .textContentType(.addressCity)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(findCity)
                    .tappableField()
                if finding {
                    ProgressView()
                } else {
                    Button("Find", action: findCity)
                        // Otherwise a tap anywhere in the row is the button's.
                        .buttonStyle(.borderless)
                        .disabled(cityText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let cityProblem { SettingsProblem(cityProblem) }
        }
    }

    private var choice: Binding<WeatherSourceChoice> {
        Binding { weather.settings.choice } set: { new in
            Task { await weather.update { $0.choice = new } }
        }
    }

    private var entity: Binding<String?> {
        Binding { weather.settings.entity } set: { new in
            Task { await weather.update { $0.entity = new } }
        }
    }

    private func findCity() {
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
        guard homeAssistant.isSignedIn else {
            entities = []
            return
        }
        entities = (try? await HAWeatherSource(session: homeAssistant.session, entity: nil).entities()) ?? []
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

/// Official warnings (#155): which, for where, and who said them when.
private struct WarningSettingsSection: View {
    @ObservedObject var weather: WeatherModel
    @ObservedObject private var warnings: WarningsModel

    init(weather: WeatherModel) {
        self.weather = weather
        warnings = weather.warnings
    }

    var body: some View {
        let settings = weather.settings
        Section {
            Picker("Warnings", selection: Binding { settings.warnings } set: { new in
                Task { await weather.warn(new, area: weather.settings.area) }
            }) {
                ForEach(WarningChoice.allCases, id: \.self) { Text(verbatim: WarningText.choice($0)).tag($0) }
            }
            if settings.warnings != .off {
                Picker("Area", selection: Binding { settings.area } set: { new in
                    Task { await weather.warn(weather.settings.warnings, area: new) }
                }) {
                    Text("Not chosen").tag(WarningArea?.none)
                    ForEach(WarningArea.allCases, id: \.self) { Text(verbatim: WarningText.area($0)).tag(Optional($0)) }
                }
                if settings.area != nil {
                    LabeledContent("Issued by", value: String(localized: "RHMZ Serbia, through MeteoAlarm", bundle: .app, locale: .app))
                    if let readAt = warnings.readAt {
                        LabeledContent("Last read", value: "\(readAt.formatted(.appDateTime.day().month(.wide))), \(hourText(readAt))")
                    } else if warnings.isLoading {
                        LabeledContent("Reading the warnings…") { ProgressView() }
                    }
                    if let problem = warnings.problem { SettingsProblem(problem.message) }
                }
            }
        } footer: {
            if settings.warnings != .off, settings.area == nil {
                Text("Choose your area in Serbia: until then no warnings are read.")
            } else {
                Text("Official warnings of Serbia's weather service.")
            }
        }
    }
}
