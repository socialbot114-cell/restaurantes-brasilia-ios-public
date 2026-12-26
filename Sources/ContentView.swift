import SwiftUI
import MapKit
import UIKit

private enum AppTab: Hashable {
    case home
    case explore
    case routes
    case saved
}

struct ContentView: View {
    @StateObject private var catalog = RestaurantCatalog()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var dining = DiningExperienceStore()
    @State private var selectedTab: AppTab = .home

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(catalog: catalog, favorites: favorites, dining: dining)
                .tabItem { Label("Início", systemImage: selectedTab == .home ? "house.fill" : "house") }
                .tag(AppTab.home)
            ExploreView(catalog: catalog, favorites: favorites, dining: dining)
                .tabItem { Label("Explorar", systemImage: selectedTab == .explore ? "magnifyingglass.circle.fill" : "magnifyingglass") }
                .tag(AppTab.explore)
            DiningRoutesView(catalog: catalog, favorites: favorites, dining: dining)
                .tabItem { Label("Roteiros", systemImage: selectedTab == .routes ? "map.fill" : "map") }
                .tag(AppTab.routes)
            FavoritesView(catalog: catalog, favorites: favorites, dining: dining, onExplore: { selectedTab = .explore })
                .tabItem { Label("Salvos", systemImage: selectedTab == .saved ? "heart.fill" : "heart") }
                .tag(AppTab.saved)
        }
        .tint(Theme.accent)
        .sensoryFeedback(.selection, trigger: selectedTab)
        .alert(
            "Dados locais preservados",
            isPresented: Binding(
                get: { dining.storageRecoveryNotice != nil },
                set: { if !$0 { dining.dismissStorageRecoveryNotice() } }
            )
        ) {
            Button("Continuar", role: .cancel) { dining.dismissStorageRecoveryNotice() }
        } message: {
            Text(dining.storageRecoveryNotice ?? "")
        }
    }
}

// MARK: - Home

private struct HomeView: View {
    @ObservedObject var catalog: RestaurantCatalog
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var dining: DiningExperienceStore
    @State private var query = ""
    @State private var selectedCategory: String?
    @State private var surprise: Restaurant?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var logoFrame: CGFloat = 36
    @ScaledMetric(relativeTo: .headline) private var logoIconSize: CGFloat = 17
    @ScaledMetric(relativeTo: .title2) private var chipIconSize: CGFloat = 22
    @ScaledMetric(relativeTo: .title2) private var diceFrame: CGFloat = 48
    @ScaledMetric(relativeTo: .title2) private var intentFrame: CGFloat = 56
    @ScaledMetric(relativeTo: .title2) private var cuisineIconSize: CGFloat = 26
    @ScaledMetric(relativeTo: .title2) private var cuisineTileHeight: CGFloat = 64

    private struct Intent: Identifiable {
        let label: String
        let category: String
        var id: String { category }
    }

    private let intents: [Intent] = [
        Intent(label: "Café", category: "Cafeteria"),
        Intent(label: "Pizza", category: "Pizzaria"),
        Intent(label: "Hambúrguer", category: "Hamburgueria"),
        Intent(label: "Japonesa", category: "Japonesa"),
        Intent(label: "Brasileira", category: "Brasileira"),
        Intent(label: "Doces", category: "Doces"),
        Intent(label: "Saudável", category: "Saudável"),
        Intent(label: "Italiana", category: "Italiana")
    ]

    private var isBrowsing: Bool { !query.isEmpty || selectedCategory != nil }

