import Foundation

private actor CastPhotoCache {
    private var storage: [String: String] = [:]
    func get(_ key: String) -> String? { storage[key] }
    func set(_ key: String, value: String) { storage[key] = value }
}

public final class IptvRepository: @unchecked Sendable {
    private let castPhotoCache = CastPhotoCache()

    public init() {}

    public func verifyPlaylist(_ draft: SavedPlaylist, settings: AppSettings) async -> SavedPlaylist {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if draft.type == .localM3u && !draft.rawM3uText.isEmpty {
            let parsed = M3uParser.parseM3uContent(draft.rawM3uText)
            let total = parsed.liveChannels.count + parsed.vodMovies.count + parsed.seriesItems.count
            var copy = draft
            copy.status = total > 0 ? "Active" : "Empty M3U"
            copy.expiryDate = "Unlimited"
            copy.channelsCount = parsed.liveChannels.count
            copy.moviesCount = parsed.vodMovies.count
            copy.seriesCount = parsed.seriesItems.count
            copy.isWorking = total > 0
            copy.lastCheckedAt = nowMs
            return copy
        }

        if let xt = resolveXtream(draft) {
            let encUser = xt.username.urlQueryEncoded
            let encPass = xt.password.urlQueryEncoded
            let endpoints = [
                "\(xt.serverUrl)/player_api.php?username=\(encUser)&password=\(encPass)",
                "\(xt.serverUrl)/panel_api.php?username=\(encUser)&password=\(encPass)"
            ]
            for ep in endpoints {
                if let (code, body) = try? await NetworkClient.fetchString(urlString: ep, settings: settings, maxBytes: 2 * 1024 * 1024),
                   (200...299).contains(code),
                   body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"),
                   let root = PanelApiClient.parseJsonObject(body),
                   let ui = root["user_info"] as? [String: Any] {
                    let authVal = jsonString(ui["auth"])
                    let rawStatus = jsonString(ui["status"]).nonEmptyOr(authVal == "1" ? "Active" : "Invalid")
                    let expSec = jsonInt64(ui["exp_date"]).flatMap { $0 > 0 ? $0 : nil }
                    let nowSec = Int64(Date().timeIntervalSince1970)
                    let isExpired = rawStatus.caseInsensitiveCompare("expired") == .orderedSame || (expSec != nil && expSec! < nowSec)
                    let isBanned = rawStatus.caseInsensitiveCompare("banned") == .orderedSame || rawStatus.caseInsensitiveCompare("disabled") == .orderedSame
                    let isAuthZero = authVal == "0"
                    let working = !isExpired && !isBanned && !isAuthZero && (rawStatus.caseInsensitiveCompare("active") == .orderedSame || authVal == "1")

                    let expiryFormatted: String
                    if let ts = expSec {
                        let fmt = DateFormatter()
                        fmt.locale = Locale(identifier: "en_US_POSIX")
                        fmt.dateFormat = "yyyy-MM-dd"
                        expiryFormatted = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
                    } else {
                        expiryFormatted = "Unlimited"
                    }

                    let si = root["server_info"] as? [String: Any]
                    let serverTz = jsonString(si?["timezone"]).nonEmptyOr("UTC")
                    let liveFmt = settings.xtreamLiveFormat.nonEmptyOr("m3u8")

                    var updated = draft
                    updated.type = .xtream
                    updated.serverUrl = xt.serverUrl
                    updated.username = jsonString(ui["username"]).nonEmptyOr(xt.username)
                    updated.password = jsonString(ui["password"]).nonEmptyOr(xt.password)
                    updated.m3uUrl = draft.m3uUrl.nonEmptyOr("\(xt.serverUrl)/get.php?username=\(xt.username)&password=\(xt.password)&type=m3u_plus&output=\(liveFmt)")
                    updated.status = isExpired ? "Expired" : rawStatus
                    updated.expiryDate = expiryFormatted
                    updated.expTimestamp = expSec
                    updated.activeCons = jsonInt(ui["active_cons"])
                    updated.maxCons = jsonInt(ui["max_connections"])
                    updated.isTrial = jsonBool(ui["is_trial"])
                    updated.isWorking = working
                    updated.serverTimezone = serverTz
                    updated.lastCheckedAt = nowMs
                    return updated
                }
            }
        }

        let targetUrl = draft.effectiveExportUrl(liveFormat: settings.xtreamLiveFormat)
        guard !targetUrl.isEmpty else {
            var copy = draft
            copy.status = "Invalid URL"
            copy.isWorking = false
            copy.lastCheckedAt = nowMs
            return copy
        }

        do {
            let (code, head) = try await NetworkClient.probeHead(urlString: targetUrl, settings: settings)
            let upper = head.uppercased()
            let isM3u = (200...299).contains(code) && (
                upper.contains("#EXTM3U") || upper.contains("#EXTINF") || upper.contains("#EXT-X-")
            )
            var copy = draft
            copy.status = isM3u ? "Working M3U" : "HTTP \(code)"
            copy.expiryDate = draft.expiryDate.nonEmptyOr("Unlimited")
            copy.isWorking = isM3u
            copy.lastCheckedAt = nowMs
            return copy
        } catch {
            var copy = draft
            copy.status = String(error.localizedDescription.prefix(36)).nonEmptyOr("Offline")
            copy.isWorking = false
            copy.lastCheckedAt = nowMs
            return copy
        }
    }

