import XCTest
@testable import RestaurantesBrasilia

@MainActor
final class RestaurantLocationStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = UUID().uuidString
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testRestaurantWithExactCoordinateUsesCatalogWithoutSearching() async throws {
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return nil
        })
        let restaurant = try makeRestaurant(
            id: "exato",
            extraFields: #","lat":-15.7801,"lon":-47.9292,"geo_precision":"address""#
        )

        let location = await store.resolve(restaurant)

        XCTAssertEqual(location?.latitude, -15.7801)
        XCTAssertEqual(location?.longitude, -47.9292)
        XCTAssertNil(location?.name)
        XCTAssertEqual(calls, 0)
    }

    func testAddressRestaurantStillReturnsExactCoordinateFromCachedLocation() throws {
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return nil
        })
        let restaurant = try makeRestaurant(
            id: "endereco",
            extraFields: #","lat":-15.7801,"lon":-47.9292,"geo_precision":"address""#
        )

        let cached = store.cachedLocation(for: restaurant)

        XCTAssertEqual(cached?.latitude, -15.7801)
        XCTAssertEqual(cached?.longitude, -47.9292)
        XCTAssertNil(cached?.name)
        XCTAssertEqual(calls, 0)
    }

    func testBlockRestaurantUsesQuadraCoordinateWithoutSearching() async throws {
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return nil
        })
        let restaurant = try makeRestaurant(
            id: "quadra",
            extraFields: #","lat":-15.7801,"lon":-47.9292,"geo_precision":"block""#
        )

        let cached = store.cachedLocation(for: restaurant)
        let resolved = await store.resolve(restaurant)

        XCTAssertEqual(cached?.latitude, -15.7801)
        XCTAssertEqual(cached?.longitude, -47.9292)
        XCTAssertNil(cached?.name)
        XCTAssertEqual(resolved?.latitude, -15.7801)
        XCTAssertEqual(resolved?.longitude, -47.9292)
        XCTAssertEqual(calls, 0)
    }

    func testNeighborhoodRestaurantAsksSearcher() async throws {
        var calls = 0
        let expected = ResolvedLocation(latitude: -15.80, longitude: -47.90, name: "Casa Teste")
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return expected
        })
        let restaurant = try makeRestaurant(id: "bairro", extraFields: #","geo_precision":"neighborhood""#)

        let resolved = await store.resolve(restaurant)

        XCTAssertEqual(resolved, expected)
        XCTAssertEqual(calls, 1)
    }

    func testValidSearchResultIsPersistedAndReadByNewStoreWithoutSearching() async throws {
        var calls = 0
        let expected = ResolvedLocation(latitude: -15.80, longitude: -47.90, name: "Casa Teste")
        let restaurant = try makeRestaurant(id: "casa")
        let first = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return expected
        })

        let resolved = await first.resolve(restaurant)
        XCTAssertEqual(resolved, expected)
        XCTAssertEqual(calls, 1)

        let restored = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return nil
        })
        XCTAssertEqual(restored.cachedLocation(for: restaurant), expected)
        let again = await restored.resolve(restaurant)
        XCTAssertEqual(again, expected)
        XCTAssertEqual(calls, 1)
    }

    func testSearchResultOutsideFederalDistrictIsDiscardedAndNotStored() async throws {
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return ResolvedLocation(latitude: -23.5505, longitude: -46.6333, name: "São Paulo")
        })
        let restaurant = try makeRestaurant(id: "fora")

        let resolved = await store.resolve(restaurant)

        XCTAssertNil(resolved)
        XCTAssertNil(store.cachedLocation(for: restaurant))
        XCTAssertNil(defaults.data(forKey: RestaurantLocationStore.cacheKey))
        XCTAssertEqual(calls, 1)
    }

    func testFailedSearchIsNotStoredSoNextCallSearchesAgain() async throws {
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return nil
        })
        let restaurant = try makeRestaurant(id: "falha")

        let first = await store.resolve(restaurant)
        let second = await store.resolve(restaurant)

        XCTAssertNil(first)
        XCTAssertNil(second)
        XCTAssertEqual(calls, 2)
        XCTAssertNil(defaults.data(forKey: RestaurantLocationStore.cacheKey))
    }

    func testCorruptCacheIsIgnoredWithoutCrashing() async throws {
        defaults.set(Data("não é json".utf8), forKey: RestaurantLocationStore.cacheKey)
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return ResolvedLocation(latitude: -15.79, longitude: -47.89, name: nil)
        })
        let restaurant = try makeRestaurant(id: "corrompido")

        XCTAssertNil(store.cachedLocation(for: restaurant))
        let resolved = await store.resolve(restaurant)

        XCTAssertNotNil(resolved)
        XCTAssertEqual(calls, 1)
    }

    func testSimultaneousRequestsForSameRestaurantShareOneSearch() async throws {
        var calls = 0
        let expected = ResolvedLocation(latitude: -15.79, longitude: -47.89, name: "Casa Teste")
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            try? await Task.sleep(nanoseconds: 20_000_000)
            return expected
        })
        let restaurant = try makeRestaurant(id: "simultaneo")

        async let first = store.resolve(restaurant)
        async let second = store.resolve(restaurant)
        let firstResult = await first
        let secondResult = await second

        XCTAssertEqual(firstResult, expected)
        XCTAssertEqual(secondResult, expected)
        XCTAssertEqual(calls, 1)
    }

    func testLocatedRestaurantsKeepsInputOrderAndOnlyIncludesRestaurantsWithLocation() throws {
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in nil })
        let first = try makeRestaurant(
            id: "zeta",
            extraFields: #","lat":-15.7801,"lon":-47.9292,"geo_precision":"address""#
        )
        let missing = try makeRestaurant(id: "sem-localizacao")
        let last = try makeRestaurant(
            id: "alfa",
            extraFields: #","lat":-15.8001,"lon":-47.9502,"geo_precision":"address""#
        )

        let located = store.locatedRestaurants(in: [first, missing, last])

        XCTAssertEqual(located.map { $0.restaurant.id }, ["zeta", "alfa"])
        XCTAssertEqual(located.first?.location.latitude, -15.7801)
        XCTAssertEqual(located.last?.location.longitude, -47.9502)
    }

    func testResolveMissingRespectsLimitAndZeroLimitDoesNothing() async throws {
        var calls = 0
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in
            calls += 1
            return ResolvedLocation(latitude: -15.79, longitude: -47.89, name: nil)
        })
        let restaurants = try ["a", "b", "c"].map { try makeRestaurant(id: $0) }

        let zero = await store.resolveMissing(in: restaurants, limit: 0)
        XCTAssertEqual(zero, 0)
        XCTAssertEqual(calls, 0)

        let located = await store.resolveMissing(in: restaurants, limit: 2)

        XCTAssertEqual(located, 2)
        XCTAssertEqual(calls, 2)
    }

    func testResolveMissingDoesNotRetryRestaurantsThatAlreadyFailedThisSession() async throws {
        var calls: [String] = []
        let store = RestaurantLocationStore(defaults: defaults, searcher: { restaurant in
            calls.append(restaurant.id)
            return nil
        })
        let restaurants = try ["falha-1", "falha-2"].map { try makeRestaurant(id: $0) }

        let first = await store.resolveMissing(in: restaurants, limit: 10)
        let second = await store.resolveMissing(in: restaurants, limit: 10)

        XCTAssertEqual(first, 0)
        XCTAssertEqual(second, 0)
        XCTAssertEqual(calls, ["falha-1", "falha-2"])
    }

    func testRevisionIncrementsOnlyWhenNewLocationIsStored() async throws {
        let expected = ResolvedLocation(latitude: -15.80, longitude: -47.90, name: "Casa Teste")
        let store = RestaurantLocationStore(defaults: defaults, searcher: { _ in expected })
        let restaurant = try makeRestaurant(id: "revisao")
        XCTAssertEqual(store.revision, 0)

        _ = await store.resolve(restaurant)
        XCTAssertEqual(store.revision, 1)

        _ = await store.resolve(restaurant)
        XCTAssertEqual(store.revision, 1)
    }

    private func makeRestaurant(id: String, extraFields: String = "") throws -> Restaurant {
        let json = """
        {"id":"\(id)","name":"Casa Teste","address":"CLS 405","neighborhood":"Asa Sul","source":"test","last_verified":"2026-01-01","data_status":"verified"\(extraFields)}
        """
        return try JSONDecoder().decode(Restaurant.self, from: Data(json.utf8))
    }
}