    private var results: [Restaurant] {
        var items = RestaurantCatalog.filter(catalog.restaurants, query: query, category: selectedCategory ?? "Todos")
        items.sort { $0.qualityScore > $1.qualityScore }
        return items
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header.id("home-top")
                        SearchBar(text: $query, placeholder: "Restaurante, categoria ou região")

                        if case .failed(let message) = catalog.loadState {
                            ContentUnavailableView("Catálogo indisponível", systemImage: "exclamationmark.triangle", description: Text(message))
                        } else if isBrowsing {
                            browsingResults.transition(.opacity.combined(with: .move(edge: .top)))
                        } else {
                            discovery.transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                    .animation(.snappy(duration: 0.24), value: isBrowsing)
                }
                .background(Theme.canvas)
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: selectedCategory) { _, category in
                    guard category != nil else { return }
                    withAnimation(.snappy(duration: 0.24)) {
                        scrollProxy.scrollTo("home-top", anchor: .top)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $surprise) { restaurant in
                RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Theme.forest)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.accent.opacity(0.4), lineWidth: 1))
                        .frame(width: min(logoFrame, 56), height: min(logoFrame, 56))
                    Image(systemName: "fork.knife").font(.system(size: logoIconSize, weight: .semibold)).foregroundStyle(Theme.ipe).accessibilityHidden(true)
                }
                Text("BRASÍLIA À MESA")
                    .font(.caption.weight(.heavy))
                    .tracking(1.4)
                    .foregroundStyle(Theme.terracottaText)
            }
            Text("Qual é a sua fome hoje?")
                .font(.system(.largeTitle, design: .serif, weight: .bold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Um guia para escolher onde comer pelas quadras e regiões do DF.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var browsingResults: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if let category = selectedCategory { Text(category).font(.title3.bold()) }
                else { Text("Resultados").font(.title3.bold()) }
                Spacer()
                Text("\(results.count) lugar\(results.count == 1 ? "" : "es")")
                    .font(.caption.weight(.semibold))
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.softSurface, in: Capsule())
                Button("Limpar") { clearSearch() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.terracottaText)
            }

            if results.isEmpty {
                ContentUnavailableView {
                    Label("Nada por aqui", systemImage: "fork.knife")
                } description: {
                    Text("Tente outra busca ou categoria.")
                } actions: {
                    Button { clearSearch() } label: {
                        Text("Limpar busca").foregroundStyle(Theme.onAccent)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .accessibilityIdentifier("home-clear-search")
                }
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(results) { restaurant in
                        restaurantRow(restaurant)
                    }
                }
            }
        }
    }

    private var discovery: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text("O que você quer hoje?").font(.system(.title3, design: .serif, weight: .bold)); Spacer() }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(intents) { intent in
                            intentChip(intent)
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: selectedCategory)
            }

            if !catalog.topRated.isEmpty {
                surpriseButton
                collection(title: "Boas apostas", subtitle: "Nota e avaliações equilibradas", items: Array(catalog.topRated.prefix(8)))
            }
            if !catalog.mostReviewed.isEmpty {
                collection(title: "Muito comentados", subtitle: "Os mais avaliados em Brasília", items: Array(catalog.mostReviewed.prefix(8)))
            }

            cuisineGrid
        }
    }

    private var surpriseButton: some View {
        Button {
            surprise = catalog.topRated.prefix(60).randomElement()
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 12) {
                        surpriseIcon
                        surpriseTitles
                    }
                } else {
                    HStack(spacing: 14) {
                        surpriseIcon
                        surpriseTitles
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.7)).accessibilityHidden(true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.forest, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("surprise-me")
    }

    private var surpriseIcon: some View {
        ZStack {
            Circle().fill(Theme.ipe.opacity(0.22)).frame(width: min(diceFrame, 56), height: min(diceFrame, 56))
            Image(systemName: "dice.fill").font(.system(size: chipIconSize)).foregroundStyle(Theme.ipe).accessibilityHidden(true)
        }
    }

    private var surpriseTitles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Surpreenda-me")
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Text("Sorteamos um lugar bem avaliado para você")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private func intentChip(_ intent: Intent) -> some View {
        let style = CuisineStyle.identity(for: intent.category)
        return Button {
            browse(category: intent.category)
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(style.tint.opacity(0.16)).frame(width: min(intentFrame, 96), height: min(intentFrame, 96))
                    Image(systemName: style.symbol).font(.system(size: chipIconSize)).foregroundStyle(style.accentTint).accessibilityHidden(true)
                }
                Text(intent.label).font(.caption.weight(.semibold)).foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }

    private func collection(title: String, subtitle: String, items: [Restaurant]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(.title3, design: .serif, weight: .bold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(items) { restaurant in
                        NavigationLink { RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining) } label: {
                            HeroCard(restaurant: restaurant)
                        }
                        .buttonStyle(PressScaleStyle())
                        .accessibilityIdentifier("hero-\(restaurant.id)")
                    }
                }
            }
        }
    }

    private var cuisineGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Explorar por cozinha").font(.system(.title3, design: .serif, weight: .bold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                ForEach(catalog.categoryRanking.prefix(8)) { item in
                    let style = CuisineStyle.identity(for: item.name)
                    Button {
                        browse(category: item.name)
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16).fill(style.tint.opacity(0.14)).frame(height: min(cuisineTileHeight, 96))
                                Image(systemName: style.symbol).font(.system(size: cuisineIconSize)).foregroundStyle(style.accentTint).accessibilityHidden(true)
                            }
                            Text(item.name).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                            Text("\(item.count)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func browse(category: String) {
        withAnimation(.snappy(duration: 0.24)) {
            selectedCategory = category
        }
    }

    private func clearSearch() {
        withAnimation(.snappy(duration: 0.24)) {
            query = ""
            selectedCategory = nil
        }
    }

    private func restaurantRow(_ restaurant: Restaurant) -> some View {
        HStack(spacing: 10) {
            NavigationLink { RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining) } label: {
                RestaurantCard(restaurant: restaurant, showFavorite: false)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("row-\(restaurant.id)")
            FavoriteButton(restaurant: restaurant, favorites: favorites)
        }
    }
}

// MARK: - Explore

private enum RestaurantSort: String, CaseIterable, Identifiable {
    case topRated = "Melhores"
    case mostReviewed = "Mais avaliados"
    case alphabetical = "A–Z"
    var id: String { rawValue }
}

private struct ExploreView: View {
    @ObservedObject var catalog: RestaurantCatalog
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var dining: DiningExperienceStore
    @State private var sort: RestaurantSort = .topRated
    @State private var showRegion = false
    @State private var showCategory = false
    @State private var showMap = false