    public func batchImportWorkingM3us(
        rawTextOrUrls: String,
        settings: AppSettings,
        verifyEach: Bool,
        onProgress: @Sendable (Int, Int, Int) -> Void
    ) async -> [SavedPlaylist] {
        let urls = M3uParser.extractUrlsFromMessyText(rawTextOrUrls)
        guard !urls.isEmpty else { return [] }

        var results: [(Int, SavedPlaylist)] = []
        var doneCount = 0
        var workingCount = 0
        let batchSize = 6
        let total = urls.count

        for start in stride(from: 0, to: total, by: batchSize) {
            let end = min(start + batchSize, total)
            let slice = Array(start..<end)
            let chunk = await withTaskGroup(of: (Int, SavedPlaylist).self) { group in
                for idx in slice {
                    let url = urls[idx]
                    group.addTask {
                        let xt = M3uParser.extractXtreamFromUrl(url)
                        let hostLabel = URL(string: url)?.host ?? "Server \(idx + 1)"
                        let label = (xt != nil && !xt!.username.isEmpty) ? "\(hostLabel) (\(xt!.username))" : hostLabel
                        let draft = SavedPlaylist(
                            name: label,
                            type: xt != nil ? .xtream : .m3uUrl,
                            m3uUrl: url,
                            serverUrl: xt?.serverUrl ?? "",
                            username: xt?.username ?? "",
                            password: xt?.password ?? ""
                        )
                        if verifyEach {
                            let verified = await self.verifyPlaylist(draft, settings: settings)
                            return (idx, verified)
                        } else {
                            var saved = draft
                            saved.status = "Saved"
                            saved.isWorking = true
                            return (idx, saved)
                        }
                    }
                }
                var out: [(Int, SavedPlaylist)] = []
                for await pair in group {
                    out.append(pair)
                }
                return out
            }
            for item in chunk {
                doneCount += 1
                if item.1.isWorking { workingCount += 1 }
                results.append(item)
                onProgress(doneCount, total, workingCount)
            }
        }
        return results.sorted { $0.0 < $1.0 }.map(\.1).filter(\.isWorking)
    }

    public func loadFullContent(playlist: SavedPlaylist, settings: AppSettings) async throws -> LoadedPlaylistContent {
        if playlist.type == .localM3u && !playlist.rawM3uText.isEmpty {
            return M3uParser.parseM3uContent(playlist.rawM3uText)
        }

        if let xt = resolveXtream(playlist) {
            if let xtreamContent = try? await loadXtreamContent(xt: xt, settings: settings), !xtreamContent.isEmpty {
                return xtreamContent
            }
        }

        let url = playlist.effectiveExportUrl(liveFormat: settings.xtreamLiveFormat)
        let (code, body) = try await NetworkClient.fetchString(urlString: url, settings: settings, maxBytes: 48 * 1024 * 1024)
        guard (200...299).contains(code), !body.isEmpty else {
            throw NSError(domain: "Bindaas", code: code, userInfo: [NSLocalizedDescriptionKey: "Failed to download playlist (HTTP \(code))"])
        }
        return M3uParser.parseM3uContent(body)
    }

    public func loadVodSectionOnly(playlist: SavedPlaylist, settings: AppSettings) async -> ([MediaCategory], [VodMovie]) {
        guard let xt = resolveXtream(playlist) else { return ([], []) }
        let u = xt.username.urlQueryEncoded
        let p = xt.password.urlQueryEncoded
        let apiBase = "\(xt.serverUrl)/player_api.php?username=\(u)&password=\(p)"

        let rawCats = await fetchCategories(url: "\(apiBase)&action=get_vod_categories", settings: settings)
        let catMap = Dictionary(uniqueKeysWithValues: rawCats.map { ($0.id, $0.name) })
        var movies = await fetchVodMovies(url: "\(apiBase)&action=get_vod_streams", settings: settings, xt: xt, catMap: catMap)
        if movies.isEmpty && !rawCats.isEmpty {
            movies = await fetchVodMoviesByCategory(apiBase: apiBase, vodCats: rawCats, xt: xt, settings: settings)
        }
        let counts = Dictionary(grouping: movies, by: \.categoryId).mapValues(\.count)
        return (attachCounts(cats: rawCats, counts: counts), movies)
    }

