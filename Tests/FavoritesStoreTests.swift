import XCTest
@testable import RestaurantesBrasilia

final class FavoritesStoreTests: XCTestCase {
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

    func testToggleAddsRemovesAndPersistsAcrossInstances() throws {
        let store = FavoritesStore(defaults: defaults)

        store.toggle("restaurant-c")
        store.toggle("restaurant-a")
        store.toggle("restaurant-b")
        store.toggle("restaurant-b")

        XCTAssertTrue(store.contains("restaurant-a"))
        XCTAssertFalse(store.contains("restaurant-b"))

        let restored = FavoritesStore(defaults: defaults)
        XCTAssertEqual(restored.ids, ["restaurant-a", "restaurant-c"])

        let stored = try XCTUnwrap(defaults.data(forKey: FavoritesStore.key))
        let storedIDs = try JSONDecoder().decode([String].self, from: stored)
        XCTAssertEqual(storedIDs, ["restaurant-a", "restaurant-c"])
    }

    func testLegacyFavoritesAreMigratedToNewKey() throws {
        defaults.set(["restaurant-b", "restaurant-a"], forKey: FavoritesStore.legacyKey)

        let store = FavoritesStore(defaults: defaults)

        XCTAssertEqual(store.ids, ["restaurant-a", "restaurant-b"])
        XCTAssertEqual(FavoritesStore(defaults: defaults).ids, ["restaurant-a", "restaurant-b"])

        let stored = try XCTUnwrap(defaults.data(forKey: FavoritesStore.key))
        let storedIDs = try JSONDecoder().decode([String].self, from: stored)
        XCTAssertEqual(storedIDs, ["restaurant-a", "restaurant-b"])
    }

    func testLegacyKeyIsPreservedAfterMigrationAndToggle() {
        defaults.set(["restaurant-b", "restaurant-a"], forKey: FavoritesStore.legacyKey)

        let store = FavoritesStore(defaults: defaults)
        XCTAssertEqual(defaults.stringArray(forKey: FavoritesStore.legacyKey), ["restaurant-b", "restaurant-a"])

        store.toggle("restaurant-c")
        XCTAssertEqual(defaults.stringArray(forKey: FavoritesStore.legacyKey), ["restaurant-b", "restaurant-a"])
    }

    func testCorruptFavoritesAreBackedUpAndStoreStartsEmpty() {
        let corruptData = Data("not valid json".utf8)
        defaults.set(corruptData, forKey: FavoritesStore.key)

        let store = FavoritesStore(defaults: defaults)

        XCTAssertTrue(store.ids.isEmpty)
        XCTAssertEqual(defaults.data(forKey: FavoritesStore.key), corruptData)
        XCTAssertEqual(defaults.array(forKey: FavoritesStore.corruptBackupsKey) as? [Data], [corruptData])

        store.toggle("restaurant-a")
        XCTAssertNotEqual(defaults.data(forKey: FavoritesStore.key), corruptData)
        XCTAssertEqual(defaults.array(forKey: FavoritesStore.corruptBackupsKey) as? [Data], [corruptData])
    }

    func testRepeatedLoadOfSameCorruptDataDoesNotDuplicateBackup() {
        let corruptData = Data("{".utf8)
        defaults.set(corruptData, forKey: FavoritesStore.key)

        _ = FavoritesStore(defaults: defaults)
        let secondStore = FavoritesStore(defaults: defaults)

        XCTAssertTrue(secondStore.ids.isEmpty)
        XCTAssertEqual(defaults.array(forKey: FavoritesStore.corruptBackupsKey) as? [Data], [corruptData])
    }

    func testStartsEmptyWhenNoFavoritesExist() {
        let store = FavoritesStore(defaults: defaults)

        XCTAssertTrue(store.ids.isEmpty)
        XCTAssertFalse(store.contains("restaurant-a"))
        XCTAssertNil(defaults.data(forKey: FavoritesStore.key))
        XCTAssertNil(defaults.array(forKey: FavoritesStore.corruptBackupsKey))
    }

    func testCorruptFavoritesSetRecoveryFlag() {
        defaults.set(Data("not valid json".utf8), forKey: FavoritesStore.key)

        let store = FavoritesStore(defaults: defaults)

        XCTAssertTrue(store.recoveredFromCorruption)
    }

    func testDismissRecoveryNoticeClearsFlag() {
        defaults.set(Data("not valid json".utf8), forKey: FavoritesStore.key)
        let store = FavoritesStore(defaults: defaults)
        XCTAssertTrue(store.recoveredFromCorruption)

        store.dismissRecoveryNotice()

        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testRecoveryFlagStaysFalseForEmptyAndValidStorage() {
        XCTAssertFalse(FavoritesStore(defaults: defaults).recoveredFromCorruption)

        let store = FavoritesStore(defaults: defaults)
        store.toggle("restaurant-a")

        XCTAssertFalse(FavoritesStore(defaults: defaults).recoveredFromCorruption)
    }
}
