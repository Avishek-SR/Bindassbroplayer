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

/// Exact 1:1 landscape replica of Android BrowserScreen.kt
struct BrowserView: View {
    @EnvironmentObject private var controller: PlayerController
    let section: MediaSection

    @FocusState private var searchFocused: Bool
    @State private var isReordering = false

    private var selectedCategory: String {
        controller.selectedCategoryBySection[section] ?? AppConstants.categoryAll
    }

    private var searchQuery: String {
        controller.searchQueryBySection[section] ?? ""
    }

    private var sortOrder: SortOrder {
        controller.sortOrderBySection[section] ?? (section == .live ? .default : .added)
    }

    private var rawCategories: [MediaCategory] {
        switch section {
        case .live: return controller.content.liveCategories
        case .movies: return controller.content.vodCategories
        case .series: return controller.content.seriesCategories
        }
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
        switch section {
        case .live: return controller.settings.hiddenLiveCategoryIds
        case .movies: return controller.settings.hiddenVodCategoryIds
        case .series: return controller.settings.hiddenSeriesCategoryIds
        }
    }

    private var visibleCategories: [MediaCategory] {
        let customOrder: [String] = {
            switch section {
            case .live: return controller.customOrders.liveCategoryOrder
            case .movies: return controller.customOrders.vodCategoryOrder
            case .series: return controller.customOrders.seriesCategoryOrder
            }
        }()
        let filtered = rawCategories.filter { cat in
            !hiddenIds.contains(cat.id) && !(controller.settings.parentalHideAdultCategories && lockedCatIds.contains(cat.id))
        }
        return OrderHelpers.applyCustomCategoryOrder(filtered, orderedIds: customOrder)
    }

    private var sectionResumeCount: Int {
        controller.resumeHistory.filter {
            $0.section == section && !ParentalHelper.isItemLocked(categoryId: "", categoryName: $0.subtitle, itemName: $0.title, settings: controller.settings, parentalUnlocked: controller.parentalUnlocked)
        }.count
    }

