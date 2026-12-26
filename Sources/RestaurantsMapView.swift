import SwiftUI
import MapKit

/// Restaurante com ponto resolvido. Struct (e não tupla) para o `ForEach` ter `id` estável.
private struct RestaurantMapPoint: Identifiable {
    let restaurant: Restaurant
    let location: ResolvedLocation

    var id: String { restaurant.id }
}

/// Mapa interno com os restaurantes filtrados. Só mostra pinos de endereços confirmados ou já localizados.
struct RestaurantsMapView<Detail: View>: View {
    let restaurants: [Restaurant]
    let detail: (Restaurant) -> Detail

    @Environment(\.dismiss) private var dismiss
    @StateObject private var locations = RestaurantLocationStore()
    @State private var selectedID: String?
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: -15.7939, longitude: -47.8828),
            span: MKCoordinateSpan(latitudeDelta: 0.16, longitudeDelta: 0.16)
        )
    )
    @State private var isLocating = false
    @State private var locateTask: Task<Void, Never>?
    @State private var lastLocatedCount: Int?
    /// Enquadramento automático só acontece uma vez (primeiro par de pinos); depois o usuário controla a câmera.
    @State private var hasFramedPins = false

    init(restaurants: [Restaurant], @ViewBuilder detail: @escaping (Restaurant) -> Detail) {
        self.restaurants = restaurants
        self.detail = detail
    }

    /// Pinos resolvidos para os restaurantes recebidos. Ler `revision` faz o body reavaliar quando o store grava um ponto novo.
    private var located: [RestaurantMapPoint] {
        locations.locatedRestaurants(in: restaurants).map { item in
            RestaurantMapPoint(restaurant: item.restaurant, location: item.location)
        }
    }

    private var selectedPoint: RestaurantMapPoint? {
        located.first { $0.id == selectedID }
    }

    var body: some View {
        let _ = locations.revision
        NavigationStack {
            Group {
                if restaurants.isEmpty {
                    ContentUnavailableView(
                        "Nada para mostrar",
                        systemImage: "map",
                        description: Text("Ajuste os filtros para ver lugares no mapa.")
                    )
                } else {
                    mapContent
                }
            }
            .navigationTitle("Mapa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fechar") { dismiss() }
                        .accessibilityIdentifier("map-close")
                }
            }
            .onAppear { frameIfNeeded() }
            .onChange(of: located.count) { oldCount, newCount in
                if oldCount == 0 && newCount > 0 {
                    frameIfNeeded()
                }
            }
            .onDisappear { locateTask?.cancel() }
        }
    }

    private var mapContent: some View {
        Map(position: $cameraPosition, selection: $selectedID) {
            ForEach(located) { point in
                Marker(point.restaurant.name, coordinate: point.location.coordinate)
                    .tint(Theme.terracotta)
                    .tag(point.restaurant.id)
            }
        }
        .accessibilityIdentifier("general-map")
        .accessibilityLabel("Mapa dos restaurantes")
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if let point = selectedPoint {
                    selectionCard(for: point)
                }
                statusCard
            }
            .padding()
        }
    }

    private func selectionCard(for point: RestaurantMapPoint) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(point.restaurant.name)
                    .font(.headline)
                    .lineLimit(2)
                Text("\(point.restaurant.displayCategory) · \(point.restaurant.displayNeighborhood)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            NavigationLink {
                detail(point.restaurant)
            } label: {
                Label {
                    Text("Ver detalhes")
                } icon: {
                    Image(systemName: "chevron.right")
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .accessibilityIdentifier("map-open-detail")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(located.count) de \(restaurants.count) lugares com ponto no mapa.")
                .font(.footnote.weight(.semibold))
            if located.count < restaurants.count {
                Text("Os demais ainda não têm ponto no catálogo. Alguns pontos são da quadra ou foram achados pelo Mapas, então podem ser aproximados.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button {
                        locateMore()
                    } label: {
                        Label {
                            Text("Localizar mais")
                        } icon: {
                            Image(systemName: "mappin.and.ellipse")
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(isLocating)
                    .accessibilityIdentifier("map-locate-more")

                    if isLocating {
                        ProgressView()
                            .accessibilityLabel("Procurando pontos")
                    }
                }
            }
            if !isLocating, let found = lastLocatedCount {
                Text(locateResultMessage(found))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Enquadra os pinos na primeira vez que houver algum; depois disso a câmera fica com o usuário.
    private func frameIfNeeded() {
        guard !hasFramedPins else { return }
        let points = located
        guard !points.isEmpty else { return }
        hasFramedPins = true
        fitCamera(to: points)
    }

    private func locateMore() {
        guard !isLocating else { return }
        isLocating = true
        lastLocatedCount = nil
        locateTask = Task {
            let found = await locations.resolveMissing(in: restaurants, limit: 10)
            lastLocatedCount = found
            isLocating = false
            // Sem pontos novos a câmera fica como está, para não desfazer o que o usuário ajustou.
            if found > 0 {
                fitCamera(to: located)
                hasFramedPins = true
            }
        }
    }

    /// Região que cabe todos os pinos, com margem de 1,4x e span mínimo de 0,02. Sem pinos, mantém a câmera atual (padrão do DF).
    private func fitCamera(to points: [RestaurantMapPoint]) {
        let coordinates = points.map { $0.location.coordinate }
        let lats = coordinates.map { $0.latitude }
        let lons = coordinates.map { $0.longitude }
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.4, 0.02),
            longitudeDelta: max((maxLon - minLon) * 1.4, 0.02)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func locateResultMessage(_ count: Int) -> String {
        guard count > 0 else { return "Não encontramos novos pontos desta vez." }
        return count == 1 ? "Encontramos 1 novo ponto." : "Encontramos \(count) novos pontos."
    }
}
