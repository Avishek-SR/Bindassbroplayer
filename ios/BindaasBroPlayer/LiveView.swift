import SwiftUI

struct LiveView: View {
    @EnvironmentObject private var controller: PlayerController

    @State private var showSearchBar = false
    @State private var aspectMode: VideoAspectMode = .fit
    @State private var portraitPaneTab: Int = 0 // 0 Channels, 1 Categories, 2 EPG
    @State private var isReordering = false
    @State private var nowEpochSec: Int64 = IstTimeHelper.nowEpochSec()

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

    var body: some View {
        let engine = controller.livePlayerEngine

        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x0A0908), Color(hex: 0x14110B), Color(hex: 0x1A150D)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .ignoresSafeArea()

                if controller.isLiveFullscreen {
                    fullscreenLiveSurface(engine: engine)
                } else {
                    VStack(spacing: 0) {
                        headerStrip
                        if showSearchBar { searchBar }
                        Rectangle().fill(GoldPalette.goldHairline).frame(height: 1)

                        if isLandscape {
                            HStack(spacing: 0) {
                                // Categories
                                categoryListView
                                    .frame(width: geo.size.width * 0.22)
                                Rectangle().fill(GoldPalette.goldHairline).frame(width: 1)
                                // Channels
                                channelListView
                                    .frame(width: geo.size.width * 0.30)
                                Rectangle().fill(GoldPalette.goldHairline).frame(width: 1)
                                // Right Player + EPG
                                VStack(spacing: 8) {
                                    previewPlayerBox(engine: engine)
                                        .aspectRatio(16/9, contentMode: .fit)
                                        .padding(.horizontal, 8)
                                        .padding(.top, 6)
                                    epgPanel
                                        .padding(.horizontal, 10)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color(hex: 0x100D08))
                            }
                        } else {
                            // Portrait iPhone Layout: Sticky 16:9 Live Preview + Segmented Picker + List
                            VStack(spacing: 8) {
                                previewPlayerBox(engine: engine)
                                    .aspectRatio(16/9, contentMode: .fit)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 8)

                                if let ch = activeChannel {
                                    HStack {
                                        Text("\(ch.num). \(ch.name)")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(GoldPalette.goldBright)
                                            .lineLimit(1)
                                        Spacer()
                                        let isFav = controller.isFavorite("live_\(ch.id)")
                                        Button {
                                            controller.toggleFavorite(FavoriteEntry(key: "live_\(ch.id)", section: .live, title: ch.name, streamUrl: ch.streamUrl, posterUrl: ch.logoUrl, itemId: ch.id))
                                        } label: {
                                            Image(systemName: isFav ? "star.fill" : "star")
                                                .foregroundColor(GoldPalette.goldBright)
                                                .padding(6)
                                                .goldCard(cornerRadius: 8)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                }

                                // Segmented Control for Portrait
                                HStack(spacing: 6) {
                                    portraitTabBtn("Channels (\(visibleChannels.count))", index: 0)
                                    portraitTabBtn("Categories", index: 1)
                                    portraitTabBtn("EPG Guide", index: 2)
                                }
                                .padding(.horizontal, 10)

                                Group {
                                    if portraitPaneTab == 0 {
                                        channelListView
                                    } else if portraitPaneTab == 1 {
                                        categoryListView
                                    } else {
                                        epgPanel
                                            .padding(.horizontal, 12)
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            aspectMode = VideoAspectMode(rawValue: controller.settings.aspectMode) ?? .fit
            if let ch = activeChannel {
                loadPreview(ch, engine: engine)
            }
        }
        .onChange(of: activeChannel?.id) { newId in
            guard let id = newId,
                  let ch = controller.content.liveChannels.first(where: { $0.id == id }) else { return }
            loadPreview(ch, engine: engine)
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
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(8)
                    .goldCard(cornerRadius: 8)
            }

            Circle().fill(GoldPalette.liveGreen).frame(width: 7, height: 7)
            Text(activeCategoryTitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(GoldPalette.goldBright)
                .lineLimit(1)

            Spacer()

            Button {
                isReordering.toggle()
            } label: {
                Text(isReordering ? "Done" : "Reorder")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isReordering ? GoldPalette.textOnGold : GoldPalette.goldBright)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(isReordering ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Button {
                showSearchBar.toggle()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(7)
                    .goldCard(cornerRadius: 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(hex: 0x070608))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(GoldPalette.goldBright)
            TextField("Search categories or channels...", text: Binding(
                get: { searchQuery },
                set: { controller.searchQueryBySection[.live] = $0 }
            ))
            .font(.system(size: 13))
            .foregroundColor(GoldPalette.textGoldLight)
            .autocorrectionDisabled()
            if !searchQuery.isEmpty {
                Button {
                    controller.searchQueryBySection[.live] = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(GoldPalette.goldPrimary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(hex: 0x120E07))
        .overlay(Rectangle().stroke(GoldPalette.goldPrimary.opacity(0.4), lineWidth: 1))
    }

    private var activeCategoryTitle: String {
        switch selectedCategory {
        case AppConstants.categoryAll: return "ALL CHANNELS (\(visibleChannels.count))"
        case AppConstants.categoryFavorites: return "FAVORITES (\(visibleChannels.count))"
        case AppConstants.categoryResume: return "RECENT (\(visibleChannels.count))"
        default:
            let name = controller.content.liveCategories.first { $0.id == selectedCategory }?.name.uppercased() ?? "LIVE TV"
            return "\(name) (\(visibleChannels.count))"
        }
    }

    private func portraitTabBtn(_ label: String, index: Int) -> some View {
        let selected = portraitPaneTab == index
        return Button {
            portraitPaneTab = index
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(selected ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selected ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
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
                portraitPaneTab = 0
            }
            categoryRow("FAVORITES", count: favCount, selected: selectedCategory == AppConstants.categoryFavorites) {
                controller.selectCategoryCheckingLock(section: .live, categoryId: AppConstants.categoryFavorites, categoryName: "FAVORITES")
                portraitPaneTab = 0
            }
            categoryRow("RECENT", count: recCount, selected: selectedCategory == AppConstants.categoryResume) {
                controller.selectCategoryCheckingLock(section: .live, categoryId: AppConstants.categoryResume, categoryName: "RECENT")
                portraitPaneTab = 0
            }
            ForEach(filteredCategories) { cat in
                categoryRow(cat.name.uppercased(), count: cat.count, selected: selectedCategory == cat.id) {
                    controller.selectCategoryCheckingLock(section: .live, categoryId: cat.id, categoryName: cat.name)
                    portraitPaneTab = 0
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
        Button(action: action) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: selected ? .bold : .regular))
                    .foregroundColor(selected ? GoldPalette.goldBright : GoldPalette.textGoldLight)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11.5, weight: selected ? .bold : .regular))
                    .foregroundColor(selected ? GoldPalette.goldBright : GoldPalette.textMuted)
                if selected {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(GoldPalette.goldBright)
                        .frame(width: 3, height: 14)
                }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(selected ? Color(hex: 0x241B0B) : Color.clear)
        .listRowSeparatorTint(GoldPalette.goldHairline.opacity(0.4))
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
                                    .font(.system(size: 11.5, weight: isActive ? .bold : .regular, design: .monospaced))
                                    .foregroundColor(isActive ? GoldPalette.goldBright : GoldPalette.textMuted)
                                    .frame(width: 32, alignment: .leading)

                                ZStack {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color(hex: 0x0A0805))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(GoldPalette.goldHairline, lineWidth: 0.7))
                                    CachedAsyncImage(urlString: ch.logoUrl, contentMode: .fit) {
                                        Text("B")
                                            .font(.system(size: 11, weight: .heavy))
                                            .foregroundColor(GoldPalette.goldPrimary.opacity(0.75))
                                    }
                                    .padding(2)
                                }
                                .frame(width: 26, height: 26)

                                Text(ch.name)
                                    .font(.system(size: 13, weight: isActive ? .bold : .regular))
                                    .foregroundColor(isActive ? GoldPalette.goldBright : GoldPalette.textGoldLight)
                                    .lineLimit(1)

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
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                controller.toggleFavorite(FavoriteEntry(key: "live_\(ch.id)", section: .live, title: ch.name, streamUrl: ch.streamUrl, posterUrl: ch.logoUrl, itemId: ch.id))
                            } label: {
                                Label(isFav ? "Unfav" : "Fav", systemImage: isFav ? "star.slash" : "star.fill")
                            }
                            .tint(GoldPalette.goldPrimary)
                        }
                        .listRowBackground(isActive ? Color(hex: 0x261C0B) : Color.clear)
                        .listRowSeparatorTint(GoldPalette.goldHairline.opacity(0.4))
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

    private func previewPlayerBox(engine: AvPlayerEngine) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black
            if activeChannel != nil {
                AvPlayerSurfaceView(player: engine.player, aspectMode: .fit) { layer in
                    engine.attachPipLayer(layer)
                    engine.setAutoPip(controller.settings.pipAutoEnter)
                }
                .onTapGesture {
                    if let ch = activeChannel {
                        controller.openLiveChannel(ch, queue: visibleChannels)
                    }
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
                        ProgressView()
                            .tint(GoldPalette.goldBright)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    Button {
                        if let ch = activeChannel {
                            controller.openLiveChannel(ch, queue: visibleChannels)
                        }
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
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(GoldPalette.goldPrimary.opacity(0.6), lineWidth: 0.8))
                    }
                    .padding(8)
                }
            } else {
                Text("Select a channel to watch live")
                    .font(.system(size: 13))
                    .foregroundColor(GoldPalette.textMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(GoldPalette.goldPrimary.opacity(0.65), lineWidth: 1.2)
        )
    }

    private func fullscreenLiveSurface(engine: AvPlayerEngine) -> some View {
        let ch = activeChannel
        let q = visibleChannels
        let qIdx = ch.flatMap { c in q.firstIndex(where: { $0.id == c.id }) } ?? 0
        return ZStack {
            Color.black.ignoresSafeArea()
            AvPlayerSurfaceView(player: engine.player, aspectMode: aspectMode) { layer in
                engine.attachPipLayer(layer)
            }
            .ignoresSafeArea()

            FullscreenPlayerHudOverlay(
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
                    controller.loadChannelEpg(nextCh)
                    loadPreview(nextCh, engine: engine)
                },
                onExitFullscreen: { controller.isLiveFullscreen = false }
            )
        }
    }

    private var epgPanel: some View {
        let upcoming = controller.epgPrograms.filter { IstTimeHelper.isUpcomingOrLive($0, nowSec: nowEpochSec) }
        let list = upcoming.isEmpty ? controller.epgPrograms : upcoming

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("INDIA TIME EPG GUIDE (\(list.count))")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(GoldPalette.goldPrimary)
                Spacer()
                Text(IstTimeHelper.formatCurrentIstClock(use24Hour: controller.settings.use24HourTime))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(GoldPalette.goldPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .goldCard(cornerRadius: 6, background: GoldPalette.goldTile, borderColor: GoldPalette.goldHairline)
            }

            if controller.isLoadingEpg {
                Text("Loading India-Time EPG...")
                    .font(.system(size: 12))
                    .foregroundColor(GoldPalette.goldPrimary)
                    .padding(.vertical, 12)
                Spacer()
            } else if list.isEmpty {
                Text("No EPG schedule returned for this channel")
                    .font(.system(size: 12))
                    .foregroundColor(GoldPalette.textMuted)
                    .padding(.vertical, 12)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(list.prefix(18)) { prog in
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
                                        .font(.system(size: 12, weight: isNow ? .bold : .medium))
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
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .goldCard(
                                cornerRadius: 7,
                                background: isNow ? GoldPalette.goldHeroTile : GoldPalette.goldTile,
                                borderColor: isNow ? GoldPalette.goldBright : GoldPalette.goldHairline,
                                borderWidth: 0.8
                            )
                        }
                    }
                }
            }
        }
    }

    private func loadPreview(_ ch: LiveChannel, engine: AvPlayerEngine) {
        let preferredUrl: String
        let fallbackUrl: String
        if controller.settings.xtreamLiveFormat == "m3u8" && ch.streamUrl.lowercased().hasSuffix(".ts") {
            preferredUrl = OrderHelpers.toggleLiveExtension(ch.streamUrl)
            fallbackUrl = ch.streamUrl
        } else {
            preferredUrl = ch.streamUrl
            fallbackUrl = OrderHelpers.toggleLiveExtension(ch.streamUrl)
        }
        engine.load(
            urlString: preferredUrl,
            fallback: fallbackUrl,
            isLive: true,
            settings: controller.settings
        )
        controller.loadChannelEpg(ch)
    }
}
