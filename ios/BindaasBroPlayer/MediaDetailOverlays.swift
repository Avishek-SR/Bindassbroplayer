import SwiftUI

struct VodHeroDetailView: View {
    @EnvironmentObject private var controller: PlayerController
    let movie: VodMovie

    var body: some View {
        let rich = controller.selectedVodRichDetail?.movieId == movie.id ? controller.selectedVodRichDetail : nil
        let posterUrl = movie.posterUrl
        let backdropUrl = (rich?.backdropUrl).flatMap { $0.isEmpty ? nil : $0 } ?? movie.backdropUrl.nonEmptyOr(posterUrl)
        let plot = (rich?.plot).flatMap { $0.isEmpty ? nil : $0 } ?? movie.plot
        let genre = (rich?.genre).flatMap { $0.isEmpty ? nil : $0 } ?? movie.genre.nonEmptyOr(movie.categoryName)
        let rating = (rich?.rating).flatMap { $0.isEmpty ? nil : $0 } ?? movie.rating
        let duration = (rich?.duration).flatMap { $0.isEmpty ? nil : $0 } ?? movie.duration
        let release = (rich?.releaseDate).flatMap { $0.isEmpty ? nil : $0 } ?? movie.releaseDate
        let director = (rich?.director).flatMap { $0.isEmpty ? nil : $0 } ?? movie.director
        let castText = (rich?.castText).flatMap { $0.isEmpty ? nil : $0 } ?? movie.cast
        let added = (rich?.addedTimestamp ?? 0) > 0 ? rich!.addedTimestamp : movie.addedTimestamp
        let castMembers = resolveCast(rich?.castMembers ?? [], castText: castText, director: director)
        let isFav = controller.isFavorite("movie_\(movie.id)")
        let dlTask = controller.downloads["movie_\(movie.id)"]
        let resumeMs = controller.resumeHistory.first { $0.key == "movie_\(movie.id)" }?.positionMs ?? 0

        ZStack {
            GoldPalette.obsidianBg.ignoresSafeArea()
            CachedAsyncImage(urlString: backdropUrl, contentMode: .fill) { Color.clear }
                .opacity(0.14)
                .ignoresSafeArea()
            LinearGradient(
                colors: [Color(hex: 0x08060B, alpha: 0.45), Color(hex: 0x0B0810, alpha: 0.92), Color(hex: 0x060408)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HeroDetailHeader(
                        posterUrl: posterUrl,
                        title: movie.name,
                        year: OrderHelpers.extractDisplayYear(releaseDate: release, title: movie.name),
                        genre: genre,
                        rating: rating,
                        duration: duration,
                        dateAdded: IstTimeHelper.formatDateAdded(epochSec: added),
                        director: director,
                        isLoading: rich?.isLoading == true,
                        isFav: isFav,
                        primaryLabel: dlTask?.isCompleted == true ? "Play Offline" : "Watch Now",
                        resumeMinutes: resumeMs > 10_000 ? max(1, Int(resumeMs / 60_000)) : 0,
                        downloadLabel: dlTask?.isCompleted == true ? "Offline Ready" : (dlTask?.isActive == true ? "\(dlTask!.progressPercent)%" : "Download"),
                        onBack: { controller.dismissDetails() },
                        onWatch: { controller.playMovie(movie, resumePosMs: 0) },
                        onResume: { controller.playMovie(movie, resumePosMs: resumeMs) },
                        onFav: {
                            controller.toggleFavorite(FavoriteEntry(key: "movie_\(movie.id)", section: .movies, title: movie.name, streamUrl: movie.streamUrl, posterUrl: movie.posterUrl, itemId: movie.id))
                        },
                        onDownload: {
                            if let t = dlTask, t.isCompleted {
                                controller.playOfflineDownload(t)
                            } else if let t = dlTask, t.isActive {
                                controller.showDownloadsDialog = true
                            } else {
                                controller.downloadMovie(movie)
                            }
                        },
                        onDirectorTap: { controller.openPersonContent($0) }
                    )

                    if !plot.isEmpty {
                        Text(plot)
                            .font(.system(size: 13.5))
                            .foregroundColor(GoldPalette.textGoldLight.opacity(0.92))
                            .lineSpacing(4)
                            .padding(.horizontal, 18)
                    }

                    if !castMembers.isEmpty {
                        CastCrewGalleryView(castMembers: castMembers) { person in
                            controller.openPersonContent(person.name)
                        }
                    }
                }
                .padding(.bottom, 30)
            }
        }
    }
}

