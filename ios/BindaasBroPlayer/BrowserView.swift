import SwiftUI

private struct BrowserCardModel: Identifiable {
    var id: String { favKey }
    let favKey: String
    let title: String
    let subtitle: String
    let imageUrl: String
    let badge: String
    let onOpen: () -> Void
    let onQuickDownload: (() -> Void)?
}

struct BrowserView: View {
    @EnvironmentObject private var controller: PlayerController
    let section: MediaSection

    @State private var showSortMenu = false

    private var selectedCategory: String {
        controller.selectedCategoryBySection[section] ?? AppConstants.categoryAll
    }

    private var searchQuery: String {
        controller.searchQueryBySection[section] ?? ""
    }

    private var sortOrder: SortOrder {
        controller.sortOrderBySection[section] ?? .added
    }

    private var rawCategories: [MediaCategory] {
        section == .movies ? controller.content.vodCategories : controller.content.seriesCategories
    }

    private var lockedCatIds: Set<String> {
        ParentalHelper.computeLockedCategoryIds(categories: rawCategories, settings: controller.settings, parentalUnlocked: controller.parentalUnlocked)
    }

    private var unlockedSelectedCatId: String? {
        if controller.parentalUnlocked || controller.unlockedAdultCategoryKey == "\(section.rawValue):\(selectedCategory)" {
            return selectedCategory
        }
        return nil
    }

    private var hiddenIds: Set<String> {
        section == .movies ? controller.settings.hiddenVodCategoryIds : controller.settings.hiddenSeriesCategoryIds
    }

    private var visibleCategories: [MediaCategory] {
        let customOrder = section == .movies ? controller.customOrders.vodCategoryOrder : controller.customOrders.seriesCategoryOrder
        let filtered = rawCategories.filter { cat in
            !hiddenIds.contains(cat.id) && !(controller.settings.parentalHideAdultCategories && lockedCatIds.contains(cat.id))
        }
        return OrderHelpers.applyCustomCategoryOrder(filtered, orderedIds: customOrder)
    }

    private var items: [BrowserCardModel] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let favKeys = Set(controller.favorites.map(\.key))
        let locked = lockedCatIds
        let unlocked = unlockedSelectedCatId
        let hidden = hiddenIds

        if selectedCategory == AppConstants.categoryResume && q.isEmpty {
            return controller.resumeHistory
                .filter { $0.section == section && !ParentalHelper.isItemLocked(categoryId: "", categoryName: $0.subtitle, itemName: $0.title, settings: controller.settings, parentalUnlocked: controller.parentalUnlocked) }
                .map { r in
                    BrowserCardModel(favKey: r.key, title: r.title, subtitle: r.subtitle.nonEmptyOr("Resume"), imageUrl: r.posterUrl, badge: "RESUME", onOpen: { controller.openResumeItem(r) }, onQuickDownload: nil)
                }
        }