    private func loadXtreamContent(xt: ExtractedXtream, settings: AppSettings) async throws -> LoadedPlaylistContent {
        let u = xt.username.urlQueryEncoded
        let p = xt.password.urlQueryEncoded
        let apiBase = "\(xt.serverUrl)/player_api.php?username=\(u)&password=\(p)"
        let liveExt = settings.xtreamLiveFormat.nonEmptyOr("m3u8")

        // Throttled 2-by-2 so IPTV panels don't rate-limit (HTTP 429)
        async let liveCatsTask = fetchCategories(url: "\(apiBase)&action=get_live_categories", settings: settings)
        async let vodCatsTask = fetchCategories(url: "\(apiBase)&action=get_vod_categories", settings: settings)
        let (rawLiveCats, rawVodCats) = await (liveCatsTask, vodCatsTask)
        let rawSeriesCats = await fetchCategories(url: "\(apiBase)&action=get_series_categories", settings: settings)

        let liveCatMap = Dictionary(uniqueKeysWithValues: rawLiveCats.map { ($0.id, $0.name) })
        let vodCatMap = Dictionary(uniqueKeysWithValues: rawVodCats.map { ($0.id, $0.name) })
        let seriesCatMap = Dictionary(uniqueKeysWithValues: rawSeriesCats.map { ($0.id, $0.name) })

        async let liveTask = fetchLiveChannels(url: "\(apiBase)&action=get_live_streams", settings: settings, xt: xt, liveExt: liveExt, catMap: liveCatMap)
        async let vodTask = fetchVodMovies(url: "\(apiBase)&action=get_vod_streams", settings: settings, xt: xt, catMap: vodCatMap)
        let (liveChannels, fetchedVod) = await (liveTask, vodTask)
        let seriesItems = await fetchSeriesItems(url: "\(apiBase)&action=get_series", settings: settings, catMap: seriesCatMap)

        var vodMovies = fetchedVod
        if vodMovies.isEmpty && !rawVodCats.isEmpty {
            vodMovies = await fetchVodMoviesByCategory(apiBase: apiBase, vodCats: rawVodCats, xt: xt, settings: settings)
        }

        let liveCounts = Dictionary(grouping: liveChannels, by: \.categoryId).mapValues(\.count)
        let vodCounts = Dictionary(grouping: vodMovies, by: \.categoryId).mapValues(\.count)
        let seriesCounts = Dictionary(grouping: seriesItems, by: \.categoryId).mapValues(\.count)

        return LoadedPlaylistContent(
            liveCategories: attachCounts(cats: rawLiveCats, counts: liveCounts),
            liveChannels: liveChannels,
            vodCategories: attachCounts(cats: rawVodCats, counts: vodCounts),
            vodMovies: vodMovies,
            seriesCategories: attachCounts(cats: rawSeriesCats, counts: seriesCounts),
            seriesItems: seriesItems,
            isXtreamBacked: true
        )
    }

    private func fetchVodMoviesByCategory(apiBase: String, vodCats: [MediaCategory], xt: ExtractedXtream, settings: AppSettings) async -> [VodMovie] {
        let catMap = Dictionary(uniqueKeysWithValues: vodCats.map { ($0.id, $0.name) })
        let subset = Array(vodCats.prefix(30))
        var seen = Set<String>()
        var collected: [VodMovie] = []
        for start in stride(from: 0, to: subset.count, by: 3) {
            let end = min(start + 3, subset.count)
            let batch = await withTaskGroup(of: [VodMovie].self) { group in
                for cat in subset[start..<end] {
                    group.addTask {
                        let cid = cat.id.urlQueryEncoded
                        return await self.fetchVodMovies(url: "\(apiBase)&action=get_vod_streams&category_id=\(cid)", settings: settings, xt: xt, catMap: catMap)
                    }
                }
                var out: [VodMovie] = []
                for await list in group { out.append(contentsOf: list) }
                return out
            }
            for mv in batch where seen.insert(mv.id).inserted {
                collected.append(mv)
            }
        }
        return collected
    }