struct SeriesHeroDetailView: View {
    @EnvironmentObject private var controller: PlayerController
    let series: SeriesItem

    @State private var activeSeasonIdx = 0
    @State private var episodeSearch = ""
    @State private var reverseOrder = false

    var body: some View {
        let rich = controller.selectedSeriesRichDetail?.seriesId == series.id ? controller.selectedSeriesRichDetail : nil
        let posterUrl = series.coverUrl
        let backdropUrl = (rich?.backdropUrl).flatMap { $0.isEmpty ? nil : $0 } ?? series.backdropUrl.nonEmptyOr(posterUrl)
        let plot = (rich?.plot).flatMap { $0.isEmpty ? nil : $0 } ?? series.plot
        let genre = (rich?.genre).flatMap { $0.isEmpty ? nil : $0 } ?? series.genre.nonEmptyOr(series.categoryName)
        let rating = (rich?.rating).flatMap { $0.isEmpty ? nil : $0 } ?? series.rating
        let duration = (rich?.duration).flatMap { $0.isEmpty ? nil : $0 } ?? series.episodeRunTime
        let release = (rich?.releaseDate).flatMap { $0.isEmpty ? nil : $0 } ?? series.releaseDate
        let director = (rich?.director).flatMap { $0.isEmpty ? nil : $0 } ?? series.director
        let castText = (rich?.castText).flatMap { $0.isEmpty ? nil : $0 } ?? series.cast
        let added = (rich?.addedTimestamp ?? 0) > 0 ? rich!.addedTimestamp : series.addedTimestamp
        let castMembers = resolveCast(rich?.castMembers ?? [], castText: castText, director: director)
        let isFav = controller.isFavorite("series_\(series.id)")

        let seasons = controller.selectedSeriesSeasons
        let safeIdx = max(0, min(activeSeasonIdx, max(0, seasons.count - 1)))
        let activeSeason = seasons.indices.contains(safeIdx) ? seasons[safeIdx] : nil
        let displayedEpisodes: [SeriesEpisode] = {
            let base = episodeSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (activeSeason?.episodes ?? [])
                : seasons.flatMap(\.episodes).filter { OrderHelpers.matchesEpisodeQuery($0, query: episodeSearch) }
            return reverseOrder ? base.reversed() : base
        }()
        let firstEp = seasons.first?.episodes.first
        let totalEps = seasons.reduce(0) { $0 + $1.episodes.count }

        ZStack {
            GoldPalette.obsidianBg.ignoresSafeArea()
            CachedAsyncImage(urlString: backdropUrl, contentMode: .fill) { Color.clear }
                .opacity(0.14)
                .ignoresSafeArea()
            LinearGradient(
                colors: [Color(hex: 0x08060B, alpha: 0.45), Color(hex: 0x0B0810, alpha: 0.92), Color(hex: 0x060408)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    HeroDetailHeader(
                        posterUrl: posterUrl,
                        title: series.name,
                        year: OrderHelpers.extractDisplayYear(releaseDate: release, title: series.name),
                        genre: genre,
                        rating: rating,
                        duration: duration,
                        dateAdded: IstTimeHelper.formatDateAdded(epochSec: added),
                        director: director,
                        isLoading: controller.isLoadingSeriesDetail,
                        isFav: isFav,
                        primaryLabel: firstEp != nil ? "Watch S\(seasons.first?.seasonNum ?? 1) E\(firstEp!.episodeNum)" : "Episodes",
                        resumeMinutes: 0,
                        downloadLabel: totalEps > 0 ? "DL All (\(totalEps))" : "Download",
                        onBack: { controller.dismissDetails() },
                        onWatch: { if let ep = firstEp { controller.playEpisode(series, ep: ep) } },
                        onResume: {},
                        onFav: {
                            controller.toggleFavorite(FavoriteEntry(key: "series_\(series.id)", section: .series, title: series.name, posterUrl: series.coverUrl, itemId: series.id))
                        },
                        onDownload: {
                            if !seasons.isEmpty { controller.downloadAllSeriesEpisodes(series, seasons: seasons) }
                        },
                        onDirectorTap: { controller.openPersonContent($0) }
                    )

                    if !plot.isEmpty {
                        Text(plot)
                            .font(.system(size: 13.5))
                            .foregroundColor(GoldPalette.textGoldLight.opacity(0.92))
                            .lineSpacing(4)
                            .padding(.horizontal, 18)
                    }

                    if !castMembers.isEmpty {
                        CastCrewGalleryView(castMembers: castMembers) { person in
                            controller.openPersonContent(person.name)
                        }
                    }

                    if controller.isLoadingSeriesDetail {
                        HStack(spacing: 10) {
                            ProgressView().tint(GoldPalette.goldBright)
                            Text("Loading seasons & episodes...")
                                .font(.system(size: 13.5))
                                .foregroundColor(GoldPalette.goldBright)
                        }
                        .padding(.horizontal, 18)
                    } else if !seasons.isEmpty {
                        // Season Tabs + Download Season
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(seasons.enumerated()), id: \.offset) { idx, season in
                                    let sel = idx == safeIdx
                                    Button { activeSeasonIdx = idx } label: {
                                        Text("Season \(season.seasonNum) (\(season.episodes.count))")
                                            .font(.system(size: 12, weight: sel ? .bold : .medium))
                                            .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                                            .clipShape(Capsule())
                                    }
                                }
                                if let s = activeSeason {
                                    Button {
                                        controller.downloadSeasonEpisodes(series, seasonNum: s.seasonNum, episodes: s.episodes)
                                    } label: {
                                        Label("DL Season \(s.seasonNum)", systemImage: "arrow.down.circle")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(GoldPalette.goldBright)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .goldCard(cornerRadius: 18, background: GoldPalette.goldHeroTile)
                                    }
                                }
                            }
                            .padding(.horizontal, 18)
                        }

                        // Episode Search + Sort Order Toggle
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass").foregroundColor(GoldPalette.goldPrimary)
                                TextField("Search episode (e.g. S01E05 or title)...", text: $episodeSearch)
                                    .font(.system(size: 12.5))
                                    .foregroundColor(GoldPalette.textGoldLight)
                                if !episodeSearch.isEmpty {
                                    Button { episodeSearch = "" } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(GoldPalette.goldPrimary)
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color(hex: 0x141008))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GoldPalette.goldHairline, lineWidth: 1))