    private var totalCount: Int {
        let locked = lockedCatIds
        let hidden = hiddenIds
        switch section {
        case .live: return controller.content.liveChannels.filter { !locked.contains($0.categoryId) && !hidden.contains($0.categoryId) }.count
        case .movies: return controller.content.vodMovies.filter { !locked.contains($0.categoryId) && !hidden.contains($0.categoryId) }.count
        case .series: return controller.content.seriesItems.filter { !locked.contains($0.categoryId) && !hidden.contains($0.categoryId) }.count
        }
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
                    onQuickDownload: { controller.openSeriesDetail(sr) }
                )
            }
        }
    }

    private var selectedCatLabel: String {
        switch selectedCategory {
        case AppConstants.categoryResume: return "Resume to watch (\(items.count))"
        case AppConstants.categoryAll: return "All (\(items.count))"
        case AppConstants.categoryFavorites: return "Favorites (\(items.count))"
        default:
            let name = rawCategories.first { $0.id == selectedCategory }?.name ?? selectedCategory
            return "\(name) (\(items.count))"
        }
    }

    var body: some View {
        let layout = controller.settings.layoutMode
        let minCardWidth: CGFloat = layout == 1 ? 98 : (layout == 2 ? 156 : 120)

        GeometryReader { geo in
            let compact = geo.size.width < 740
            let sidebarWidth: CGFloat = compact ? 196 : 240

            ZStack {
                GoldPalette.obsidianAmbient.ignoresSafeArea()

                VStack(spacing: 0) {
                    topNavBar(compact: compact)

                    HStack(spacing: 0) {
                        leftSidebar(width: sidebarWidth)

                        // Right Content Grid
                        VStack(spacing: 10) {
                            HStack {
                                Button {
                                    let orders = SortOrder.allCases
                                    let nextIdx = ((orders.firstIndex(of: sortOrder) ?? 0) + 1) % orders.count
                                    controller.setSectionSortOrder(section, order: orders[nextIdx])
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.up.arrow.down")
                                            .font(.system(size: 12, weight: .bold))
                                        Text(sortOrder.label)
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundColor(GoldPalette.goldBright)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .goldCard(cornerRadius: 8, background: GoldPalette.goldTile)
                                }

                                Spacer()

                                Text(selectedCatLabel)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(GoldPalette.goldBright)
                                    .lineLimit(1)
                            }

                            if items.isEmpty {
                                emptyState
                            } else {
                                ScrollView {
                                    LazyVGrid(
                                        columns: [GridItem(.adaptive(minimum: minCardWidth, maximum: minCardWidth + 46), spacing: 11)],
                                        spacing: 12
                                    ) {
                                        ForEach(items) { card in
                                            posterCard(card)
                                        }
                                    }
                                    .padding(.bottom, 20)
                                }
                                .refreshable {
                                    controller.reloadActivePlaylist()
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    private func topNavBar(compact: Bool) -> some View {
        let activeDlCount = controller.downloads.values.filter(\.isActive).count
        let totalDlCount = controller.downloads.count

        return HStack(spacing: 8) {
            HStack(spacing: 4) {
                topNavTab("Home", active: false) { controller.navigate(to: .home) }
                tabDivider
                topNavTab("Live", active: section == .live) { controller.navigate(to: .browser(.live)) }
                tabDivider
                topNavTab("Movies", active: section == .movies) { controller.navigate(to: .browser(.movies)) }
                tabDivider
                topNavTab("Series", active: section == .series) { controller.navigate(to: .browser(.series)) }
            }

            // Golden Search Pill
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundColor(GoldPalette.goldBright)
                TextField("Search...", text: Binding(
                    get: { searchQuery },
                    set: { controller.searchQueryBySection[section] = $0 }
                ))
                .focused($searchFocused)
                .font(.system(size: 12))
                .foregroundColor(GoldPalette.textGoldLight)
                .autocorrectionDisabled()
                if !searchQuery.isEmpty {
                    Button { controller.searchQueryBySection[section] = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(GoldPalette.goldBright)
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: 230)
            .frame(height: 34)
            .background(Color(hex: 0x141008))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(GoldPalette.goldPrimary.opacity(0.65), lineWidth: 1.2))

            Spacer(minLength: 4)

            Button {
                controller.showDownloadsDialog = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 12, weight: .bold))
                    Text(
                        activeDlCount > 0 ? "DL (\(activeDlCount))"
                        : (compact ? (totalDlCount > 0 ? "DL (\(totalDlCount))" : "DL")
                           : (totalDlCount > 0 ? "Downloads (\(totalDlCount))" : "Downloads"))
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundColor(activeDlCount > 0 ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(activeDlCount > 0 ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(GoldPalette.goldPrimary.opacity(0.35), lineWidth: 0.9))
            }

            if !compact {
                BindaasBrandLogo(compact: true)
            }
        }
        .padding(.horizontal, compact ? 10 : 16)
        .frame(height: 50)
        .background(Color(hex: 0x0A0805))
        .overlay(Rectangle().stroke(GoldPalette.goldHairline, lineWidth: 1))
    }

    private func topNavTab(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12.5, weight: active ? .bold : .medium))
                .foregroundColor(active ? GoldPalette.goldBright : GoldPalette.textGoldLight.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
        }
    }

    private var tabDivider: some View {
        Rectangle()
            .fill(GoldPalette.goldHairline)
            .frame(width: 1, height: 16)
    }

    private func leftSidebar(width: CGFloat) -> some View {
        let favCount = controller.favorites.filter { $0.section == section }.count

        return VStack(spacing: 8) {
            Group {
                if section == .movies {
                    GoldMoviesIcon(size: 52)
                } else {
                    GoldSeriesIcon(size: 52)
                }
            }
            .padding(.top, 4)

            HStack(spacing: 6) {
                Button {
                    controller.navigate(to: .home)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                        Text("Back").font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundColor(GoldPalette.textGoldLight)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .goldCard(cornerRadius: 6, background: GoldPalette.goldTile, borderWidth: 0)
                }

                Button {
                    searchFocused = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .bold))
                        Text("Search").font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundColor(GoldPalette.textGoldLight)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .goldCard(cornerRadius: 6, background: GoldPalette.goldTile, borderWidth: 0)
                }
            }

            List {
                sidebarRow("Resume to watch", count: sectionResumeCount, selected: selectedCategory == AppConstants.categoryResume) {
                    controller.selectCategoryCheckingLock(section: section, categoryId: AppConstants.categoryResume, categoryName: "Resume to watch")
                }
                sidebarRow("All", count: totalCount, selected: selectedCategory == AppConstants.categoryAll) {
                    controller.selectCategoryCheckingLock(section: section, categoryId: AppConstants.categoryAll, categoryName: "All")
                }
                sidebarRow("Favorites", count: favCount, selected: selectedCategory == AppConstants.categoryFavorites) {
                    controller.selectCategoryCheckingLock(section: section, categoryId: AppConstants.categoryFavorites, categoryName: "Favorites")
                }
                ForEach(visibleCategories) { cat in
                    sidebarRow(cat.name, count: cat.count, selected: selectedCategory == cat.id) {
                        controller.selectCategoryCheckingLock(section: section, categoryId: cat.id, categoryName: cat.name)
                    }
                }
                .onMove { from, to in
                    var list = visibleCategories
                    list.move(fromOffsets: from, toOffset: to)
                    controller.saveCustomCategoryOrder(section: section, orderedIds: list.map(\.id))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(isReordering ? .active : .inactive))

            Button {
                isReordering.toggle()
            } label: {
                Text(isReordering ? "Done Reordering" : "Move Categories")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isReordering ? GoldPalette.textOnGold : GoldPalette.goldPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(isReordering ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(10)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(GoldPalette.obsidianSidebar)
        .overlay(Rectangle().stroke(GoldPalette.goldHairline, lineWidth: 1))
    }

    private func sidebarRow(_ label: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 12, weight: selected ? .bold : .medium))
                    .foregroundColor(selected ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(selected ? GoldPalette.textOnGold : GoldPalette.goldPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            if section == .movies { GoldMoviesIcon(size: 48) } else { GoldSeriesIcon(size: 48) }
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
        .frame(maxWidth: .infinity)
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
                        .frame(height: 168)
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
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(GoldPalette.textGoldLight)
                            .lineLimit(2)
                        Text(card.subtitle)
                            .font(.system(size: 9.5))
                            .foregroundColor(GoldPalette.textMuted)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                }
                .goldCard(cornerRadius: 11, background: GoldPalette.obsidianCard, borderColor: GoldPalette.goldPrimary.opacity(0.3))
            }
            .buttonStyle(GoldPressButtonStyle())

            if let dl = card.onQuickDownload {
                Button(action: dl) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 19))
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