    public func loadVodDetail(playlist: SavedPlaylist, movie: VodMovie, settings: AppSettings) async -> VodRichDetail {
        var plot = movie.plot
        var genre = movie.genre
        var cast = movie.cast
        var director = movie.director
        var release = movie.releaseDate
        var duration = movie.duration
        var rating = movie.rating
        var backdrop = movie.backdropUrl
        var addedTs = movie.addedTimestamp
        var structuredCast: [CastMember] = []

        if let xt = resolveXtream(playlist) {
            let u = xt.username.urlQueryEncoded
            let p = xt.password.urlQueryEncoded
            let vid = movie.id.urlQueryEncoded
            let url = "\(xt.serverUrl)/player_api.php?username=\(u)&password=\(p)&action=get_vod_info&vod_id=\(vid)"
            if let (code, body) = try? await NetworkClient.fetchString(urlString: url, settings: settings, maxBytes: 2 * 1024 * 1024),
               (200...299).contains(code),
               let root = PanelApiClient.parseJsonObject(body) {
                if let info = root["info"] as? [String: Any] {
                    plot = firstStr(info, ["plot", "description", "overview"]).nonEmptyOr(plot)
                    genre = firstStr(info, ["genre", "genres"]).nonEmptyOr(genre)
                    director = firstStr(info, ["director"]).nonEmptyOr(director)
                    release = firstStr(info, ["releasedate", "releaseDate", "release_date"]).nonEmptyOr(release)
                    duration = formatDurationText(rawDur: firstStr(info, ["duration"]), rawSecs: firstStr(info, ["duration_secs"])).nonEmptyOr(duration)
                    let r = firstStr(info, ["rating", "rating_5based"])
                    if !r.isEmpty && r != "0" { rating = r }
                    backdrop = extractBackdrop(info).nonEmptyOr(backdrop)
                    let rawCast = firstStr(info, ["cast", "actors"])
                    if !rawCast.isEmpty { cast = rawCast }
                    extractStructuredCast(info["cast"], defaultRole: "Cast", out: &structuredCast)
                    extractStructuredCast(info["actors"], defaultRole: "Cast", out: &structuredCast)
                    extractStructuredCast(info["credits"], defaultRole: "Cast", out: &structuredCast)
                }
                if let mvData = root["movie_data"] as? [String: Any] {
                    let added = parseAddedTimestamp(jsonString(mvData["added"]))
                    if added > 0 { addedTs = added }
                }
            }
        }

        let members = buildCastMembersList(director: director, castText: cast, structured: structuredCast)
        let withPhotos = await populateCastPhotos(members, settings: settings)
        return VodRichDetail(
            movieId: movie.id,
            plot: plot,
            genre: genre,
            castText: cast,
            director: director,
            releaseDate: release,
            duration: duration,
            rating: rating,
            backdropUrl: backdrop.nonEmptyOr(movie.posterUrl),
            addedTimestamp: addedTs,
            castMembers: withPhotos,
            isLoading: false
        )
    }

    public func loadSeriesDetail(playlist: SavedPlaylist, series: SeriesItem, settings: AppSettings) async -> SeriesRichDetail {
        var plot = series.plot
        var genre = series.genre
        var cast = series.cast
        var director = series.director
        var release = series.releaseDate
        var duration = series.episodeRunTime
        var rating = series.rating
        var backdrop = series.backdropUrl
        var addedTs = series.addedTimestamp
        var structuredCast: [CastMember] = []
        var groups: [SeriesSeasonGroup] = []

        if let xt = resolveXtream(playlist) {
            let u = xt.username.urlQueryEncoded
            let p = xt.password.urlQueryEncoded
            let sid = series.id.urlQueryEncoded
            let url = "\(xt.serverUrl)/player_api.php?username=\(u)&password=\(p)&action=get_series_info&series_id=\(sid)"
            if let (code, body) = try? await NetworkClient.fetchString(urlString: url, settings: settings, maxBytes: 4 * 1024 * 1024),
               (200...299).contains(code),
               let root = PanelApiClient.parseJsonObject(body) {
                if let info = root["info"] as? [String: Any] {
                    plot = firstStr(info, ["plot", "description", "overview"]).nonEmptyOr(plot)
                    genre = firstStr(info, ["genre", "genres"]).nonEmptyOr(genre)
                    director = firstStr(info, ["director"]).nonEmptyOr(director)
                    release = firstStr(info, ["releaseDate", "releasedate", "release_date"]).nonEmptyOr(release)
                    duration = formatDurationText(rawDur: firstStr(info, ["episode_run_time"]), rawSecs: "").nonEmptyOr(duration)
                    let r = firstStr(info, ["rating", "rating_5based"])
                    if !r.isEmpty && r != "0" { rating = r }
                    backdrop = extractBackdrop(info).nonEmptyOr(backdrop)
                    let rawCast = firstStr(info, ["cast", "actors"])
                    if !rawCast.isEmpty { cast = rawCast }
                    let lm = parseAddedTimestamp(firstStr(info, ["last_modified", "added"]))
                    if lm > 0 { addedTs = lm }
                    extractStructuredCast(info["cast"], defaultRole: "Cast", out: &structuredCast)
                    extractStructuredCast(info["actors"], defaultRole: "Cast", out: &structuredCast)
                }
                if let epMap = root["episodes"] as? [String: Any] {
                    for (seasonKey, val) in epMap {
                        guard let arr = val as? [[String: Any]] else { continue }
                        let sNum = Int(seasonKey) ?? 1
                        let eps = parseEpisodeArray(arr, seasonNum: sNum, xt: xt)
                        if !eps.isEmpty {
                            groups.append(SeriesSeasonGroup(seasonNum: sNum, episodes: eps.sorted { $0.episodeNum < $1.episodeNum }))
                        }
                    }
                } else if let epArr = root["episodes"] as? [[String: Any]] {
                    let eps = parseEpisodeArray(epArr, seasonNum: 1, xt: xt)
                    if !eps.isEmpty {
                        groups.append(SeriesSeasonGroup(seasonNum: 1, episodes: eps.sorted { $0.episodeNum < $1.episodeNum }))
                    }
                }
            }
        }

        let members = buildCastMembersList(director: director, castText: cast, structured: structuredCast)
        let withPhotos = await populateCastPhotos(members, settings: settings)
        return SeriesRichDetail(
            seriesId: series.id,
            plot: plot,
            genre: genre,
            castText: cast,
            director: director,
            releaseDate: release,
            rating: rating,
            duration: duration,
            backdropUrl: backdrop.nonEmptyOr(series.coverUrl),
            addedTimestamp: addedTs,
            castMembers: withPhotos,
            seasons: groups.sorted { $0.seasonNum < $1.seasonNum },
            isLoading: false
        )
    }

