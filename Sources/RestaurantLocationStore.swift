import Foundation
import CoreLocation
import MapKit
import Combine

struct ResolvedLocation: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let name: String?
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

@MainActor
final class RestaurantLocationStore: ObservableObject {
    typealias Searcher = (Restaurant) async -> ResolvedLocation?

    static let cacheKey = "br.com.restaurantes.bsb.resolved-locations.v1"

    private let defaults: UserDefaults
    private let searcher: Searcher
    private var locations: [String: ResolvedLocation]
    private var inFlightSearches: [String: Task<ResolvedLocation?, Never>] = [:]

    init(defaults: UserDefaults = .standard, searcher: Searcher? = nil) {
        self.defaults = defaults
        let defaultSearcher: Searcher = { restaurant in
            await RestaurantLocationStore.searchMapKit(for: restaurant)
        }
        self.searcher = searcher ?? defaultSearcher

        if let data = defaults.data(forKey: Self.cacheKey),
           let decoded = try? JSONDecoder().decode([String: ResolvedLocation].self, from: data) {
            locations = decoded
        } else {
            locations = [:]
        }
    }

    /// Coordenada exata do catálogo, se houver; senão o resultado já salvo em cache.
    func cachedLocation(for restaurant: Restaurant) -> ResolvedLocation? {
        if let exact = restaurant.exactCoordinate {
            return ResolvedLocation(latitude: exact.latitude, longitude: exact.longitude, name: nil)
        }
        return locations[restaurant.id]
    }

    func resolve(_ restaurant: Restaurant) async -> ResolvedLocation? {
        if let cached = cachedLocation(for: restaurant) {
            return cached
        }
        if let pending = inFlightSearches[restaurant.id] {
            return await pending.value
        }

        let id = restaurant.id
        let task = Task<ResolvedLocation?, Never> {
            let found = await self.searcher(restaurant)
            return self.finishSearch(found, for: id)
        }
        inFlightSearches[id] = task
        return await task.value
    }

    private func finishSearch(_ found: ResolvedLocation?, for id: String) -> ResolvedLocation? {
        inFlightSearches[id] = nil
        guard let found, Self.isInsideFederalDistrict(found) else { return nil }
        locations[id] = found
        saveLocations()
        return found
    }

    private func saveLocations() {
        guard let data = try? JSONEncoder().encode(locations) else { return }
        defaults.set(data, forKey: Self.cacheKey)
    }

    /// Resultados fora da caixa do DF são descartados e nunca vão para o cache.
    private static func isInsideFederalDistrict(_ location: ResolvedLocation) -> Bool {
        Restaurant.federalDistrictLatitudeRange.contains(location.latitude)
            && Restaurant.federalDistrictLongitudeRange.contains(location.longitude)
    }

    private static func searchMapKit(for restaurant: Restaurant) async -> ResolvedLocation? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = [restaurant.name, restaurant.address, "Brasília DF"]
            .compactMap { $0 }
            .joined(separator: ", ")
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: -15.7939, longitude: -47.8828),
            span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)
        )
        guard let response = try? await MKLocalSearch(request: request).start(),
              let item = response.mapItems.first else {
            return nil
        }
        let coordinate = item.placemark.coordinate
        return ResolvedLocation(latitude: coordinate.latitude, longitude: coordinate.longitude, name: item.name)
    }
}
