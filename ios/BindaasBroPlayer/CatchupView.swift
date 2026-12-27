import SwiftUI

struct CatchupView: View {
    @EnvironmentObject private var controller: PlayerController

    @State private var searchQuery = ""
    @State private var selectedDayIdx = 0
    private let days = IstTimeHelper.last7IstDays()

    private var catchupChannels: [LiveChannel] {
        let locked = ParentalHelper.computeLockedCategoryIds(
            categories: controller.content.liveCategories,
            settings: controller.settings,
            parentalUnlocked: controller.parentalUnlocked
        )
        let hidden = controller.settings.hiddenLiveCategoryIds
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return controller.content.liveChannels.filter { ch in
            (ch.tvArchive || ch.tvArchiveDurationDays > 0)
                && !locked.contains(ch.categoryId)
                && !hidden.contains(ch.categoryId)
                && (q.isEmpty || ch.name.lowercased().contains(q) || ch.categoryName.lowercased().contains(q))
        }
    }

    private var activeChannel: LiveChannel? {
        if let id = controller.selectedLiveChannelId,
           let m = catchupChannels.first(where: { $0.id == id }) {
            return m
        }
        return catchupChannels.first
    }

    var body: some View {
        let nowSec = IstTimeHelper.nowEpochSec()
        let grouped = Dictionary(grouping: controller.epgPrograms.filter { IstTimeHelper.isPastCatchup($0, nowSec: nowSec) }) {
            IstTimeHelper.istDayKey(epochSec: $0.startEpoch)
        }
        let selectedKey = days.indices.contains(selectedDayIdx) ? days[selectedDayIdx].dayKey : ""
        let dayPrograms: [EpgProgram] = {
            let list = grouped[selectedKey] ?? []
            return selectedDayIdx == 0 ? list.sorted { $0.startEpoch > $1.startEpoch } : list.sorted { $0.startEpoch < $1.startEpoch }
        }()

        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                GoldPalette.obsidianAmbient.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Header
                    HStack(spacing: 8) {
                        Button {
                            controller.navigate(to: .home)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                Text("Home")
                            }
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(GoldPalette.goldBright)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .goldCard(cornerRadius: 8)
                        }

                        Text("7-Day Catchup (\(catchupChannels.count))")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(GoldPalette.goldBright)
                            .lineLimit(1)

                        Spacer()

                        Text(IstTimeHelper.formatCurrentIstClock(use24Hour: controller.settings.use24HourTime))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(GoldPalette.goldPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .goldCard(cornerRadius: 8, background: GoldPalette.goldTile, borderColor: GoldPalette.goldHairline)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color(hex: 0x0A0805))

                    // Search Bar
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundColor(GoldPalette.goldPrimary)
                        TextField("Search catchup channels...", text: $searchQuery)
                            .font(.system(size: 13))
                            .foregroundColor(GoldPalette.textGoldLight)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: 0x141008))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    if catchupChannels.isEmpty {
                        emptyState
                    } else if isLandscape {
                        HStack(spacing: 0) {
                            channelList.frame(width: geo.size.width * 0.36)
                            Rectangle().fill(GoldPalette.goldHairline).frame(width: 1)
                            programsPane(grouped: grouped, dayPrograms: dayPrograms)
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(catchupChannels) { ch in
                                        let sel = activeChannel?.id == ch.id
                                        Button {
                                            controller.loadChannelEpg(ch)
                                        } label: {
                                            Text(ch.name)
                                                .font(.system(size: 12, weight: sel ? .bold : .medium))
                                                .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 7)
                                                .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                                                .clipShape(Capsule())
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                            }
                            programsPane(grouped: grouped, dayPrograms: dayPrograms)
                        }
                    }
                }
            }
        }
        .onAppear {
            if let ch = activeChannel { controller.loadChannelEpg(ch) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 46))
                .foregroundColor(GoldPalette.goldPrimary.opacity(0.65))
            Text(controller.activePlaylist == nil ? "No Active Playlist" : "No Catchup-Enabled Channels Found")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(GoldPalette.goldBright)
            Text("Refresh your Xtream playlist if your server supports tv_archive catchup.")
                .font(.system(size: 13))
                .foregroundColor(GoldPalette.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button {
                controller.reloadActivePlaylist()
            } label: {
                Label("Refresh Playlist", systemImage: "arrow.clockwise")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GoldPalette.textOnGold)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(GoldPalette.goldSelectedPill)
                    .clipShape(Capsule())
            }
            Spacer()
        }
    }

    private var channelList: some View {
        List(catchupChannels) { ch in
            let sel = activeChannel?.id == ch.id
            Button {
                controller.loadChannelEpg(ch)
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x0A0805))
                        CachedAsyncImage(urlString: ch.logoUrl, contentMode: .fit) {
                            Text("B").font(.system(size: 11, weight: .heavy)).foregroundColor(GoldPalette.goldPrimary)
                        }
                        .padding(2)
                    }
                    .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.name)
                            .font(.system(size: 13, weight: sel ? .bold : .medium))
                            .foregroundColor(sel ? GoldPalette.goldBright : GoldPalette.textGoldLight)
                            .lineLimit(1)
                        Text(ch.categoryName)
                            .font(.system(size: 10))
                            .foregroundColor(GoldPalette.textMuted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(ch.tvArchiveDurationDays > 0 ? "\(ch.tvArchiveDurationDays)D" : "REC")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.goldBright)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
            }
            .listRowBackground(sel ? Color(hex: 0x281F0C) : Color.clear)
            .listRowSeparatorTint(GoldPalette.goldHairline.opacity(0.4))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color(hex: 0x0C0A07))
    }

    private func programsPane(grouped: [String: [EpgProgram]], dayPrograms: [EpgProgram]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let ch = activeChannel {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ch.num). \(ch.name)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                        .lineLimit(1)
                    let daysLbl = ch.tvArchiveDurationDays > 0 ? "\(ch.tvArchiveDurationDays) days archive" : "TV Archive"
                    Text("\(ch.categoryName) • \(daysLbl) (India Time IST)")
                        .font(.system(size: 11.5))
                        .foregroundColor(GoldPalette.textMuted)
                }
                .padding(.horizontal, 14)
            }

            // 7-day selector ribbon
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(days.enumerated()), id: \.offset) { idx, day in
                        let cnt = grouped[day.dayKey]?.count ?? 0
                        let sel = idx == selectedDayIdx
                        Button {
                            selectedDayIdx = idx
                        } label: {
                            Text(cnt > 0 ? "\(day.label) (\(cnt))" : day.label)
                                .font(.system(size: 12, weight: sel ? .bold : .medium))
                                .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            if controller.isLoadingEpg {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView().tint(GoldPalette.goldBright)
                    Text("Loading 7-day India-time archive...")
                        .font(.system(size: 13))
                        .foregroundColor(GoldPalette.textGoldLight)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if dayPrograms.isEmpty {
                VStack {
                    Spacer()
                    Text("No past catchup programs returned for \(days[selectedDayIdx].label)")
                        .font(.system(size: 13))
                        .foregroundColor(GoldPalette.textMuted)
                        .multilineTextAlignment(.center)
                        .padding()
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(dayPrograms) { prog in
                            let sTime = IstTimeHelper.formatIstTime(epochSec: prog.startEpoch, rawFallback: prog.start, use24Hour: controller.settings.use24HourTime)
                            let eTime = IstTimeHelper.formatIstTime(epochSec: prog.stopEpoch, rawFallback: prog.end, use24Hour: controller.settings.use24HourTime)
                            let dur = IstTimeHelper.formatDurationMins(startEpoch: prog.startEpoch, stopEpoch: prog.stopEpoch)

                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(dur.isEmpty ? "\(sTime) - \(eTime)" : "\(sTime) - \(eTime) • \(dur)")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(GoldPalette.goldPrimary)
                                    Text(prog.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(GoldPalette.goldBright)
                                        .lineLimit(1)
                                    if !prog.description.isEmpty {
                                        Text(prog.description)
                                            .font(.system(size: 11))
                                            .foregroundColor(GoldPalette.textMuted)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                if let ch = activeChannel {
                                    Button {
                                        controller.playCatchupProgram(channel: ch, program: prog, fromCatchupScreen: true)
                                    } label: {
                                        Label("Watch", systemImage: "play.fill")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(GoldPalette.textOnGold)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(GoldPalette.goldSelectedPill)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .goldCard(cornerRadius: 10, background: GoldPalette.obsidianCard, borderColor: GoldPalette.goldHairline)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 20)
                }
            }
        }
        .padding(.top, 10)
    }
}
