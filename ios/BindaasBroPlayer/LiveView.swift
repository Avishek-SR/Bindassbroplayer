import SwiftUI

/// Exact 1:1 landscape replica of Android LiveScreen.kt
struct LiveView: View {
    @EnvironmentObject private var controller: PlayerController

    @State private var showSearchBar = false
    @State private var aspectMode: VideoAspectMode = .fit
    @State private var isReordering = false
    @State private var nowEpochSec: Int64 = IstTimeHelper.nowEpochSec()
    @State private var previewLoadTask: Task<Void, Never>?
    @State private var lastScheduledChannelId: String = ""
    @State private var previewFrame: CGRect = .zero
    @State private var hoveredChannelId: String?
    @State private var hoveredCategory: String?
    @State private var isPreviewHovered: Bool = false
    @State private var showPreviewBanner: Bool = false
    @State private var previewBannerTask: Task<Void, Never>?

    private var selectedCategory: String {
        controller.selectedCategoryBySection[.live] ?? AppConstants.categoryAll
    }

    private var searchQuery: String {
        controller.searchQueryBySection[.live] ?? ""
    }

    private var lockedCatIds: Set<String> {
        ParentalHelper.computeLockedCategoryIds(
            categories: controller.content.liveCategories,
            settings: controller.settings,
            parentalUnlocked: controller.parentalUnlocked
        )
    }

    private var unlockedSelectedCatId: String? {
        if controller.parentalUnlocked || controller.unlockedAdultCategoryKey == "\(MediaSection.live.rawValue):\(selectedCategory)" {
            return selectedCategory
        }
        return nil
    }