    private var results: [Restaurant] {
        switch sort {
        case .topRated: return catalog.filtered.sorted { $0.qualityScore > $1.qualityScore }
        case .mostReviewed: return catalog.filtered.sorted { ($0.reviewCount ?? 0) > ($1.reviewCount ?? 0) }
        case .alphabetical: return catalog.filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    private var hasFilters: Bool {
        catalog.query.isEmpty == false || catalog.neighborhood != "Todos" || catalog.category != "Todos"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SearchBar(text: $catalog.query, placeholder: "Restaurante, categoria ou região")

                    filterChips

                    Text("\(results.count) lugar\(results.count == 1 ? "" : "es")")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if case .failed(let message) = catalog.loadState {
                        ContentUnavailableView("Catálogo indisponível", systemImage: "exclamationmark.triangle", description: Text(message))
                    } else if results.isEmpty {
                        ContentUnavailableView {
                            Label("Nenhum resultado", systemImage: "magnifyingglass")
                        } description: {
                            Text("Ajuste a busca ou limpe os filtros.")
                        } actions: {
                            if hasFilters {
                                Button { clearFilters() } label: {
                                    Text("Limpar filtros").foregroundStyle(Theme.onAccent)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Theme.accent)
                                .accessibilityIdentifier("explore-clear-filters")
                            }
                        }
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(results) { restaurant in
                                HStack(spacing: 10) {
                                    NavigationLink { RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining) } label: {
                                        RestaurantCard(restaurant: restaurant, showFavorite: false)
                                    }
                                    .buttonStyle(PressScaleStyle())
                                    .accessibilityIdentifier("explore-row-\(restaurant.id)")
                                    FavoriteButton(restaurant: restaurant, favorites: favorites)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Explorar")
            .navigationBarTitleDisplayMode(.large)
            .animation(.snappy(duration: 0.22), value: sort)
            .animation(.snappy(duration: 0.22), value: catalog.neighborhood)
            .animation(.snappy(duration: 0.22), value: catalog.category)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showMap = true } label: {
                        Label("Mapa", systemImage: "map")
                    }
                    .accessibilityIdentifier("explore-open-map")
                    .disabled(results.isEmpty)

                    Menu {
                        Picker("Ordenar", selection: $sort) {
                            ForEach(RestaurantSort.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label("Ordenar", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
            .sheet(isPresented: $showRegion) {
                OptionPicker(title: "Região", options: catalog.neighborhoods, selection: $catalog.neighborhood)
            }
            .sheet(isPresented: $showCategory) {
                OptionPicker(title: "Cozinha", options: catalog.categories, selection: $catalog.category)
            }
            .fullScreenCover(isPresented: $showMap) {
                RestaurantsMapView(restaurants: results) { restaurant in
                    RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining)
                }
            }
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: catalog.neighborhood == "Todos" ? "Região" : catalog.neighborhood, symbol: "mappin.and.ellipse", active: catalog.neighborhood != "Todos") { showRegion = true }
                chip(title: catalog.category == "Todos" ? "Cozinha" : catalog.category, symbol: "fork.knife", active: catalog.category != "Todos") { showCategory = true }
                if hasFilters {
                    Button {
                        clearFilters()
                    } label: {
                        Label("Limpar", systemImage: "xmark").font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Theme.terracotta.opacity(0.14), in: Capsule()).foregroundStyle(Theme.terracottaText)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func clearFilters() {
        catalog.query = ""
        catalog.neighborhood = "Todos"
        catalog.category = "Todos"
    }

    private func chip(title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: active ? "checkmark" : symbol)
                .font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                .background(active ? Theme.accent : Theme.softSurface, in: Capsule())
                .foregroundStyle(active ? Theme.onAccent : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Favorites

private enum SavedSection: String, CaseIterable, Identifiable {
    case favorites = "Favoritos"
    case visited = "Visitados"
    var id: String { rawValue }
}

private struct FavoritesView: View {
    @ObservedObject var catalog: RestaurantCatalog
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var dining: DiningExperienceStore
    let onExplore: () -> Void
    @State private var section: SavedSection = .favorites

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if favorites.recoveredFromCorruption {
                    FavoritesRecoveryBanner { favorites.dismissRecoveryNotice() }
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .transition(.opacity)
                }

                Picker("Mostrar", selection: $section) {
                    ForEach(SavedSection.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .accessibilityIdentifier("saved-section")
                .sensoryFeedback(.selection, trigger: section)

                Group {
                    switch section {
                    case .favorites: favoritesList
                    case .visited: visitedList
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .background(Theme.canvas)
            .navigationTitle("Salvos")
            .animation(.snappy(duration: 0.24), value: favorites.recoveredFromCorruption)
        }
    }

    @ViewBuilder
    private var favoritesList: some View {
        let saved = catalog.restaurants
            .filter { favorites.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if saved.isEmpty {
            ContentUnavailableView {
                Label("Nada salvo ainda", systemImage: "heart")
            } description: {
                Text("Toque no coração de um restaurante para guardá-lo aqui.")
            } actions: {
                Button { onExplore() } label: {
                    Text("Explorar restaurantes").foregroundStyle(Theme.onAccent)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .accessibilityIdentifier("favorites-explore")
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(saved) { restaurant in
                        HStack(spacing: 10) {
                            NavigationLink { RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining) } label: {
                                RestaurantCard(restaurant: restaurant, showFavorite: false)
                            }
                            .buttonStyle(PressScaleStyle())
                            FavoriteButton(restaurant: restaurant, favorites: favorites)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private var visitedList: some View {
        let visited = dining.visitedRestaurantIDs.compactMap { catalog.restaurant(withID: $0) }
        if visited.isEmpty {
            ContentUnavailableView {
                Label("Nenhuma visita registrada", systemImage: "book.closed")
            } description: {
                Text("Use “Registrar visita” na ficha de um restaurante para montar seu diário.")
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(visited) { restaurant in
                        NavigationLink { RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RestaurantCard(restaurant: restaurant, showFavorite: false)
                                visitSummary(dining.visits(for: restaurant.id))
                            }
                        }
                        .buttonStyle(PressScaleStyle())
                        .accessibilityIdentifier("visited-\(restaurant.id)")
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private func visitSummary(_ visits: [DiningVisit]) -> some View {
        if let last = visits.first {
            HStack(spacing: 6) {
                Image(systemName: "book.closed")
                    .accessibilityHidden(true)
                Text("Última visita em \(last.visitedAt.formatted(date: .abbreviated, time: .omitted))")
                Spacer(minLength: 0)
                Label("\(last.personalRating)/5", systemImage: "star.fill").foregroundStyle(Theme.ipe)
                Text("· \(visits.count) visita\(visits.count == 1 ? "" : "s")")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
        }
    }
}

// MARK: - Dining routes

private struct DiningRoutesView: View {
    @ObservedObject var catalog: RestaurantCatalog
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var dining: DiningExperienceStore
    @State private var isCreatingRoute = false
    @State private var routePendingDeletion: DiningRoute?

    private var isConfirmingRouteDeletion: Binding<Bool> {
        Binding(get: { routePendingDeletion != nil }, set: { if !$0 { routePendingDeletion = nil } })
    }

    var body: some View {
        NavigationStack {
            Group {
                if dining.routes.isEmpty {
                    ContentUnavailableView {
                        Label("Monte seu primeiro roteiro", systemImage: "map")
                    } description: {
                        Text("Escolha lugares para conhecer, organize a ordem e guarde suas visitas.")
                    } actions: {
                        Button { isCreatingRoute = true } label: {
                            Text("Criar roteiro").foregroundStyle(Theme.onAccent)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .accessibilityIdentifier("create-route-empty")
                    }
                } else {
                    List {
                        ForEach(dining.routes) { route in
                            NavigationLink {
                                DiningRouteDetailView(routeID: route.id, catalog: catalog, favorites: favorites, dining: dining)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(route.name).font(.headline)
                                    Text("\(route.restaurantIDs.count) lugar\(route.restaurantIDs.count == 1 ? "" : "es") · criado em \(route.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 5)
                            }
                            .accessibilityIdentifier("route-\(route.id)")
                        }
                        .onDelete { offsets in
                            guard let offset = offsets.first, dining.routes.indices.contains(offset) else { return }
                            routePendingDeletion = dining.routes[offset]
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(Theme.canvas)
            .navigationTitle("Roteiros")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isCreatingRoute = true } label: {
                        Label("Novo roteiro", systemImage: "plus")
                    }
                    .accessibilityIdentifier("create-route")
                }
            }
            .sheet(isPresented: $isCreatingRoute) {
                RouteNameSheet(title: "Novo roteiro", actionTitle: "Criar roteiro") { name in
                    dining.createRoute(name: name)
                }
            }
            .confirmationDialog("Excluir este roteiro?", isPresented: isConfirmingRouteDeletion, titleVisibility: .visible, presenting: routePendingDeletion) { route in
                Button("Excluir", role: .destructive) { dining.deleteRoute(route.id) }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }
}

private struct DiningRouteDetailView: View {
    let routeID: String
    @ObservedObject var catalog: RestaurantCatalog
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var dining: DiningExperienceStore
    @Environment(\.dismiss) private var dismiss
    @State private var isAddingRestaurants = false
    @State private var isRenaming = false
    @State private var isConfirmingDelete = false
    @State private var restaurantPendingRemoval: Restaurant?

    private var route: DiningRoute? { dining.route(withID: routeID) }

    private var isConfirmingRestaurantRemoval: Binding<Bool> {
        Binding(get: { restaurantPendingRemoval != nil }, set: { if !$0 { restaurantPendingRemoval = nil } })
    }

    var body: some View {
        VStack(spacing: 0) {
            if let route {
                if route.restaurantIDs.isEmpty {
                    ContentUnavailableView("Roteiro vazio", systemImage: "fork.knife", description: Text("Adicione restaurantes e organize a ordem da sua próxima saída."))
                } else {
                    List {
                        Section {
                            ForEach(route.restaurantIDs, id: \.self) { restaurantID in
                                if let restaurant = catalog.restaurant(withID: restaurantID) {
                                    HStack(spacing: 10) {
                                        NavigationLink {
                                            RestaurantDetailView(restaurant: restaurant, favorites: favorites, dining: dining)
                                        } label: {
                                            RestaurantCard(restaurant: restaurant, showFavorite: false)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("route-restaurant-\(restaurant.id)")
                                        Button(role: .destructive) {
                                            restaurantPendingRemoval = restaurant
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                                .foregroundStyle(Theme.terracottaText)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Remover \(restaurant.name) do roteiro")
                                    }
                                    .listRowSeparator(.hidden)
                                }
                            }
                            .onMove { dining.moveRestaurants(in: route.id, from: $0, to: $1) }
                        } header: {
                            Text("\(route.restaurantIDs.count) lugar\(route.restaurantIDs.count == 1 ? "" : "es") · arraste para reordenar")
                        }
                    }
                    .listStyle(.insetGrouped)
                    .id(route.restaurantIDs)
                    .confirmationDialog(
                        "Remover do roteiro?",
                        isPresented: isConfirmingRestaurantRemoval,
                        titleVisibility: .visible,
                        presenting: restaurantPendingRemoval
                    ) { restaurant in
                        Button("Remover", role: .destructive) { dining.removeRestaurant(restaurant.id, from: routeID) }
                        Button("Cancelar", role: .cancel) {}
                    } message: { restaurant in
                        Text("\(restaurant.name) será retirado deste roteiro. Você pode adicioná-lo de novo depois.")
                    }
                }
            } else {
                ContentUnavailableView("Roteiro não encontrado", systemImage: "map")
            }
        }
        .navigationTitle(route?.name ?? "Roteiro")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { isAddingRestaurants = true } label: {
                    Label("Adicionar lugares", systemImage: "plus")
                }
                .accessibilityIdentifier("add-restaurants")
                Menu {
                    Button { isRenaming = true } label: {
                        Label("Renomear roteiro", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("rename-route")
                    Button("Excluir roteiro", role: .destructive) { isConfirmingDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Mais opções")
                .accessibilityIdentifier("route-menu")
            }
        }
        .sheet(isPresented: $isAddingRestaurants) {
            if let route {
                AddRestaurantsSheet(catalog: catalog, dining: dining, routeID: route.id)
            }
        }
        .sheet(isPresented: $isRenaming) {
            RouteNameSheet(title: "Renomear roteiro", actionTitle: "Salvar", initialName: route?.name ?? "") { name in
                dining.renameRoute(routeID, to: name)
            }
        }
        .confirmationDialog("Excluir este roteiro?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Excluir roteiro", role: .destructive) {
                if let route {
                    dining.deleteRoute(route.id)
                    dismiss()
                }
            }
        }
    }
}

private struct AddRestaurantsSheet: View {
    @ObservedObject var catalog: RestaurantCatalog
    @ObservedObject var dining: DiningExperienceStore
    let routeID: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selectedRestaurantIDs: [String] = []

    private var restaurants: [Restaurant] {
        RestaurantCatalog.filter(catalog.restaurants, query: query)
    }

    var body: some View {
        NavigationStack {
            List(restaurants) { restaurant in
                HStack(spacing: 12) {
                    RestaurantArtwork(restaurant: restaurant, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(restaurant.name).font(.headline).foregroundStyle(.primary)
                        Text("\(restaurant.displayCategory) · \(restaurant.displayNeighborhood)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        toggleSelection(restaurant.id)
                    } label: {
                        Image(systemName: isSelected(restaurant.id) ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(isSelected(restaurant.id) ? Theme.accent : Theme.terracottaText)
                            .frame(width: 44, height: 56)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(dining.contains(restaurant.id, in: routeID))
                    .accessibilityLabel("Adicionar \(restaurant.name)")
                    .accessibilityValue(isSelected(restaurant.id) ? "Selecionado" : "Adicionar")
                    .accessibilityIdentifier("add-restaurant-\(restaurant.id)")
                }
            }
            .listStyle(.plain)
            .sensoryFeedback(.selection, trigger: selectedRestaurantIDs)
            .navigationTitle("Adicionar lugares")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Buscar restaurante")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selectedRestaurantIDs.isEmpty ? "Concluir" : "Adicionar (\(selectedRestaurantIDs.count))") {
                        for restaurantID in selectedRestaurantIDs {
                            dining.addRestaurant(restaurantID, to: routeID)
                        }
                        dismiss()
                    }
                        .accessibilityIdentifier("done-adding-restaurants")
                }
            }
        }
    }

    private func isSelected(_ restaurantID: String) -> Bool {
        dining.contains(restaurantID, in: routeID) || selectedRestaurantIDs.contains(restaurantID)
    }

    private func toggleSelection(_ restaurantID: String) {
        if let index = selectedRestaurantIDs.firstIndex(of: restaurantID) {
            selectedRestaurantIDs.remove(at: index)
        } else {
            selectedRestaurantIDs.append(restaurantID)
        }
    }
}

private struct RouteNameSheet: View {
    let title: String
    let actionTitle: String
    var initialName = ""
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Nome do roteiro") {
                    TextField("Ex.: Almoço de domingo", text: $name)
                        .accessibilityIdentifier("route-name-field")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(actionTitle) {
                        onSave(name)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("save-route")
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { if name.isEmpty { name = initialName } }
    }
}

// MARK: - Detail

private struct RestaurantDetailView: View {
    let restaurant: Restaurant
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var dining: DiningExperienceStore
    @State private var isShowingVisitEditor = false
    @State private var isShowingRoutePicker = false
    @State private var isShowingMap = false
    @State private var copiedContact: String?
    @State private var visitPendingDeletion: DiningVisit?

    private var isConfirmingVisitDeletion: Binding<Bool> {
        Binding(get: { visitPendingDeletion != nil }, set: { if !$0 { visitPendingDeletion = nil } })
    }

    private var style: CuisineStyle.Identity { CuisineStyle.identity(for: restaurant.displayCategory) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                if restaurant.photoAsset != nil {
                    Label("Foto: \(restaurant.photoAttribution ?? "Duo Gourmet")", systemImage: "photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(restaurant.name).font(.system(.title, design: .serif, weight: .bold))
                    HStack(spacing: 8) {
                        categoryBadge
                        Text(restaurant.displayNeighborhood).font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                if restaurant.hasRating { ratingRow }
                if let address = restaurant.address, !address.isEmpty { addressRow(address) }

                actions

                visitHistory

                provenance
            }
            .padding()
        }
        .background(Theme.canvas)
        .navigationTitle(restaurant.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: restaurant.shareText, subject: Text(restaurant.name)) {
                    Label("Compartilhar", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("share-restaurant")
                Button { favorites.toggle(restaurant.id) } label: {
                    Image(systemName: favorites.contains(restaurant.id) ? "heart.fill" : "heart")
                        .foregroundStyle(Theme.terracottaText)
                }
                .accessibilityLabel(favorites.contains(restaurant.id) ? "Remover dos salvos" : "Salvar restaurante")
            }
        }
        .sheet(isPresented: $isShowingVisitEditor) {
            VisitEditorSheet(restaurant: restaurant, dining: dining)
        }
        .sheet(isPresented: $isShowingRoutePicker) {
            RoutePickerSheet(restaurant: restaurant, dining: dining)
        }
        .sheet(isPresented: $isShowingMap) {
            RestaurantMapSheet(restaurant: restaurant)
        }
        .sensoryFeedback(.success, trigger: copiedContact) { _, new in new != nil }
        .confirmationDialog("Excluir esta visita do diário?", isPresented: isConfirmingVisitDeletion, titleVisibility: .visible, presenting: visitPendingDeletion) { visit in
            Button("Excluir visita", role: .destructive) { dining.deleteVisit(visit.id) }
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            if let photoAsset = restaurant.photoAsset {
                Image(photoAsset)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .clipped()
            } else {
                CategoryArtwork(style: style, cornerRadius: 24, iconSize: 84)
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
            }
            Text(restaurant.displayCategory)
                .font(.headline)
                .foregroundStyle(.white)
                .padding(12)
                .background(.black.opacity(0.25), in: Capsule())
                .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .accessibilityLabel(restaurant.photoAsset == nil ? "Categoria \(restaurant.displayCategory)" : "Foto de \(restaurant.name)")
        .accessibilityIdentifier("restaurant-photo-\(restaurant.id)")
    }

    private var categoryBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: style.symbol)
                .foregroundStyle(style.accentTint)
                .accessibilityHidden(true)
            Text(restaurant.displayCategory)
                .foregroundStyle(.primary)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(style.tint.opacity(0.15), in: Capsule())
    }

    private var ratingRow: some View {
        HStack(spacing: 14) {
            Label(restaurant.formattedRating ?? "", systemImage: "star.fill").foregroundStyle(Theme.ipe)
            if let count = restaurant.reviewCount {
                Text("\(compactCount(count)) avaliações").foregroundStyle(.secondary)
            }
            Spacer()
            Text("Duo Gourmet").font(.caption).foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }

    private func addressRow(_ address: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "mappin.and.ellipse").foregroundStyle(style.accentTint).accessibilityHidden(true)
            Text(address).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button { isShowingRoutePicker = true } label: {
                Label("Adicionar a um roteiro", systemImage: "map.badge.plus")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(Theme.onAccent)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .accessibilityIdentifier("add-to-route")

            HStack(spacing: 10) {
                quickActionButton(title: "Registrar visita", symbol: "book.closed", identifier: "record-visit") {
                    isShowingVisitEditor = true
                }
                quickActionButton(title: "Ver mapa", symbol: "map", identifier: "show-internal-map") {
                    isShowingMap = true
                }
            }

            if let phone = restaurant.phone, !phone.isEmpty {
                if let callURL = restaurant.phoneCallURL {
                    Link(destination: callURL) {
                        Label("Ligar", systemImage: "phone.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
                    .accessibilityHint("Abre o app Telefone para ligar para \(phone)")
                }
                copyButton(value: phone, title: "Copiar telefone", copiedTitle: "Telefone copiado", symbol: "phone")
            }
            if let address = restaurant.address, !address.isEmpty {
                copyButton(value: address, title: "Copiar endereço", copiedTitle: "Endereço copiado", symbol: "mappin")
            }
            if let pageURL = restaurant.normalizedWebsiteURL {
                Link(destination: pageURL) {
                    Label("Ver ficha online", systemImage: "safari")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
                .accessibilityIdentifier("open-restaurant-page")
            }
        }
    }

    private func quickActionButton(
        title: String,
        symbol: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(Theme.accent)
                .background(Theme.softSurface, in: RoundedRectangle(cornerRadius: 16))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func copyButton(value: String, title: String, copiedTitle: String, symbol: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            copiedContact = value
            Task {
                try? await Task.sleep(for: .seconds(2))
                if copiedContact == value { copiedContact = nil }
            }
        } label: {
            Label(copiedContact == value ? copiedTitle : title, systemImage: symbol)
                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .tint(Theme.accent)
    }

    private var visitHistory: some View {
        let visits = dining.visits(for: restaurant.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Meu diário").font(.title3.bold())
                Spacer()
                Text("\(visits.count) visita\(visits.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if visits.isEmpty {
                Text("Suas datas, notas e observações ficam salvas somente neste aparelho.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(visits) { visit in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(visit.visitedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Label("\(visit.personalRating)/5", systemImage: "star.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.ipe)
                            Button {
                                visitPendingDeletion = visit
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(Theme.terracottaText)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                                    .padding(.vertical, -12)
                                    .padding(.trailing, -12)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Excluir anotação")
                        }
                        if !visit.note.isEmpty {
                            Text(visit.note).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var provenance: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Dados consultados em \(displayDate(restaurant.lastVerified)) via Duo Gourmet. Confirme horários e informações diretamente com o estabelecimento.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Theme.softSurface, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct RoutePickerSheet: View {
    let restaurant: Restaurant
    @ObservedObject var dining: DiningExperienceStore
    @Environment(\.dismiss) private var dismiss
    @State private var isCreatingRoute = false
    @State private var didCreateRoute = false

    var body: some View {
        NavigationStack {
            Group {
                if dining.routes.isEmpty {
                    ContentUnavailableView {
                        Label("Crie um roteiro", systemImage: "map")
                    } description: {
                        Text("Você pode organizar os lugares que pretende conhecer.")
                    } actions: {
                        Button { isCreatingRoute = true } label: {
                            Text("Criar roteiro").foregroundStyle(Theme.onAccent)
                        }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                    }
                } else {
                    List(dining.routes) { route in
                        Button {
                            dining.addRestaurant(restaurant.id, to: route.id)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(route.name).font(.headline)
                                    Text("\(route.restaurantIDs.count) lugar\(route.restaurantIDs.count == 1 ? "" : "es")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: dining.contains(restaurant.id, in: route.id) ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .disabled(dining.contains(restaurant.id, in: route.id))
                        .accessibilityIdentifier("select-route-\(route.id)")
                    }
                }
            }
            .navigationTitle("Adicionar ao roteiro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isCreatingRoute = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Criar roteiro")
                }
            }
            .sheet(isPresented: $isCreatingRoute, onDismiss: {
                if didCreateRoute { dismiss() }
            }) {
                RouteNameSheet(title: "Novo roteiro", actionTitle: "Criar e adicionar") { name in
                    if let route = dining.createRoute(name: name) {
                        dining.addRestaurant(restaurant.id, to: route.id)
                        didCreateRoute = true
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct VisitEditorSheet: View {
    let restaurant: Restaurant
    @ObservedObject var dining: DiningExperienceStore
    @Environment(\.dismiss) private var dismiss
    @State private var visitedAt = Date()
    @State private var rating = 5
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Visita") {
                    DatePicker("Data", selection: $visitedAt, in: ...Date(), displayedComponents: .date)
                    Picker("Minha nota", selection: $rating) {
                        ForEach(1...5, id: \.self) { value in
                            Text("\(value) \(value == 1 ? "estrela" : "estrelas")").tag(value)
                        }
                    }
                    .accessibilityIdentifier("visit-rating")
                }
                Section("Anotações pessoais") {
                    TextField("Como foi a experiência?", text: $note, axis: .vertical)
                        .lineLimit(4...8)
                        .accessibilityIdentifier("visit-note")
                }
            }
            .navigationTitle("Registrar visita")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        dining.recordVisit(restaurantID: restaurant.id, visitedAt: visitedAt, personalRating: rating, note: note)
                        dismiss()
                    }
                    .accessibilityIdentifier("save-visit")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct RestaurantMapPin: Identifiable {
    let id: String
    let title: String
    let coordinate: CLLocationCoordinate2D
}

private struct RestaurantMapSheet: View {
    let restaurant: Restaurant
    @Environment(\.dismiss) private var dismiss
    @StateObject private var locations = RestaurantLocationStore()
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: -15.7939, longitude: -47.8828),
            span: MKCoordinateSpan(latitudeDelta: 0.16, longitudeDelta: 0.16)
        )
    )
    @State private var pins: [RestaurantMapPin] = []
    @State private var mapItem: MKMapItem?
    @State private var mapMessage = "Buscando o local no mapa…"

    var body: some View {
        NavigationStack {
            Map(position: $cameraPosition) {
                ForEach(pins) { pin in
                    Marker(pin.title, coordinate: pin.coordinate).tint(Theme.terracotta)
                }
            }
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(restaurant.name).font(.headline)
                    if let address = restaurant.address, !address.isEmpty {
                        Text(address).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(mapMessage).font(.caption).foregroundStyle(.secondary)
                    if mapItem != nil {
                        Button {
                            mapItem?.openInMaps(launchOptions: [
                                MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
                            ])
                        } label: {
                            Label("Traçar rota no Mapas", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.onAccent)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .accessibilityIdentifier("open-in-maps")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding()
            }
            .navigationTitle("Mapa interno")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { dismiss() } }
            }
            .task { await loadLocation() }
        }
        .presentationDetents([.large])
    }

    /// Com cache (catálogo ou aparelho) o mapa abre já no ponto; sem cache, o store faz a busca uma vez e grava.
    @MainActor
    private func loadLocation() async {
        if let cached = locations.cachedLocation(for: restaurant) {
            apply(cached)
            return
        }
        guard let location = await locations.resolve(restaurant) else {
            mapMessage = "Não encontramos um ponto exato. O mapa continua centralizado em Brasília."
            return
        }
        apply(location)
    }

    @MainActor
    private func apply(_ location: ResolvedLocation) {
        let coordinate = location.coordinate
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = restaurant.name
        mapItem = item
        pins = [RestaurantMapPin(id: restaurant.id, title: location.name ?? restaurant.name, coordinate: coordinate)]
        cameraPosition = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1400, longitudinalMeters: 1400))
        mapMessage = "Local aproximado; confirme antes de traçar a rota."
    }
}

// MARK: - Components

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

private struct CategoryArtwork: View {
    let style: CuisineStyle.Identity
    let cornerRadius: CGFloat
    let iconSize: CGFloat
    @ScaledMetric(relativeTo: .title) private var scaledIconSize: CGFloat = 40

    init(style: CuisineStyle.Identity, cornerRadius: CGFloat, iconSize: CGFloat) {
        self.style = style
        self.cornerRadius = cornerRadius
        self.iconSize = iconSize
        _scaledIconSize = ScaledMetric(wrappedValue: iconSize, relativeTo: .title)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [style.tint, style.tint.opacity(0.82), Theme.forestDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(.white.opacity(0.10))
                    .frame(width: geometry.size.width * 0.82)
                    .offset(x: geometry.size.width * 0.34, y: -geometry.size.height * 0.35)
                Circle()
                    .stroke(.white.opacity(0.20), lineWidth: 1)
                    .frame(width: geometry.size.width * 0.94)
                    .offset(x: -geometry.size.width * 0.38, y: geometry.size.height * 0.48)
                Image(systemName: style.symbol)
                    .font(.system(size: min(scaledIconSize, geometry.size.height * 0.6), weight: .medium))
                    .foregroundStyle(.white.opacity(0.96))
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                    .accessibilityHidden(true)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

private struct RestaurantArtwork: View {
    let restaurant: Restaurant
    let size: CGFloat

    private var style: CuisineStyle.Identity { CuisineStyle.identity(for: restaurant.displayCategory) }

    var body: some View {
        Group {
            if let photoAsset = restaurant.photoAsset {
                Image(photoAsset)
                    .resizable()
                    .scaledToFill()
            } else {
                CategoryArtwork(style: style, cornerRadius: 14, iconSize: size * 0.4)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel(restaurant.photoAsset == nil ? restaurant.displayCategory : "Foto de \(restaurant.name)")
        .accessibilityIdentifier("restaurant-artwork-\(restaurant.id)")
    }
}

/// Resumo lido pelo VoiceOver: "Nome, Categoria, Bairro, nota 4,6 de 120 avaliações" (nota omitida sem avaliações).
private func restaurantSummaryLabel(_ restaurant: Restaurant) -> String {
    var parts = [restaurant.name, restaurant.displayCategory, restaurant.displayNeighborhood]
    if restaurant.hasRating, let rating = restaurant.formattedRating {
        var ratingPart = "nota \(rating)"
        if let count = restaurant.reviewCount {
            ratingPart += " de \(count) \(count == 1 ? "avaliação" : "avaliações")"
        }
        parts.append(ratingPart)
    }
    return parts.joined(separator: ", ")
}

private struct RestaurantCard: View {
    let restaurant: Restaurant
    var showFavorite: Bool = false

    private var style: CuisineStyle.Identity { CuisineStyle.identity(for: restaurant.displayCategory) }

    var body: some View {
        HStack(spacing: 14) {
            RestaurantArtwork(restaurant: restaurant, size: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(restaurant.name).font(.headline).foregroundStyle(.primary).lineLimit(2)
                HStack(spacing: 6) {
                    Circle().fill(style.accentTint).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(restaurant.displayCategory).font(.caption).foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.secondary)
                    Text(restaurant.displayNeighborhood).font(.caption).foregroundStyle(.secondary)
                }
                if restaurant.hasRating {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.ipe).accessibilityHidden(true)
                        Text(restaurant.formattedRating ?? "").font(.caption.weight(.semibold))
                        if let count = restaurant.reviewCount { Text("(\(compactCount(count)))").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(restaurantSummaryLabel(restaurant))
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.quaternary.opacity(0.6)))
        .shadow(color: Theme.forest.opacity(0.035), radius: 10, y: 4)
    }
}

private struct HeroCard: View {
    let restaurant: Restaurant
    private var style: CuisineStyle.Identity { CuisineStyle.identity(for: restaurant.displayCategory) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                if let photoAsset = restaurant.photoAsset {
                    Image(photoAsset).resizable().scaledToFill().frame(width: 180, height: 110).clipped()
                } else {
                    CategoryArtwork(style: style, cornerRadius: 18, iconSize: 40)
                        .frame(width: 180, height: 110)
                }
                Text(restaurant.displayCategory)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.28), in: Capsule())
                    .padding(8)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(restaurant.name).font(.subheadline.weight(.bold)).foregroundStyle(.primary).lineLimit(3)
                Text(restaurant.displayNeighborhood).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if restaurant.hasRating {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.ipe).accessibilityHidden(true)
                        Text(restaurant.formattedRating ?? "").font(.caption.weight(.semibold))
                        if let count = restaurant.reviewCount { Text("· \(compactCount(count))").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .frame(width: 180)
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.quaternary.opacity(0.6)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(restaurantSummaryLabel(restaurant))
    }
}

private struct FavoriteButton: View {
    let restaurant: Restaurant
    @ObservedObject var favorites: FavoritesStore
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 18
    @ScaledMetric(relativeTo: .body) private var buttonSize: CGFloat = 44

    var body: some View {
        Button {
            favorites.toggle(restaurant.id)
        } label: {
            Image(systemName: favorites.contains(restaurant.id) ? "heart.fill" : "heart")
                .font(.system(size: iconSize))
                .foregroundStyle(favorites.contains(restaurant.id) ? Theme.terracottaText : .secondary)
                .frame(width: min(buttonSize, 56), height: min(buttonSize, 56))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: favorites.contains(restaurant.id))
        .accessibilityLabel(favorites.contains(restaurant.id) ? "Remover dos favoritos" : "Adicionar aos favoritos")
    }
}

private struct SearchBar: View {
    @Binding var text: String
    let placeholder: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("restaurant-search-field")
                .focused($isFocused)
                .submitLabel(.search)
                .onSubmit { isFocused = false }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary.opacity(0.6)))
    }
}

private struct OptionPicker: View {
    let title: String
    let options: [String]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var filtered: [String] {
        let normalized = search.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        guard !normalized.isEmpty else { return options }
        return options.filter { $0.folding(options: .diacriticInsensitive, locale: .current).lowercased().contains(normalized) }
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.self) { option in
                Button {
                    selection = option
                    dismiss()
                } label: {
                    HStack {
                        Text(option).foregroundStyle(.primary)
                        Spacer()
                        if option == selection { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Buscar")
        }
    }
}

#Preview { ContentView() }
