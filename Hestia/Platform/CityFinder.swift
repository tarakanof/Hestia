import CoreLocation
import HestiaKit

/// Finds a typed city's coordinates with Apple's geocoder. Forward geocoding
/// needs no location permission; the iPad's own location is never read.
enum CityFinder {
    static func find(_ text: String) async -> WeatherCity? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let placemark = try? await CLGeocoder().geocodeAddressString(query, in: nil, preferredLocale: .app).first,
              let coordinate = placemark.location?.coordinate,
              let location = WeatherLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        else { return nil }
        let name = [placemark.locality ?? placemark.name, placemark.country]
            .compactMap { $0 }
            .joined(separator: ", ")
        return WeatherCity(name: name.isEmpty ? query : name, location: location)
    }
}
