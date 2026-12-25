import Foundation
import Combine

final class FavoritesStore: ObservableObject {
    @Published private(set) var ids: Set<String>

    private let defaults: UserDefaults
    static let key = "br.com.restaurantes.bsb.favorites.v1"
    static let legacyKey = "favorite-restaurant-ids"
    static let corruptBackupsKey = "br.com.restaurantes.bsb.favorites.corrupt-backups.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = Self.loadIDs(from: defaults)
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        guard let data = Self.encode(ids) else { return }
        defaults.set(data, forKey: Self.key)
    }

    private static func loadIDs(from defaults: UserDefaults) -> Set<String> {
        if let stored = defaults.object(forKey: Self.key) {
            if let data = stored as? Data,
               let decoded = try? JSONDecoder().decode([String].self, from: data) {
                return Set(decoded)
            }
            preserveCorruptValue(stored, in: defaults)
            return []
        }

        // Migração única da chave legada. A chave legada é mantida intacta por segurança.
        guard let legacyIDs = defaults.stringArray(forKey: Self.legacyKey) else { return [] }
        let migrated = Set(legacyIDs)
        if let data = encode(migrated) {
            defaults.set(data, forKey: Self.key)
        }
        return migrated
    }

    private static func encode(_ ids: Set<String>) -> Data? {
        try? JSONEncoder().encode(ids.sorted())
    }

    private static func preserveCorruptValue(_ value: Any, in defaults: UserDefaults) {
        let bytes: Data
        if let data = value as? Data {
            bytes = data
        } else if let plistData = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) {
            bytes = plistData
        } else {
            return
        }

        var backups = defaults.array(forKey: Self.corruptBackupsKey) as? [Data] ?? []
        if !backups.contains(bytes) {
            backups.append(bytes)
            defaults.set(backups, forKey: Self.corruptBackupsKey)
        }
    }
}