        if section == .movies {
            var list = controller.content.vodMovies.filter { mv in
                if (locked.contains(mv.categoryId) && mv.categoryId != unlocked) || hidden.contains(mv.categoryId) { return false }
                let catOk = selectedCategory == AppConstants.categoryAll
                    || (selectedCategory == AppConstants.categoryFavorites && favKeys.contains("movie_\(mv.id)"))
                    || mv.categoryId == selectedCategory
                return catOk && (q.isEmpty || mv.name.lowercased().contains(q) || mv.categoryName.lowercased().contains(q))
            }
            list = sortMovies(list)
            return list.map { mv in
                BrowserCardModel(
                    favKey: "movie_\(mv.id)",
                    title: mv.name,
                    subtitle: mv.categoryName,
                    imageUrl: mv.posterUrl,
                    badge: mv.rating.isEmpty ? "" : "★ \(mv.rating)",
                    onOpen: { controller.openMovieDetail(mv) },
                    onQuickDownload: { controller.downloadMovie(mv) }
                )
            }
        } else {
            var list = controller.content.seriesItems.filter { sr in
                if (locked.contains(sr.categoryId) && sr.categoryId != unlocked) || hidden.contains(sr.categoryId) { return false }
                let catOk = selectedCategory == AppConstants.categoryAll
                    || (selectedCategory == AppConstants.categoryFavorites && favKeys.contains("series_\(sr.id)"))
                    || sr.categoryId == selectedCategory
                return catOk && (q.isEmpty || sr.name.lowercased().contains(q) || sr.categoryName.lowercased().contains(q))
            }
            list = sortSeries(list)
            return list.map { sr in
                BrowserCardModel(
                    favKey: "series_\(sr.id)",
                    title: sr.name,
                    subtitle: sr.categoryName,
                    imageUrl: sr.coverUrl,
                    badge: sr.rating.isEmpty ? "" : "★ \(sr.rating)",
                    onOpen: { controller.openSeriesDetail(sr) },
                    onQuickDownload: nil
                )
            }
        }
    }

    var body: some View {
        let layout = controller.settings.layoutMode
        let minCardWidth: CGFloat = layout == 1 ? 102 : (layout == 2 ? 164 : 126)

        ZStack {
            GoldPalette.obsidianAmbient.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Header
                HStack(spacing: 8) {
                    Button {
                        controller.navigate(to: .home)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(GoldPalette.goldBright)
                            .padding(8)
                            .goldCard(cornerRadius: 8)
                    }

                    Text("\(section.displayTitle) (\(items.count))")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Menu {
                        ForEach(SortOrder.allCases, id: \.self) { order in
                            Button {
                                controller.setSectionSortOrder(section, order: order)
                            } label: {
                                Label(order.label, systemImage: order == sortOrder ? "checkmark" : "arrow.up.arrow.down")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 12))
                            Text(sortOrder.label)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundColor(GoldPalette.goldBright)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .goldCard(cornerRadius: 8)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color(hex: 0x0A0805))

                // Search Bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(GoldPalette.goldPrimary)
                    TextField("Search \(section.displayTitle.lowercased())...", text: Binding(
                        get: { searchQuery },
                        set: { controller.searchQueryBySection[section] = $0 }
                    ))
                    .font(.system(size: 13))
                    .foregroundColor(GoldPalette.textGoldLight)
                    .autocorrectionDisabled()
                    if !searchQuery.isEmpty {
                        Button { controller.searchQueryBySection[section] = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(GoldPalette.goldPrimary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(hex: 0x141008))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(GoldPalette.goldHairline, lineWidth: 1))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                // Category Chips Ribbon
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        catChip("All", id: AppConstants.categoryAll)
                        catChip("Favorites", id: AppConstants.categoryFavorites)
                        catChip("Recent", id: AppConstants.categoryResume)
                        ForEach(visibleCategories) { cat in
                            catChip("\(cat.name) (\(cat.count))", id: cat.id, nameForLock: cat.name)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }

                // Poster Grid
                if items.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: section == .movies ? "film" : "tv")
                            .font(.system(size: 42))
                            .foregroundColor(GoldPalette.goldPrimary.opacity(0.6))
                        Text(controller.isLoadingContent ? "Loading \(section.displayTitle)..." : "No items found")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(GoldPalette.goldBright)
                        if section == .movies && controller.content.vodMovies.isEmpty && !controller.isLoadingContent {
                            Button {
                                controller.retryLoadMovies()
                            } label: {
                                Label("Retry Load Movies", systemImage: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(GoldPalette.textOnGold)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(GoldPalette.goldSelectedPill)
                                    .clipShape(Capsule())
                            }
                        }
                        Spacer()
                    }
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: minCardWidth, maximum: minCardWidth + 52), spacing: 11)],
                            spacing: 13
                        ) {
                            ForEach(items) { card in
                                posterCard(card)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                    }
                    .refreshable {
                        controller.reloadActivePlaylist()
                    }
                }
            }
        }
    }

    private func catChip(_ label: String, id: String, nameForLock: String = "") -> some View {
        let selected = selectedCategory == id
        return Button {
            controller.selectCategoryCheckingLock(section: section, categoryId: id, categoryName: nameForLock.nonEmptyOr(label))
        } label: {
            Text(label)
                .font(.system(size: 12, weight: selected ? .bold : .medium))
                .foregroundColor(selected ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(selected ? Color.clear : GoldPalette.goldHairline, lineWidth: 0.9))
        }
    }

    private func posterCard(_ card: BrowserCardModel) -> some View {
        ZStack(alignment: .topTrailing) {
            Button(action: card.onOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        CachedAsyncImage(urlString: card.imageUrl, contentMode: .fill) {
                            ZStack {
                                GoldPalette.goldTile
                                BindaasMonogramIcon(size: 32).opacity(0.65)
                            }
                        }
                        .frame(height: 176)
                        .frame(maxWidth: .infinity)
                        .clipped()

                        LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .center, endPoint: .bottom)

                        if !card.badge.isEmpty {
                            Text(card.badge)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(GoldPalette.textOnGold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(GoldPalette.goldSelectedPill)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .padding(6)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(GoldPalette.textGoldLight)
                            .lineLimit(2)
                        Text(card.subtitle)
                            .font(.system(size: 10))
                            .foregroundColor(GoldPalette.textMuted)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 7)
                }
                .goldCard(cornerRadius: 11, background: GoldPalette.obsidianCard, borderColor: GoldPalette.goldPrimary.opacity(0.3))
            }
            .buttonStyle(GoldPressButtonStyle())

            if let dl = card.onQuickDownload {
                Button(action: dl) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(GoldPalette.goldBright)
                        .background(Color.black.opacity(0.6), in: Circle())
                }
                .padding(6)
            }
        }
    }

    private func sortMovies(_ list: [VodMovie]) -> [VodMovie] {
        switch sortOrder {
        case .added:
            return list.sorted {
                if $0.addedTimestamp != $1.addedTimestamp { return $0.addedTimestamp > $1.addedTimestamp }
                return (Int64($0.id) ?? 0) > (Int64($1.id) ?? 0)
            }
        case .default: return list
        case .number: return list.sorted { $0.num < $1.num }
        case .nameAsc: return list.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case .nameDesc: return list.sorted { $0.name.lowercased() > $1.name.lowercased() }
        case .rating: return list.sorted { (Double($0.rating) ?? 0) > (Double($1.rating) ?? 0) }
        }
    }

    private func sortSeries(_ list: [SeriesItem]) -> [SeriesItem] {
        switch sortOrder {
        case .added:
            return list.sorted {
                if $0.addedTimestamp != $1.addedTimestamp { return $0.addedTimestamp > $1.addedTimestamp }
                return (Int64($0.id) ?? 0) > (Int64($1.id) ?? 0)
            }
        case .default: return list
        case .number: return list.sorted { $0.num < $1.num }
        case .nameAsc: return list.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case .nameDesc: return list.sorted { $0.name.lowercased() > $1.name.lowercased() }
        case .rating: return list.sorted { (Double($0.rating) ?? 0) > (Double($1.rating) ?? 0) }
        }
    }
}
