import Foundation
import Combine

final class FavoritesStore: ObservableObject {
    @Published private(set) var ids: Set<String>
    /// `true` quando, no init, o valor salvo estava corrompido e foi copiado em `corruptBackupsKey`.
    @Published private(set) var recoveredFromCorruption: Bool = false

    private let defaults: UserDefaults
    static let key = "br.com.restaurantes.bsb.favorites.v1"
    static let legacyKey = "favorite-restaurant-ids"
    static let corruptBackupsKey = "br.com.restaurantes.bsb.favorites.corrupt-backups.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loaded = Self.loadIDs(from: defaults)
        ids = loaded.ids
        recoveredFromCorruption = loaded.recovered
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        guard let data = Self.encode(ids) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func dismissRecoveryNotice() {
        recoveredFromCorruption = false
    }

    private static func loadIDs(from defaults: UserDefaults) -> (ids: Set<String>, recovered: Bool) {
        if let stored = defaults.object(forKey: Self.key) {
            if let data = stored as? Data,
               let decoded = try? JSONDecoder().decode([String].self, from: data) {
                return (ids: Set(decoded), recovered: false)
            }
            let preserved = preserveCorruptValue(stored, in: defaults)
            return (ids: [], recovered: preserved)
        }

        // Migração única da chave legada. A chave legada é mantida intacta por segurança.
        guard let legacyIDs = defaults.stringArray(forKey: Self.legacyKey) else {
            return (ids: [], recovered: false)
        }
        let migrated = Set(legacyIDs)
        if let data = encode(migrated) {
            defaults.set(data, forKey: Self.key)
        }
        return (ids: migrated, recovered: false)
    }

    private static func encode(_ ids: Set<String>) -> Data? {
        try? JSONEncoder().encode(ids.sorted())
    }

    /// Retorna `true` quando a cópia do valor corrompido está guardada (nova ou já existente).
    private static func preserveCorruptValue(_ value: Any, in defaults: UserDefaults) -> Bool {
        let bytes: Data
        if let data = value as? Data {
            bytes = data
        } else if let plistData = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) {
            bytes = plistData
        } else {
            return false
        }

        var backups = defaults.array(forKey: Self.corruptBackupsKey) as? [Data] ?? []
        if !backups.contains(bytes) {
            backups.append(bytes)
            defaults.set(backups, forKey: Self.corruptBackupsKey)
        }
        return true
    }
}
