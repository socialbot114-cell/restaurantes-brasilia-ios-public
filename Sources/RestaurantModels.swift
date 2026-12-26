import CoreLocation
import Foundation

struct Restaurant: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let category: String?
    let neighborhood: String?
    let address: String?
    let phone: String?
    let website: String?
    let rating: Double?
    let reviewCount: Int?
    let source: String
    let sourceURL: String?
    let lastVerified: String
    let dataStatus: String
    var photoAsset: String? = nil
    var photoSourceURL: String? = nil
    var photoRightsStatus: String? = nil
    var photoAttribution: String? = nil
    var lat: Double? = nil
    var lon: Double? = nil
    var geoPrecision: String? = nil

    static let federalDistrictLatitudeRange: ClosedRange<Double> = -16.1 ... -15.45
    static let federalDistrictLongitudeRange: ClosedRange<Double> = -48.3 ... -47.3

    enum CodingKeys: String, CodingKey {
        case id, name, category, neighborhood, address, phone, website, rating
        case reviewCount = "review_count"
        case source
        case sourceURL = "source_url"
        case lastVerified = "last_verified"
        case dataStatus = "data_status"
        case photoAsset = "photo_asset"
        case photoSourceURL = "photo_source_url"
        case photoRightsStatus = "photo_rights_status"
        case photoAttribution = "photo_attribution"
        case lat, lon
        case geoPrecision = "geo_precision"
    }

    /// Coordenada usável como pin: só para `geo_precision == "address"` dentro da caixa do DF.
    /// Centróides de bairro ("neighborhood") e pontos de quadra ("block") nunca são retornados.
    var exactCoordinate: CLLocationCoordinate2D? {
        guard geoPrecision == "address", let latitude = lat, let longitude = lon else { return nil }
        guard Self.federalDistrictLatitudeRange.contains(latitude),
              Self.federalDistrictLongitudeRange.contains(longitude) else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Ponto no nível da quadra (`geo_precision == "block"`, ~150 m): serve como pin aproximado, nunca como endereço exato.
    var blockCoordinate: CLLocationCoordinate2D? {
        guard geoPrecision == "block", let latitude = lat, let longitude = lon else { return nil }
        guard Self.federalDistrictLatitudeRange.contains(latitude),
              Self.federalDistrictLongitudeRange.contains(longitude) else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var displayCategory: String { category?.nilIfEmpty ?? "Restaurante" }
    var displayNeighborhood: String { neighborhood?.nilIfEmpty ?? "Distrito Federal" }
    var normalizedWebsiteURL: URL? { Self.normalizeWebsiteURL(website) }
    var phoneCallURL: URL? {
        guard let phone else { return nil }
        let digits = phone.filter { "0123456789".contains($0) }
        let internationalNumber: String
        switch digits.count {
        case 10...11:
            internationalNumber = "+55\(digits)"
        case 12...13 where digits.hasPrefix("55"):
            internationalNumber = "+\(digits)"
        default:
            return nil
        }
        return URL(string: "tel:\(internationalNumber)")
    }
    var hasRating: Bool { rating != nil && (reviewCount ?? 0) > 0 }
    var qualityScore: Double {
        guard let rating else { return 0 }
        let reviews = Double(reviewCount ?? 0)
        let prior = 4.0
        let priorWeight = 20.0
        return (rating * reviews + prior * priorWeight) / (reviews + priorWeight)
    }
    /// Rating in Brazilian notation, e.g. "4,6".
    var formattedRating: String? {
        rating.map { String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") }
    }
    var shareText: String {
        var lines = ["\(name) — \(displayCategory) · \(displayNeighborhood)"]
        if let address = address?.nilIfEmpty { lines.append(address) }
        if let phone = phone?.nilIfEmpty { lines.append("Tel.: \(phone)") }
        if hasRating, let formattedRating {
            lines.append("Nota \(formattedRating) no Duo Gourmet")
        }
        if let normalizedWebsiteURL {
            lines.append(normalizedWebsiteURL.absoluteString)
        }
        lines.append("Encontrado no app Restaurantes Brasília")
        return lines.joined(separator: "\n")
    }
    var searchableText: String {
        [name, displayCategory, displayNeighborhood, address ?? ""].joined(separator: " ").folding(options: .diacriticInsensitive, locale: .current).lowercased()
    }

    static func normalizeWebsiteURL(_ value: String?) -> URL? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              components.host != nil else { return nil }
        return components.url
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
