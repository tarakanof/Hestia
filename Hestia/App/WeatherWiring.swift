import Foundation
import HestiaKit

extension WeatherModel {
    /// The app's weather: Home Assistant's weather entity over the signed-in
    /// session, and Apple Weather for a city typed in Settings or Home
    /// Assistant's home location. Never the iPad's location.
    static func live(session: HASession) -> WeatherModel {
        if DebugOptions.current.sampleWeather { return .preview }
        return WeatherModel(
            makeSource: { provider, settings in
                switch provider {
                case .homeAssistant:
                    return HAWeatherSource(session: session, entity: settings.entity)
                case .apple, .sample:
                    let city = settings.city
                    return AppleWeather(location: {
                        if let city { return city.location }
                        guard await session.server != nil else { throw WeatherError.noLocation }
                        return try await HAWeatherSource(session: session, entity: nil).homeLocation()
                    })
                }
            },
            isSignedIn: { await session.server != nil },
            settingsStore: DefaultsWeatherSettings(),
            cache: JSONFile<WeatherReport>(name: "weather.json"),
            makeWarnings: WarningsModel.live
        )
    }
}