                            Button {
                                reverseOrder.toggle()
                            } label: {
                                Image(systemName: "arrow.up.arrow.down")
                                    .foregroundColor(GoldPalette.goldBright)
                                    .padding(9)
                                    .goldCard(cornerRadius: 10)
                            }
                        }
                        .padding(.horizontal, 18)

                        // Episodes List
                        ForEach(displayedEpisodes) { ep in
                            episodeRow(ep)
                        }
                    }
                }
                .padding(.bottom, 30)
            }
        }
    }

    private func episodeRow(_ ep: SeriesEpisode) -> some View {
        let dl = controller.downloads["ep_\(ep.id)"]
        let resumeMs = controller.resumeHistory.first { $0.key == "ep_\(ep.id)" }?.positionMs ?? 0
        let codeLabel = "S\(String(format: "%02d", ep.seasonNum))E\(String(format: "%02d", ep.episodeNum))"
        let dlIcon = dl?.isCompleted == true ? "checkmark.circle.fill" : (dl?.isActive == true ? "arrow.down.circle.dotted" : "arrow.down.circle")
        return HStack(spacing: 12) {
            Button {
                controller.playEpisode(series, ep: ep, resumePosMs: resumeMs)
            } label: {
                HStack(spacing: 10) {
                    Text(codeLabel)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(GoldPalette.textOnGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(GoldPalette.goldSelectedPill)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ep.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(GoldPalette.textGoldLight)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            if !ep.duration.isEmpty {
                                Text(ep.duration).font(.system(size: 11)).foregroundColor(GoldPalette.textMuted)
                            }
                            if resumeMs > 10_000 {
                                Text("Resume \(max(1, Int(resumeMs / 60_000)))m")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(GoldPalette.goldPrimary)
                            }
                        }
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            Button {
                if let t = dl, t.isCompleted {
                    controller.playOfflineDownload(t)
                } else if let t = dl, t.isActive {
                    controller.showDownloadsDialog = true
                } else {
                    controller.downloadEpisode(series, ep: ep)
                }
            } label: {
                Image(systemName: dlIcon)
                    .font(.system(size: 20))
                    .foregroundColor(dl?.isCompleted == true ? GoldPalette.liveGreen : GoldPalette.goldBright)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .goldCard(cornerRadius: 10, background: GoldPalette.obsidianCard, borderColor: GoldPalette.goldHairline)
        .padding(.horizontal, 18)
    }
}

struct PersonRelatedContentView: View {
    @EnvironmentObject private var controller: PlayerController
    let personName: String

    var body: some View {
        ZStack {
            GoldPalette.obsidianBg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        controller.selectedPersonName = nil
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Back")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(GoldPalette.goldBright)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .goldCard(cornerRadius: 8)
                    }
                    VStack(alignment: .leading) {
                        Text(personName)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(GoldPalette.goldBright)
                        Text("\(controller.personRelatedMovies.count) Movies • \(controller.personRelatedSeries.count) Series")
                            .font(.system(size: 12))
                            .foregroundColor(GoldPalette.textMuted)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if controller.isSearchingPerson {
                    VStack {
                        Spacer()
                        ProgressView().tint(GoldPalette.goldBright)
                        Text("Searching server library for \(personName)...")
                            .font(.system(size: 13.5))
                            .foregroundColor(GoldPalette.textGoldLight)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else if controller.personRelatedMovies.isEmpty && controller.personRelatedSeries.isEmpty {
                    VStack {
                        Spacer()
                        Text("No matching titles found in your active playlist.")
                            .font(.system(size: 14))
                            .foregroundColor(GoldPalette.textMuted)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if !controller.personRelatedMovies.isEmpty {
                                Text("Movies").font(.system(size: 15, weight: .bold)).foregroundColor(GoldPalette.goldPrimary).padding(.horizontal, 16)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10)], spacing: 12) {
                                    ForEach(controller.personRelatedMovies) { mv in
                                        Button { controller.openMovieDetail(mv) } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                CachedAsyncImage(urlString: mv.posterUrl) { GoldPalette.goldTile }
                                                    .frame(height: 150).clipped().clipShape(RoundedRectangle(cornerRadius: 8))
                                                Text(mv.name).font(.system(size: 11.5, weight: .semibold)).foregroundColor(GoldPalette.textGoldLight).lineLimit(2)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                            if !controller.personRelatedSeries.isEmpty {
                                Text("Series").font(.system(size: 15, weight: .bold)).foregroundColor(GoldPalette.goldPrimary).padding(.horizontal, 16)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10)], spacing: 12) {
                                    ForEach(controller.personRelatedSeries) { sr in
                                        Button { controller.openSeriesDetail(sr) } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                CachedAsyncImage(urlString: sr.coverUrl) { GoldPalette.goldTile }
                                                    .frame(height: 150).clipped().clipShape(RoundedRectangle(cornerRadius: 8))
                                                Text(sr.name).font(.system(size: 11.5, weight: .semibold)).foregroundColor(GoldPalette.textGoldLight).lineLimit(2)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                        .padding(.bottom, 26)
                    }
                }
            }
        }
    }
}

private struct HeroDetailHeader: View {
    let posterUrl: String
    let title: String
    let year: String
    let genre: String
    let rating: String
    let duration: String
    let dateAdded: String
    let director: String
    let isLoading: Bool
    let isFav: Bool
    let primaryLabel: String
    let resumeMinutes: Int
    let downloadLabel: String
    let onBack: () -> Void
    let onWatch: () -> Void
    let onResume: () -> Void
    let onFav: () -> Void
    let onDownload: () -> Void
    let onDirectorTap: (String) -> Void

    var body: some View {
        let backdropHeight: CGFloat = 172
        let posterW: CGFloat = 122
        let posterH: CGFloat = 182
        let posterStart: CGFloat = 68
        let rightStart = posterStart + posterW + 16

        ZStack(alignment: .topLeading) {
            // Top Cinematic Backdrop Banner
            ZStack {
                Color(hex: 0x130E16)
                CachedAsyncImage(urlString: posterUrl, contentMode: .fill) { Color.clear }
                    .opacity(0.55)
                LinearGradient(
                    colors: [Color.black.opacity(0.35), Color.black.opacity(0.15), Color(hex: 0x110D14, alpha: 0.94)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: backdropHeight)
            .clipped()

            // Top-left Back Circle clear of Poster
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(11)
                    .background(Color(hex: 0x1B1408, alpha: 0.85))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.65), lineWidth: 1))
            }
            .padding(.leading, 14)
            .padding(.top, 14)

            // Floating Vertical Poster Card overlapping Backdrop
            CachedAsyncImage(urlString: posterUrl, contentMode: .fill) {
                ZStack { GoldPalette.goldTile; BindaasMonogramIcon(size: 36) }
            }
            .frame(width: posterW, height: posterH)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(GoldPalette.goldPrimary, lineWidth: 1.5))
            .padding(.leading, posterStart)
            .padding(.top, 30)

            // Right Action Buttons + Title/Metadata cleanly below Backdrop
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        Button(action: onWatch) {
                            Label(primaryLabel, systemImage: "play.fill")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(GoldPalette.textOnGold)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(GoldPalette.goldSelectedPill)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(GoldPressButtonStyle())

                        if resumeMinutes > 0 {
                            Button(action: onResume) {
                                Text("Resume (\(resumeMinutes)m)")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(GoldPalette.goldBright)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .goldCard(cornerRadius: 20, background: GoldPalette.goldHeroTile)
                            }
                        }

                        Button(action: onFav) {
                            Label(isFav ? "Favorited" : "Favorite", systemImage: isFav ? "star.fill" : "star")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .goldCard(cornerRadius: 20, background: isFav ? GoldPalette.goldHeroTile : GoldPalette.goldTile)
                        }

                        Button(action: onDownload) {
                            Label(downloadLabel, systemImage: "arrow.down.circle")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .goldCard(cornerRadius: 20)
                        }

                        if isLoading {
                            ProgressView().tint(GoldPalette.goldBright).scaleEffect(0.8)
                        }
                    }
                }

                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(GoldPalette.textPrimary)
                    .lineLimit(2)

                let metaParts = [year, genre, rating.isEmpty ? "" : "★ \(rating)", duration, dateAdded.isEmpty ? "" : "Added \(dateAdded)"].filter { !$0.isEmpty }
                if !metaParts.isEmpty {
                    Text(metaParts.joined(separator: "  •  "))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(GoldPalette.goldHighlight)
                        .lineLimit(2)
                }

                if !director.isEmpty {
                    Button { onDirectorTap(director) } label: {
                        Text("Director: \(director)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(GoldPalette.goldPrimary)
                            .underline()
                    }
                }
            }
            .padding(.leading, rightStart)
            .padding(.trailing, 20)
            .padding(.top, backdropHeight + 8)
        }
        .padding(.bottom, 6)
    }
}