    private var filteredCategories: [MediaCategory] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hidden = controller.settings.hiddenLiveCategoryIds
        let locked = lockedCatIds
        let filtered = controller.content.liveCategories.filter { cat in
            !hidden.contains(cat.id)
                && !(controller.settings.parentalHideAdultCategories && locked.contains(cat.id))
                && (q.isEmpty || cat.name.lowercased().contains(q))
        }
        return OrderHelpers.applyCustomCategoryOrder(filtered, orderedIds: controller.customOrders.liveCategoryOrder)
    }

    private var visibleChannels: [LiveChannel] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hidden = controller.settings.hiddenLiveCategoryIds
        let locked = lockedCatIds
        let unlocked = unlockedSelectedCatId
        let favKeys = Set(controller.favorites.map(\.key))
        let resumeKeys = Set(controller.resumeHistory.filter { $0.section == .live }.map(\.key))

        let filtered = controller.content.liveChannels.filter { ch in
            if (locked.contains(ch.categoryId) && ch.categoryId != unlocked) || hidden.contains(ch.categoryId) {
                return false
            }
            let catOk: Bool
            switch selectedCategory {
            case AppConstants.categoryAll: catOk = true
            case AppConstants.categoryFavorites: catOk = favKeys.contains("live_\(ch.id)")
            case AppConstants.categoryResume: catOk = resumeKeys.contains("live_\(ch.id)")
            default: catOk = ch.categoryId == selectedCategory
            }
            return catOk && (q.isEmpty || ch.name.lowercased().contains(q) || "\(ch.num)".contains(q))
        }

        switch controller.settings.liveChannelSort {
        case 1: return filtered.sorted { $0.num < $1.num }
        case 2: return filtered.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case 3: return filtered.sorted { $0.name.lowercased() > $1.name.lowercased() }
        default:
            let customIds = controller.customOrders.liveChannelOrders[selectedCategory] ?? []
            return OrderHelpers.applyCustomChannelOrder(filtered, orderedIds: customIds)
        }
    }

    private var activeChannel: LiveChannel? {
        let locked = lockedCatIds
        let unlocked = unlockedSelectedCatId
        if let id = controller.selectedLiveChannelId,
           let match = controller.content.liveChannels.first(where: { $0.id == id && (!locked.contains($0.categoryId) || $0.categoryId == unlocked) }) {
            return match
        }
        return visibleChannels.first
    }

    private var headerTitleText: String {
        let name: String = {
            switch selectedCategory {
            case AppConstants.categoryAll: return "ALL CHANNELS"
            case AppConstants.categoryFavorites: return "FAVORITES"
            case AppConstants.categoryResume: return "RECENTLY WATCHED"
            default:
                return controller.content.liveCategories.first { $0.id == selectedCategory }?.name.uppercased() ?? "LIVE TV"
            }
        }()
        let pos: Int = {
            switch selectedCategory {
            case AppConstants.categoryAll, AppConstants.categoryFavorites, AppConstants.categoryResume: return 0
            default: return max(0, (filteredCategories.firstIndex { $0.id == selectedCategory } ?? -1) + 1)
            }
        }()
        return pos > 0 ? "\(name) (\(visibleChannels.count) / \(pos))" : "\(name) (\(visibleChannels.count) / \(filteredCategories.count))"
    }

    var body: some View {
        let engine = controller.livePlayerEngine

        GeometryReader { geo in
            let leftW = geo.size.width * 0.52 // Android weight 1.04 / 2.0
            let catW = leftW * 0.43           // Android weight 0.43
            let chW = leftW * 0.57            // Android weight 0.57

            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x0A0908), Color(hex: 0x14110B), Color(hex: 0x1A150D)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .ignoresSafeArea()

                // Dual-column Live Browser remains mounted (just hidden when fullscreen) so List scroll & state survive.
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        // LEFT HALF (1.04): Header Strip + Search Bar + Dual Columns
                        VStack(spacing: 0) {
                            headerStrip
                            if showSearchBar { searchBar }
                            Rectangle().fill(GoldPalette.goldHairline).frame(height: 1)
                            HStack(spacing: 0) {
                                categoryListView.frame(width: catW)
                                Rectangle().fill(GoldPalette.goldHairline).frame(width: 1)
                                channelListView.frame(width: max(1, chW - 1))
                            }
                        }
                        .frame(width: leftW)

                        Rectangle().fill(GoldPalette.goldHairline).frame(width: 1)

                        // RIGHT HALF (0.96): Top 16:9 Player Slot + Metallic Divider + IST EPG + Favorite / Live Tv Search
                        VStack(spacing: 0) {
                            previewPlayerSlot
                                .aspectRatio(16/9, contentMode: .fit)
                                .padding(.horizontal, 8)
                                .padding(.top, 6)
                                .padding(.bottom, 4)

                            Rectangle()
                                .fill(GoldPalette.goldMetallic)
                                .frame(height: 1.5)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)

                            epgPanel
                                .padding(.horizontal, 12)
                                .frame(maxHeight: .infinity)

                            bottomRightActionRow
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(hex: 0x100D08))
                    }

                    // Exact Android Bottom Helper Footer
                    HStack {
                        Text("Hold & Drag Up/Down to Reorder Categories & Channels (Auto-Saved)")
                            .font(.system(size: 10.5))
                            .foregroundColor(GoldPalette.textMuted)
                            .lineLimit(1)
                        Spacer(minLength: 10)
                        Button {
                            isReordering.toggle()
                        } label: {
                            Text(isReordering ? "Done" : "Reorder")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                        }
                        Spacer().frame(width: 10)
                        Text("Bindaas Bro Player • Gold")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(GoldPalette.goldPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Color(hex: 0x070608))
                    .overlay(Rectangle().stroke(GoldPalette.goldHairline, lineWidth: 0.5))
                }
                .opacity(controller.isLiveFullscreen ? 0 : 1)
                .allowsHitTesting(!controller.isLiveFullscreen)

                if controller.isLiveFullscreen {
                    Color.black.ignoresSafeArea()
                }

                // SINGLE persistent player surface across preview <-> fullscreen (zero teardown or buffer loss).
                if activeChannel != nil {
                    let hasSlot = previewFrame.width > 10 && previewFrame.height > 10
                    let targetW = controller.isLiveFullscreen ? geo.size.width : (hasSlot ? previewFrame.width : 1)
                    let targetH = controller.isLiveFullscreen ? geo.size.height : (hasSlot ? previewFrame.height : 1)
                    let targetX = controller.isLiveFullscreen ? geo.size.width / 2 : (hasSlot ? previewFrame.midX : -500)
                    let targetY = controller.isLiveFullscreen ? geo.size.height / 2 : (hasSlot ? previewFrame.midY : -500)

                    AvPlayerSurfaceView(engine: engine, aspectMode: controller.isLiveFullscreen ? aspectMode : .fit)
                        .frame(width: targetW, height: targetH)
                        .clipShape(RoundedRectangle(cornerRadius: controller.isLiveFullscreen ? 0 : 12, style: .continuous))
                        .position(x: targetX, y: targetY)
                        .opacity((controller.isLiveFullscreen || hasSlot) ? 1 : 0)
                        .allowsHitTesting(false)
                }

                if controller.isLiveFullscreen {
                    fullscreenLiveHudOverlay(engine: engine)
                } else if activeChannel != nil, previewFrame.width > 10, previewFrame.height > 10 {
                    previewOverlayControls(engine: engine)
                        .frame(width: previewFrame.width, height: previewFrame.height)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(GoldPalette.goldPrimary.opacity(0.65), lineWidth: 1.2)
                        )
                        .position(x: previewFrame.midX, y: previewFrame.midY)
                }
            }
            .coordinateSpace(name: "liveRoot")
            .onPreferenceChange(LivePreviewFrameKey.self) { frame in
                if frame.width > 1 && frame.height > 1 {
                    previewFrame = frame
                }
            }
        }
        .onAppear {
            aspectMode = VideoAspectMode(rawValue: controller.settings.aspectMode) ?? .fit
            if let ch = activeChannel { loadPreview(ch, engine: engine, immediate: true) }
        }
        .onDisappear {
            previewLoadTask?.cancel()
            previewLoadTask = nil
            previewBannerTask?.cancel()
            previewBannerTask = nil
        }
        .onChange(of: activeChannel?.id) { newId in
            guard let id = newId,
                  id != lastScheduledChannelId,
                  let ch = controller.content.liveChannels.first(where: { $0.id == id }) else { return }
            loadPreview(ch, engine: engine, immediate: false)
        }
        .task {
            while !Task.isCancelled {
                nowEpochSec = IstTimeHelper.nowEpochSec()
                try? await Task.sleep(nanoseconds: 25_000_000_000)
            }
        }
    }

    private var headerStrip: some View {
        HStack(spacing: 8) {
            Button {
                controller.navigate(to: .home)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(6)
                    .goldCard(cornerRadius: 8, borderWidth: 0.8)
            }
            Circle().fill(GoldPalette.liveGreen).frame(width: 7, height: 7)
            MarqueeText(
                text: headerTitleText,
                font: .system(size: 12.5, weight: .bold),
                color: GoldPalette.goldBright
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            BindaasBrandLogo(compact: true)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Color(hex: 0x070608))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundColor(GoldPalette.goldBright)
            TextField("Search categories or channels...", text: Binding(
                get: { searchQuery },
                set: { controller.searchQueryBySection[.live] = $0 }
            ))
            .font(.system(size: 12.5))
            .foregroundColor(GoldPalette.textGoldLight)
            .autocorrectionDisabled()
            Button {
                controller.searchQueryBySection[.live] = ""
                showSearchBar = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(GoldPalette.goldBright)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(hex: 0x120E07))
        .overlay(Rectangle().stroke(GoldPalette.goldPrimary.opacity(0.5), lineWidth: 1))
    }

    private var categoryListView: some View {
        let favCount = controller.favorites.filter { $0.section == .live }.count
        let recCount = controller.resumeHistory.filter { $0.section == .live }.count
        let locked = lockedCatIds
        let hidden = controller.settings.hiddenLiveCategoryIds
        let safeAll = controller.content.liveChannels.filter { !locked.contains($0.categoryId) && !hidden.contains($0.categoryId) }.count

        return List {
            categoryRow("ALL", count: safeAll, selected: selectedCategory == AppConstants.categoryAll) {
                controller.selectCategoryCheckingLock(section: .live, categoryId: AppConstants.categoryAll, categoryName: "ALL")
            }
            categoryRow("FAVORITES", count: favCount, selected: selectedCategory == AppConstants.categoryFavorites) {
                controller.selectCategoryCheckingLock(section: .live, categoryId: AppConstants.categoryFavorites, categoryName: "FAVORITES")
            }
            categoryRow("RECENT", count: recCount, selected: selectedCategory == AppConstants.categoryResume) {
                controller.selectCategoryCheckingLock(section: .live, categoryId: AppConstants.categoryResume, categoryName: "RECENT")
            }
            ForEach(filteredCategories) { cat in
                categoryRow(cat.name.uppercased(), count: cat.count, selected: selectedCategory == cat.id) {
                    controller.selectCategoryCheckingLock(section: .live, categoryId: cat.id, categoryName: cat.name)
                }
            }
            .onMove { from, to in
                var list = filteredCategories
                list.move(fromOffsets: from, toOffset: to)
                controller.saveCustomCategoryOrder(section: .live, orderedIds: list.map(\.id))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color(hex: 0x0C0A08))
        .environment(\.editMode, .constant(isReordering ? .active : .inactive))
    }

    private func categoryRow(_ label: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        let isHovered = hoveredCategory == label
        return Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 11.5, weight: (selected || isHovered) ? .bold : .regular))
                    .foregroundColor(selected ? GoldPalette.goldBright : (isHovered ? GoldPalette.goldLight : GoldPalette.textGoldLight))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Text("\(count)")
                    .font(.system(size: 11.5, weight: selected ? .bold : .regular))
                    .foregroundColor(selected ? GoldPalette.goldBright : GoldPalette.textMuted)
                if selected {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(GoldPalette.goldBright)
                        .frame(width: 3, height: 16)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .onHover { hovering in
            hoveredCategory = hovering ? label : (hoveredCategory == label ? nil : hoveredCategory)
        }
        .help(label)
        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 8))
        .listRowBackground(selected ? Color(hex: 0x1F1709) : (isHovered ? Color(hex: 0x19140A) : Color.clear))
        .listRowSeparatorTint(GoldPalette.goldHairline.opacity(0.3))
    }

    private var channelListView: some View {
        Group {
            if visibleChannels.isEmpty {
                VStack {
                    Spacer()
                    Text(controller.activePlaylist == nil ? "Load playlist first" : "No channels")
                        .font(.system(size: 13))
                        .foregroundColor(GoldPalette.textMuted)
                    Spacer()
                }
            } else {
                List {
                    ForEach(visibleChannels) { ch in
                        let isActive = activeChannel?.id == ch.id
                        let isHovered = hoveredChannelId == ch.id
                        let isFav = controller.isFavorite("live_\(ch.id)")
                        Button {
                            if isActive {
                                controller.openLiveChannel(ch, queue: visibleChannels)
                            } else {
                                controller.loadChannelEpg(ch)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(ch.num)")
                                    .font(.system(size: 11.5, weight: isActive ? .bold : .regular))
                                    .foregroundColor(isActive ? GoldPalette.goldBright : GoldPalette.textMuted)
                                    .frame(minWidth: 34, alignment: .leading)
                                    .lineLimit(1)

                                ZStack {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color(hex: 0x0A0805))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(GoldPalette.goldHairline, lineWidth: 0.6))
                                    CachedAsyncImage(urlString: ch.logoUrl, contentMode: .fit) {
                                        Text("B")
                                            .font(.system(size: 11, weight: .heavy))
                                            .foregroundColor(GoldPalette.goldPrimary.opacity(0.72))
                                    }
                                    .padding(2)
                                }
                                .frame(width: 26, height: 26)

                                Text(ch.name)
                                    .font(.system(size: 12.5, weight: (isActive || isHovered) ? .bold : .regular))
                                    .foregroundColor(isActive ? GoldPalette.goldBright : (isHovered ? GoldPalette.goldLight : GoldPalette.textGoldLight))
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)

                                Spacer(minLength: 4)

                                if ch.tvArchive {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 11))
                                        .foregroundColor(GoldPalette.goldPrimary)
                                }
                                if isFav {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(GoldPalette.goldBright)
                                }
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .onHover { hovering in
                            hoveredChannelId = hovering ? ch.id : (hoveredChannelId == ch.id ? nil : hoveredChannelId)
                        }
                        .help("\(ch.num). \(ch.name)")
                        .swipeActions(edge: .trailing) {
                            Button {
                                controller.toggleFavorite(FavoriteEntry(key: "live_\(ch.id)", section: .live, title: ch.name, streamUrl: ch.streamUrl, posterUrl: ch.logoUrl, itemId: ch.id))
                            } label: {
                                Label(isFav ? "Unfav" : "Fav", systemImage: isFav ? "star.slash" : "star.fill")
                            }
                            .tint(GoldPalette.goldPrimary)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                        .listRowBackground(isActive ? Color(hex: 0x221A0B) : (isHovered ? Color(hex: 0x1A140B) : Color.clear))
                        .listRowSeparatorTint(GoldPalette.goldHairline.opacity(0.3))
                    }
                    .onMove { from, to in
                        var list = visibleChannels
                        list.move(fromOffsets: from, toOffset: to)
                        controller.saveCustomChannelOrder(categoryKey: selectedCategory, orderedIds: list.map(\.id))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color(hex: 0x110E09))
                .environment(\.editMode, .constant(isReordering ? .active : .inactive))
            }
        }
    }

    private var bottomRightActionRow: some View {
        HStack {
            if let ch = activeChannel {
                let isFav = controller.isFavorite("live_\(ch.id)")
                Button {
                    controller.toggleFavorite(FavoriteEntry(key: "live_\(ch.id)", section: .live, title: ch.name, streamUrl: ch.streamUrl, posterUrl: ch.logoUrl, itemId: ch.id))
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isFav ? "star.fill" : "star")
                            .font(.system(size: 13))
                        Text(isFav ? "Favorited" : "Favorite")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(isFav ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(isFav ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
            Spacer()
            Button {
                showSearchBar.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                    Text("Live Tv Search")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(GoldPalette.goldBright)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .goldCard(cornerRadius: 8, background: GoldPalette.goldTile)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var previewPlayerSlot: some View {
        ZStack {
            Color.black
            if activeChannel == nil {
                Text("Select a channel to watch live")
                    .font(.system(size: 13))
                    .foregroundColor(GoldPalette.textMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(GoldPalette.goldPrimary.opacity(0.65), lineWidth: 1.2))
        .background(
            GeometryReader { pGeo in
                Color.clear.preference(key: LivePreviewFrameKey.self, value: pGeo.frame(in: .named("liveRoot")))
            }
        )
    }

    private func previewOverlayControls(engine: AvPlayerEngine) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    if let ch = activeChannel { controller.openLiveChannel(ch, queue: visibleChannels) }
                }

            if let ch = activeChannel,
               (isPreviewHovered || showPreviewBanner || engine.isBuffering),
               engine.errorText.isEmpty {
                VStack {
                    HStack(spacing: 8) {
                        Text("#\(ch.num)")
                            .font(.system(size: 10.5, weight: .heavy))
                            .foregroundColor(GoldPalette.textOnGold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(GoldPalette.goldBright)
                            .clipShape(Capsule())
                        Text(ch.name)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(GoldPalette.goldBright)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if !ch.categoryName.isEmpty {
                            Text(ch.categoryName)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(GoldPalette.textGoldLight)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.76))
                    .overlay(Rectangle().fill(GoldPalette.goldPrimary.opacity(0.45)).frame(height: 0.8), alignment: .bottom)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if !engine.errorText.isEmpty {
                GoldNoSignalOverlay(
                    channelTitle: activeChannel?.name ?? "",
                    detailText: engine.errorText,
                    hasFallback: !engine.fallbackUrl.isEmpty,
                    compactMode: true,
                    onRetry: { engine.retry(settings: controller.settings) },
                    onSwitchFormat: { engine.switchFormat(settings: controller.settings) }
                )
            } else {
                if engine.isBuffering {
                    ProgressView().tint(GoldPalette.goldBright).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                Button {
                    if let ch = activeChannel { controller.openLiveChannel(ch, queue: visibleChannels) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .bold))
                        Text("Fullscreen")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.68))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(GoldPalette.goldPrimary.opacity(0.6), lineWidth: 0.8))
                }
                .padding(8)
            }
        }
        .onHover { hovering in
            isPreviewHovered = hovering
        }
    }

    private func fullscreenLiveHudOverlay(engine: AvPlayerEngine) -> some View {
        let ch = activeChannel
        let q = visibleChannels
        let qIdx = ch.flatMap { c in q.firstIndex(where: { $0.id == c.id }) } ?? 0
        return FullscreenPlayerHudOverlay(
            title: ch?.name ?? "Live TV",
            subtitle: ch?.categoryName ?? "Live Stream",
            isLive: true,
            favKey: ch.map { "live_\($0.id)" } ?? "live_preview",
            posterUrl: ch?.logoUrl ?? "",
            section: .live,
            channelQueue: q,
            currentQueueIndex: qIdx,
            engine: engine,
            aspectMode: aspectMode,
            onToggleAspect: {
                aspectMode = VideoAspectMode(rawValue: (aspectMode.rawValue + 1) % 3) ?? .fit
            },
            onZapChannel: { delta in
                guard !q.isEmpty else { return }
                let nextIdx = ((qIdx + delta) % q.count + q.count) % q.count
                let nextCh = q[nextIdx]
                controller.selectedLiveChannelId = nextCh.id
                controller.loadChannelEpg(nextCh)
                loadPreview(nextCh, engine: engine, immediate: true)
            },
            onExitFullscreen: { controller.isLiveFullscreen = false }
        )
    }

    private var epgPanel: some View {
        let upcoming = controller.epgPrograms.filter { IstTimeHelper.isUpcomingOrLive($0, nowSec: nowEpochSec) }
        let list = upcoming.isEmpty ? controller.epgPrograms : upcoming

        return VStack(alignment: .leading, spacing: 5) {
            if let ch = activeChannel {
                HStack(alignment: .top, spacing: 8) {
                    Text("\(ch.num). \(ch.name)")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(IstTimeHelper.formatCurrentIstClock(use24Hour: controller.settings.use24HourTime))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(GoldPalette.goldPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .goldCard(cornerRadius: 6, background: GoldPalette.goldTile, borderColor: GoldPalette.goldHairline)
                }

                Text("INDIA TIME EPG GUIDE (\(list.count))")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(GoldPalette.goldPrimary)

                if controller.isLoadingEpg {
                    Text("Loading India-Time EPG...")
                        .font(.system(size: 12))
                        .foregroundColor(GoldPalette.goldPrimary)
                    Spacer()
                } else if list.isEmpty {
                    Text("No EPG schedule returned for this channel")
                        .font(.system(size: 12))
                        .foregroundColor(GoldPalette.textMuted)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            ForEach(list.prefix(16)) { prog in
                                let isNow = IstTimeHelper.isNowPlaying(prog, nowSec: nowEpochSec)
                                let s = IstTimeHelper.formatIstTime(epochSec: prog.startEpoch, rawFallback: prog.start, use24Hour: controller.settings.use24HourTime)
                                let e = IstTimeHelper.formatIstTime(epochSec: prog.stopEpoch, rawFallback: prog.end, use24Hour: controller.settings.use24HourTime)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        if isNow {
                                            Text("NOW")
                                                .font(.system(size: 9, weight: .heavy))
                                                .foregroundColor(GoldPalette.textOnGold)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(GoldPalette.goldSelectedPill)
                                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                        }
                                        Text(e.isEmpty ? s : "\(s) - \(e)")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(GoldPalette.goldPrimary)
                                        Text(prog.title)
                                            .font(.system(size: 11.5, weight: isNow ? .bold : .medium))
                                            .foregroundColor(GoldPalette.textGoldLight)
                                            .lineLimit(1)
                                    }
                                    if isNow {
                                        let p = IstTimeHelper.programProgress(prog, nowSec: nowEpochSec)
                                        GeometryReader { bar in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(GoldPalette.goldHairline)
                                                Capsule().fill(GoldPalette.goldSelectedPill)
                                                    .frame(width: bar.size.width * CGFloat(p))
                                            }
                                        }
                                        .frame(height: 3)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .goldCard(
                                    cornerRadius: 7,
                                    background: isNow ? Color(hex: 0x221909) : Color(hex: 0x110D07, alpha: 0.55),
                                    borderColor: isNow ? GoldPalette.goldBright : GoldPalette.goldHairline,
                                    borderWidth: 0.7
                                )
                            }
                        }
                    }
                }
            } else {
                Spacer()
            }
        }
    }

    private func triggerPreviewBanner() {
        previewBannerTask?.cancel()
        showPreviewBanner = true
        previewBannerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            showPreviewBanner = false
        }
    }

    private func loadPreview(_ ch: LiveChannel, engine: AvPlayerEngine, immediate: Bool = false) {
        lastScheduledChannelId = ch.id
        let resolved = OrderHelpers.resolveLiveUrls(
            streamUrl: ch.streamUrl,
            preferredFormat: controller.settings.xtreamLiveFormat
        )
        if controller.selectedLiveChannelId != ch.id {
            controller.loadChannelEpg(ch)
        }
        triggerPreviewBanner()

        let alreadySame = (engine.currentUrl == resolved.primary || (!resolved.fallback.isEmpty && engine.currentUrl == resolved.fallback)) && engine.hasActiveItem
        if alreadySame && engine.errorText.isEmpty {
            previewLoadTask?.cancel()
            engine.play()
            return
        }

        previewLoadTask?.cancel()
        if immediate {
            engine.load(urlString: resolved.primary, fallback: resolved.fallback, isLive: true, settings: controller.settings)
        } else {
            // Brief 120ms debounce prevents rapid category/channel zapping from flooding single-connection IPTV panels.
            engine.prepareForChannelSwitch()
            let settingsSnapshot = controller.settings
            previewLoadTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                engine.load(urlString: resolved.primary, fallback: resolved.fallback, isLive: true, settings: settingsSnapshot)
            }
        }
    }
}

private struct LivePreviewFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 1 && next.height > 1 {
            value = next
        }
    }
}