    public func fetchShortEpg(playlist: SavedPlaylist, streamId: String, settings: AppSettings) async -> [EpgProgram] {
        guard let xt = resolveXtream(playlist), !streamId.isEmpty else { return [] }
        let u = xt.username.urlQueryEncoded
        let p = xt.password.urlQueryEncoded
        let sid = streamId.urlQueryEncoded
        let tableUrl = "\(xt.serverUrl)/player_api.php?username=\(u)&password=\(p)&action=get_simple_data_table&stream_id=\(sid)"
        let shortUrl = "\(xt.serverUrl)/player_api.php?username=\(u)&password=\(p)&action=get_short_epg&stream_id=\(sid)&limit=24"

        let fromTable = await parseEpgEndpoint(url: tableUrl, serverTzName: playlist.serverTimezone, settings: settings)
        if !fromTable.isEmpty { return fromTable }
        return await parseEpgEndpoint(url: shortUrl, serverTzName: playlist.serverTimezone, settings: settings)
    }

    public func buildCatchupUrls(
        playlist: SavedPlaylist,
        channel: LiveChannel,
        program: EpgProgram,
        settings: AppSettings
    ) -> (primary: String, fallback: String) {
        guard let xt = resolveXtream(playlist), !channel.id.isEmpty, program.startEpoch > 0 else {
            return ("", "")
        }
        let durMins = min(720, max(1, (program.stopEpoch - program.startEpoch) / 60))
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = safeTimeZone(playlist.serverTimezone)
        fmt.dateFormat = "yyyy-MM-dd:HH-mm"
        let startParam = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(program.startEpoch)))
        let ext = settings.xtreamLiveFormat == "ts" ? "ts" : "m3u8"
        let uEnc = xt.username.urlQueryEncoded
        let pEnc = xt.password.urlQueryEncoded
        let primary = "\(xt.serverUrl)/timeshift/\(uEnc)/\(pEnc)/\(durMins)/\(startParam)/\(channel.id).\(ext)"
        let fallback = "\(xt.serverUrl)/streaming/timeshift.php?username=\(uEnc)&password=\(pEnc)&stream=\(channel.id)&start=\(startParam)&duration=\(durMins)"
        return (primary, fallback)
    }

    private func parseEpgEndpoint(url: String, serverTzName: String, settings: AppSettings) async -> [EpgProgram] {
        guard let (code, body) = try? await NetworkClient.fetchString(urlString: url, settings: settings, maxBytes: 2 * 1024 * 1024),
              (200...299).contains(code),
              let root = PanelApiClient.parseJsonObject(body),
              let arr = root["epg_listings"] as? [[String: Any]] else {
            return []
        }
        let tz = safeTimeZone(serverTzName)
        var seen = Set<String>()
        var out: [EpgProgram] = []
        for obj in arr {
            let title = CryptoUtils.decodeMaybeBase64(firstStr(obj, ["title"]))
            if title.isEmpty { continue }
            let desc = CryptoUtils.decodeMaybeBase64(firstStr(obj, ["description"]))
            let start = firstStr(obj, ["start"])
            let stop = firstStr(obj, ["end", "stop"])
            let rawStartTs = jsonInt64(obj["start_timestamp"]) ?? 0
            let rawStopTs = jsonInt64(obj["stop_timestamp"]) ?? 0
            let startEpoch = normalizeEpochSec(rawStartTs) > 0 ? normalizeEpochSec(rawStartTs) : parseServerDateToEpochSec(start, tz: tz)
            let stopEpoch = normalizeEpochSec(rawStopTs) > 0 ? normalizeEpochSec(rawStopTs) : parseServerDateToEpochSec(stop, tz: tz)
            let hasArchive = jsonBool(obj["has_archive"])
            let key = "\(startEpoch)_\(stopEpoch)_\(title)"
            if seen.insert(key).inserted {
                out.append(EpgProgram(title: title, start: start, end: stop, description: desc, startEpoch: startEpoch, stopEpoch: stopEpoch, hasArchive: hasArchive))
            }
        }
        return out.sorted { $0.startEpoch < $1.startEpoch }
    }

    private func fetchJsonRecordList(url: String, settings: AppSettings) async -> [[String: Any]] {
        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 550_000_000) }
            guard let (code, data) = try? await NetworkClient.fetchData(urlString: url, settings: settings, maxBytes: 48 * 1024 * 1024) else {
                continue
            }
            if code == 429 || (502...504).contains(code) { continue }
            guard (200...299).contains(code) else { return [] }
            guard let parsed = try? JSONSerialization.jsonObject(with: data) else { return [] }
            if let arr = parsed as? [[String: Any]] {
                return arr
            }
            if let dict = parsed as? [String: Any] {
                var out: [[String: Any]] = []
                for val in dict.values {
                    if let obj = val as? [String: Any] {
                        out.append(obj)
                    } else if let arr = val as? [[String: Any]] {
                        out.append(contentsOf: arr)
                    }
                }
                return out
            }
            return []
        }
        return []
    }

    private func fetchCategories(url: String, settings: AppSettings) async -> [MediaCategory] {
        let records = await fetchJsonRecordList(url: url, settings: settings)
        return records.compactMap { f in
            let id = jsonString(f["category_id"])
            let name = jsonString(f["category_name"])
            return (!id.isEmpty && !name.isEmpty) ? MediaCategory(id: id, name: name) : nil
        }
    }

    private func fetchLiveChannels(url: String, settings: AppSettings, xt: ExtractedXtream, liveExt: String, catMap: [String: String]) async -> [LiveChannel] {
        let records = await fetchJsonRecordList(url: url, settings: settings)
        return records.enumerated().compactMap { idx, f in
            let streamId = firstStr(f, ["stream_id", "id"])
            guard !streamId.isEmpty else { return nil }
            let name = firstStr(f, ["name", "title"]).nonEmptyOr("Channel \(streamId)")
            let num = jsonInt(f["num"]) ?? (idx + 1)
            let catId = jsonString(f["category_id"]).nonEmptyOr("uncategorized")
            let logo = jsonString(f["stream_icon"])
            let epgId = jsonString(f["epg_channel_id"])
            let tvArchive = jsonBool(f["tv_archive"])
            let tvArchiveDur = jsonInt(f["tv_archive_duration"]) ?? 0
            let directSource = jsonString(f["direct_source"])
            let ext = liveExt == "ts" ? "ts" : "m3u8"
            let streamUrl = directSource.lowercased().hasPrefix("http")
                ? directSource
                : "\(xt.serverUrl)/live/\(xt.username)/\(xt.password)/\(streamId).\(ext)"
            return LiveChannel(
                id: streamId,
                num: num,
                name: name,
                streamUrl: streamUrl,
                logoUrl: logo,
                categoryId: catId,
                categoryName: catMap[catId] ?? "General",
                epgId: epgId,
                streamIdInt: Int(streamId),
                tvArchive: tvArchive,
                tvArchiveDurationDays: tvArchiveDur
            )
        }
    }

    private func fetchVodMovies(url: String, settings: AppSettings, xt: ExtractedXtream, catMap: [String: String]) async -> [VodMovie] {
        let records = await fetchJsonRecordList(url: url, settings: settings)
        return records.enumerated().compactMap { idx, f in
            let streamId = firstStr(f, ["stream_id", "id", "movie_id"])
            guard !streamId.isEmpty else { return nil }
            let name = firstStr(f, ["name", "title"]).nonEmptyOr("Movie \(streamId)")
            let num = jsonInt(f["num"]) ?? (idx + 1)
            let ext = jsonString(f["container_extension"]).nonEmptyOr("mp4")
            let catId = jsonString(f["category_id"]).nonEmptyOr("uncategorized")
            let poster = firstStr(f, ["stream_icon", "cover", "movie_image"])
            let rawRating = jsonString(f["rating"])
            let rating = rawRating == "0" ? "" : rawRating
            let directSource = jsonString(f["direct_source"])
            let streamUrl = directSource.lowercased().hasPrefix("http")
                ? directSource
                : "\(xt.serverUrl)/movie/\(xt.username)/\(xt.password)/\(streamId).\(ext)"
            return VodMovie(
                id: streamId,
                num: num,
                name: name,
                streamUrl: streamUrl,
                posterUrl: poster,
                categoryId: catId,
                categoryName: catMap[catId] ?? "Movies",
                containerExt: ext,
                rating: rating,
                plot: firstStr(f, ["plot", "description"]),
                addedTimestamp: parseAddedTimestamp(jsonString(f["added"])),
                duration: jsonString(f["duration"]),
                genre: jsonString(f["genre"]),
                cast: firstStr(f, ["cast", "actors"]),
                director: jsonString(f["director"]),
                releaseDate: firstStr(f, ["releaseDate", "releasedate"]),
                backdropUrl: jsonString(f["backdrop_path"])
            )
        }
    }

    private func fetchSeriesItems(url: String, settings: AppSettings, catMap: [String: String]) async -> [SeriesItem] {
        let records = await fetchJsonRecordList(url: url, settings: settings)
        return records.enumerated().compactMap { idx, f in
            let seriesId = firstStr(f, ["series_id", "id"])
            guard !seriesId.isEmpty else { return nil }
            let name = firstStr(f, ["name", "title"]).nonEmptyOr("Series \(seriesId)")
            let num = jsonInt(f["num"]) ?? (idx + 1)
            let catId = jsonString(f["category_id"]).nonEmptyOr("uncategorized")
            let rawRating = jsonString(f["rating"])
            let rating = rawRating == "0" ? "" : rawRating
            return SeriesItem(
                id: seriesId,
                num: num,
                name: name,
                coverUrl: firstStr(f, ["cover", "stream_icon"]),
                categoryId: catId,
                categoryName: catMap[catId] ?? "Series",
                rating: rating,
                plot: jsonString(f["plot"]),
                genre: jsonString(f["genre"]),
                cast: firstStr(f, ["cast", "actors"]),
                releaseDate: firstStr(f, ["releaseDate", "releasedate"]),
                addedTimestamp: parseAddedTimestamp(firstStr(f, ["last_modified", "added", "releaseDate"])),
                director: jsonString(f["director"]),
                backdropUrl: jsonString(f["backdrop_path"]),
                episodeRunTime: jsonString(f["episode_run_time"])
            )
        }
    }

    private func populateCastPhotos(_ members: [CastMember], settings: AppSettings) async -> [CastMember] {
        let limited = Array(members.prefix(12))
        guard !limited.isEmpty else { return [] }
        var out = limited
        for start in stride(from: 0, to: limited.count, by: 4) {
            let end = min(start + 4, limited.count)
            await withTaskGroup(of: (Int, CastMember).self) { group in
                for idx in start..<end {
                    let member = limited[idx]
                    group.addTask {
                        if !member.photoUrl.isEmpty { return (idx, member) }
                        let key = member.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if let cached = await self.castPhotoCache.get(key) {
                            var updated = member
                            updated.photoUrl = cached
                            return (idx, updated)
                        }
                        let fetched = await self.fetchWikipediaPortrait(personName: member.name)
                        await self.castPhotoCache.set(key, value: fetched)
                        var updated = member
                        updated.photoUrl = fetched
                        return (idx, updated)
                    }
                }
                for await (idx, m) in group { out[idx] = m }
            }
        }
        return out
    }

    private func fetchWikipediaPortrait(personName: String) async -> String {
        let clean = personName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 3 else { return "" }
        let slug = clean.replacingOccurrences(of: " ", with: "_").urlQueryEncoded
        guard let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(slug)") else { return "" }
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 8)
        req.setValue("BindaasBroPlayer/3.5.2 (iOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await NetworkClient.strictSession.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8),
              let root = PanelApiClient.parseJsonObject(text),
              let thumb = root["thumbnail"] as? [String: Any] else {
            return ""
        }
        return jsonString(thumb["source"])
    }

    private func buildCastMembersList(director: String, castText: String, structured: [CastMember]) -> [CastMember] {
        var seen = Set<String>()
        var out: [CastMember] = []
        func appendIfNew(_ name: String, role: String, photo: String = "") {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2, clean.caseInsensitiveCompare("N/A") != .orderedSame else { return }
            if seen.insert(clean.lowercased()).inserted {
                out.append(CastMember(name: clean, role: role, photoUrl: photo))
            }
        }
        for m in structured { appendIfNew(m.name, role: m.role, photo: m.photoUrl) }
        for d in director.split(whereSeparator: { ",/|".contains($0) }) { appendIfNew(String(d), role: "Director") }
        for c in castText.split(whereSeparator: { ",|".contains($0) }) { appendIfNew(String(c), role: "Actor") }
        return out
    }

    private func extractStructuredCast(_ elem: Any?, defaultRole: String, out: inout [CastMember]) {
        guard let arr = elem as? [[String: Any]] else { return }
        for obj in arr {
            let name = firstStr(obj, ["name", "original_name"])
            if name.isEmpty { continue }
            let role = firstStr(obj, ["character", "job"]).nonEmptyOr(defaultRole)
            let rawProfile = firstStr(obj, ["profile_path", "photo", "image"])
            let photoUrl: String
            if rawProfile.lowercased().hasPrefix("http") {
                photoUrl = rawProfile
            } else if rawProfile.hasPrefix("/") {
                photoUrl = "https://image.tmdb.org/t/p/w185\(rawProfile)"
            } else {
                photoUrl = ""
            }
            out.append(CastMember(name: name, role: role, photoUrl: photoUrl))
        }
    }

    private func extractBackdrop(_ info: [String: Any]) -> String {
        if let arr = info["backdrop_path"] as? [Any] {
            for item in arr {
                let s = jsonString(item)
                if s.lowercased().hasPrefix("http") { return s }
                if s.hasPrefix("/") { return "https://image.tmdb.org/t/p/w1280\(s)" }
            }
        } else {
            let s = jsonString(info["backdrop_path"])
            if s.lowercased().hasPrefix("http") { return s }
            if s.hasPrefix("/") { return "https://image.tmdb.org/t/p/w1280\(s)" }
        }
        return firstStr(info, ["backdrop", "cover_big", "movie_image", "cover"])
    }

    private func parseEpisodeArray(_ arr: [[String: Any]], seasonNum: Int, xt: ExtractedXtream) -> [SeriesEpisode] {
        var eps: [SeriesEpisode] = []
        for obj in arr {
            let id = jsonString(obj["id"])
            if id.isEmpty { continue }
            let epNum = jsonInt(obj["episode_num"]) ?? (eps.count + 1)
            let ext = jsonString(obj["container_extension"]).nonEmptyOr("mp4")
            let title = jsonString(obj["title"]).nonEmptyOr("Episode \(epNum)")
            let infoObj = obj["info"] as? [String: Any]
            let duration = jsonString(infoObj?["duration"])
            let streamUrl = "\(xt.serverUrl)/series/\(xt.username)/\(xt.password)/\(id).\(ext)"
            eps.append(SeriesEpisode(id: id, seasonNum: seasonNum, episodeNum: epNum, title: title, streamUrl: streamUrl, containerExt: ext, duration: duration))
        }
        return eps
    }

    private func formatDurationText(rawDur: String, rawSecs: String) -> String {
        let clean = rawDur.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.contains(":") { return clean }
        let secs = Int64(rawSecs) ?? Int64(clean).map { $0 * 60 } ?? 0
        guard secs > 0 else { return clean }
        let h = secs / 3600
        let m = (secs % 3600) / 60
        let s = secs % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    private func firstStr(_ obj: [String: Any], _ keys: [String]) -> String {
        for k in keys {
            let s = jsonString(obj[k])
            if !s.isEmpty { return s }
        }
        return ""
    }

    private func safeTimeZone(_ tzId: String?) -> TimeZone {
        let clean = tzId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if clean.isEmpty { return TimeZone(secondsFromGMT: 0)! }
        return TimeZone(identifier: clean) ?? TimeZone(secondsFromGMT: 0)!
    }

    private func normalizeEpochSec(_ ts: Int64) -> Int64 {
        guard ts > 0 else { return 0 }
        return ts > 10_000_000_000 ? ts / 1000 : ts
    }

    private func parseServerDateToEpochSec(_ raw: String, tz: TimeZone) -> Int64 {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 16 else { return 0 }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = tz
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = fmt.date(from: String(clean.prefix(19))) else { return 0 }
        return Int64(date.timeIntervalSince1970)
    }

    private func parseAddedTimestamp(_ raw: String) -> Int64 {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return 0 }
        if let num = Int64(clean), num > 0 {
            return num > 10_000_000_000 ? num / 1000 : num
        }
        let normalized = String(clean.replacingOccurrences(of: "T", with: " ").prefix(19))
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        if normalized.count >= 19 {
            fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
            if let d = fmt.date(from: normalized) { return Int64(d.timeIntervalSince1970) }
        }
        fmt.dateFormat = "yyyy-MM-dd"
        if let d = fmt.date(from: String(clean.prefix(10))) { return Int64(d.timeIntervalSince1970) }
        return 0
    }

    private func resolveXtream(_ playlist: SavedPlaylist) -> ExtractedXtream? {
        if playlist.type == .xtream && !playlist.serverUrl.isEmpty {
            let cleanServer = playlist.serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return ExtractedXtream(
                serverUrl: cleanServer,
                username: playlist.username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: playlist.password.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return M3uParser.extractXtreamFromUrl(playlist.m3uUrl)
    }

    private func attachCounts(cats: [MediaCategory], counts: [String: Int]) -> [MediaCategory] {
        var order: [String] = []
        var map: [String: MediaCategory] = [:]
        for c in cats {
            if map[c.id] == nil { order.append(c.id) }
            map[c.id] = MediaCategory(id: c.id, name: c.name, count: counts[c.id] ?? 0)
        }
        for (catId, cnt) in counts where map[catId] == nil {
            order.append(catId)
            map[catId] = MediaCategory(id: catId, name: catId == "uncategorized" ? "Other" : catId, count: cnt)
        }
        return order.compactMap { map[$0] }
    }
}