private struct CastCrewGalleryView: View {
    let castMembers: [CastMember]
    let onPersonTap: (CastMember) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cast & Crew")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(GoldPalette.goldBright)
                .padding(.horizontal, 18)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(castMembers) { person in
                        Button { onPersonTap(person) } label: {
                            VStack(spacing: 5) {
                                CachedAsyncImage(urlString: person.photoUrl, contentMode: .fill) {
                                    ZStack {
                                        Circle().fill(GoldPalette.goldHeroTile)
                                        Text(String(person.name.prefix(1)).uppercased())
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(GoldPalette.goldBright)
                                    }
                                }
                                .frame(width: 64, height: 64)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.6), lineWidth: 1))
                                Text(person.name)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(GoldPalette.textGoldLight)
                                    .lineLimit(1)
                                    .frame(width: 78)
                                Text(person.role)
                                    .font(.system(size: 9.5))
                                    .foregroundColor(GoldPalette.textMuted)
                                    .lineLimit(1)
                                    .frame(width: 78)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }
}

private func resolveCast(_ loaded: [CastMember], castText: String, director: String) -> [CastMember] {
    if !loaded.isEmpty { return loaded }
    var seen = Set<String>()
    var out: [CastMember] = []
    for d in director.split(whereSeparator: { ",/;|".contains($0) }) {
        let name = d.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > 1 && seen.insert(name.lowercased()).inserted {
            out.append(CastMember(name: name, role: "Director"))
        }
    }
    for c in castText.split(whereSeparator: { ",;|".contains($0) }).prefix(15) {
        let name = c.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > 1 && seen.insert(name.lowercased()).inserted {
            out.append(CastMember(name: name, role: "Cast"))
        }
    }
    return out
}
