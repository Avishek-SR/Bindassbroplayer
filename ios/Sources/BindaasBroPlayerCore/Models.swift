import Foundation

public enum AppConstants {
    public static let appName = "Bindaas Bro Player"
    public static let bundleId = "com.bindaas.broplayer"
    public static let versionName = "3.5.2"
    public static let versionCode = 23
    public static let portalBaseUrl = "https://broplayer.online/broplayer/"
    public static let apiBaseUrl = "https://broplayer.online/broplayer/api.php?route="
    public static let demoPlaylistUrl = "https://broplayer.online/broplayer/demo.m3u"
    public static let demoPlaylistId = "demo_playlist_builtin"
    public static let defaultUserAgent = "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)"
    public static let categoryResume = "__resume__"
    public static let categoryAll = "__all__"
    public static let categoryFavorites = "__favorites__"
}

public enum PlaylistType: String, Codable, CaseIterable, Sendable {
    case m3uUrl = "M3U_URL"
    case xtream = "XTREAM"
    case localM3u = "LOCAL_M3U"
}

public enum MediaSection: String, Codable, CaseIterable, Hashable, Sendable {
    case live = "LIVE"
    case movies = "MOVIES"
    case series = "SERIES"

    public var displayTitle: String {
        switch self {
        case .live: return "Live TV"
        case .movies: return "Movies"
        case .series: return "Series"
        }
    }
}

public enum SortOrder: String, Codable, CaseIterable, Sendable {
    case added = "ADDED"
    case `default` = "DEFAULT"
    case number = "NUMBER"
    case nameAsc = "NAME_ASC"
    case nameDesc = "NAME_DESC"
    case rating = "RATING"

    public var label: String {
        switch self {
        case .added: return "Recently Updated"
        case .default: return "Default Order"
        case .number: return "Order by Number"
        case .nameAsc: return "Order by A-Z"
        case .nameDesc: return "Order by Z-A"
        case .rating: return "Top Rated"
        }
    }
}

public struct SavedPlaylist: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var type: PlaylistType
    public var m3uUrl: String
    public var serverUrl: String
    public var username: String
    public var password: String
    public var rawM3uText: String
    public var status: String
    public var expiryDate: String
    public var expTimestamp: Int64?
    public var activeCons: Int?
    public var maxCons: Int?
    public var isTrial: Bool
    public var channelsCount: Int
    public var moviesCount: Int
    public var seriesCount: Int
    public var lastCheckedAt: Int64
    public var isWorking: Bool
    public var serverTimezone: String
    public var cloudId: Int64
    public var isProtected: Bool
    public var isDemo: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        type: PlaylistType = .m3uUrl,
        m3uUrl: String = "",
        serverUrl: String = "",
        username: String = "",
        password: String = "",
        rawM3uText: String = "",
        status: String = "Ready",
        expiryDate: String = "Unlimited",
        expTimestamp: Int64? = nil,
        activeCons: Int? = nil,
        maxCons: Int? = nil,
        isTrial: Bool = false,
        channelsCount: Int = 0,
        moviesCount: Int = 0,
        seriesCount: Int = 0,
        lastCheckedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        isWorking: Bool = true,
        serverTimezone: String = "UTC",
        cloudId: Int64 = 0,
        isProtected: Bool = false,
        isDemo: Bool = false
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.m3uUrl = m3uUrl
        self.serverUrl = serverUrl
        self.username = username
        self.password = password
        self.rawM3uText = rawM3uText
        self.status = status
        self.expiryDate = expiryDate
        self.expTimestamp = expTimestamp
        self.activeCons = activeCons
        self.maxCons = maxCons
        self.isTrial = isTrial
        self.channelsCount = channelsCount
        self.moviesCount = moviesCount
        self.seriesCount = seriesCount
        self.lastCheckedAt = lastCheckedAt
        self.isWorking = isWorking
        self.serverTimezone = serverTimezone
        self.cloudId = cloudId
        self.isProtected = isProtected
        self.isDemo = isDemo
    }

    public func effectiveExportUrl(liveFormat: String = "m3u8") -> String {
        let trimmedM3u = m3uUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedM3u.isEmpty { return trimmedM3u }
        let trimmedServer = serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedServer.isEmpty && !trimmedUser.isEmpty {
            return "\(trimmedServer)/get.php?username=\(trimmedUser)&password=\(trimmedPass)&type=m3u_plus&output=\(liveFormat)"
        }
        return ""
    }

    public func formattedExpiry(nowEpochSec: Int64 = Int64(Date().timeIntervalSince1970)) -> String {
        if let ts = expTimestamp, ts > 0 {
            let days = Int((ts - nowEpochSec) / 86_400)
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "yyyy-MM-dd"
            let dateStr = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
            return days >= 0 ? "\(dateStr) (\(days)d)" : "\(dateStr) (Expired)"
        }
        let cleaned = expiryDate.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "unlimited" : cleaned
    }
}

public struct MediaCategory: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var count: Int

    public init(id: String, name: String, count: Int = 0) {
        self.id = id
        self.name = name
        self.count = count
    }
}

public struct LiveChannel: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var num: Int
    public var name: String
    public var streamUrl: String
    public var logoUrl: String
    public var categoryId: String
    public var categoryName: String
    public var epgId: String
    public var streamIdInt: Int?
    public var tvArchive: Bool
    public var tvArchiveDurationDays: Int

    public init(
        id: String,
        num: Int,
        name: String,
        streamUrl: String,
        logoUrl: String = "",
        categoryId: String = "uncategorized",
        categoryName: String = "Uncategorized",
        epgId: String = "",
        streamIdInt: Int? = nil,
        tvArchive: Bool = false,
        tvArchiveDurationDays: Int = 0
    ) {
        self.id = id
        self.num = num
        self.name = name
        self.streamUrl = streamUrl
        self.logoUrl = logoUrl
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.epgId = epgId
        self.streamIdInt = streamIdInt
        self.tvArchive = tvArchive
        self.tvArchiveDurationDays = tvArchiveDurationDays
    }
}

public struct VodMovie: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var num: Int
    public var name: String
    public var streamUrl: String
    public var posterUrl: String
    public var categoryId: String
    public var categoryName: String
    public var containerExt: String
    public var rating: String
    public var plot: String
    public var addedTimestamp: Int64
    public var duration: String
    public var genre: String
    public var cast: String
    public var director: String
    public var releaseDate: String
    public var backdropUrl: String

    public init(
        id: String,
        num: Int,
        name: String,
        streamUrl: String,
        posterUrl: String = "",
        categoryId: String = "uncategorized",
        categoryName: String = "Uncategorized",
        containerExt: String = "mp4",
        rating: String = "",
        plot: String = "",
        addedTimestamp: Int64 = 0,
        duration: String = "",
        genre: String = "",
        cast: String = "",
        director: String = "",
        releaseDate: String = "",
        backdropUrl: String = ""
    ) {
        self.id = id
        self.num = num
        self.name = name
        self.streamUrl = streamUrl
        self.posterUrl = posterUrl
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.containerExt = containerExt
        self.rating = rating
        self.plot = plot
        self.addedTimestamp = addedTimestamp
        self.duration = duration
        self.genre = genre
        self.cast = cast
        self.director = director
        self.releaseDate = releaseDate
        self.backdropUrl = backdropUrl
    }
}

public struct SeriesItem: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var num: Int
    public var name: String
    public var coverUrl: String
    public var categoryId: String
    public var categoryName: String
    public var rating: String
    public var plot: String
    public var genre: String
    public var cast: String
    public var releaseDate: String
    public var addedTimestamp: Int64
    public var director: String
    public var backdropUrl: String
    public var episodeRunTime: String

    public init(
        id: String,
        num: Int,
        name: String,
        coverUrl: String = "",
        categoryId: String = "uncategorized",
        categoryName: String = "Uncategorized",
        rating: String = "",
        plot: String = "",
        genre: String = "",
        cast: String = "",
        releaseDate: String = "",
        addedTimestamp: Int64 = 0,
        director: String = "",
        backdropUrl: String = "",
        episodeRunTime: String = ""
    ) {
        self.id = id
        self.num = num
        self.name = name
        self.coverUrl = coverUrl
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.rating = rating
        self.plot = plot
        self.genre = genre
        self.cast = cast
        self.releaseDate = releaseDate
        self.addedTimestamp = addedTimestamp
        self.director = director
        self.backdropUrl = backdropUrl
        self.episodeRunTime = episodeRunTime
    }
}

public struct SeriesEpisode: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var seasonNum: Int
    public var episodeNum: Int
    public var title: String
    public var streamUrl: String
    public var containerExt: String
    public var duration: String

    public init(
        id: String,
        seasonNum: Int,
        episodeNum: Int,
        title: String,
        streamUrl: String,
        containerExt: String = "mp4",
        duration: String = ""
    ) {
        self.id = id
        self.seasonNum = seasonNum
        self.episodeNum = episodeNum
        self.title = title
        self.streamUrl = streamUrl
        self.containerExt = containerExt
        self.duration = duration
    }
}

public struct SeriesSeasonGroup: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: Int { seasonNum }
    public var seasonNum: Int
    public var episodes: [SeriesEpisode]

    public init(seasonNum: Int, episodes: [SeriesEpisode]) {
        self.seasonNum = seasonNum
        self.episodes = episodes
    }
}

public struct LoadedPlaylistContent: Codable, Equatable, Sendable {
    public var liveCategories: [MediaCategory]
    public var liveChannels: [LiveChannel]
    public var vodCategories: [MediaCategory]
    public var vodMovies: [VodMovie]
    public var seriesCategories: [MediaCategory]
    public var seriesItems: [SeriesItem]
    public var isXtreamBacked: Bool

    public init(
        liveCategories: [MediaCategory] = [],
        liveChannels: [LiveChannel] = [],
        vodCategories: [MediaCategory] = [],
        vodMovies: [VodMovie] = [],
        seriesCategories: [MediaCategory] = [],
        seriesItems: [SeriesItem] = [],
        isXtreamBacked: Bool = false
    ) {
        self.liveCategories = liveCategories
        self.liveChannels = liveChannels
        self.vodCategories = vodCategories
        self.vodMovies = vodMovies
        self.seriesCategories = seriesCategories
        self.seriesItems = seriesItems
        self.isXtreamBacked = isXtreamBacked
    }

    public var isEmpty: Bool {
        liveChannels.isEmpty && vodMovies.isEmpty && seriesItems.isEmpty
    }
}

public struct FavoriteEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var section: MediaSection
    public var title: String
    public var streamUrl: String
    public var posterUrl: String
    public var itemId: String

    public init(
        key: String,
        section: MediaSection,
        title: String,
        streamUrl: String = "",
        posterUrl: String = "",
        itemId: String = ""
    ) {
        self.key = key
        self.section = section
        self.title = title
        self.streamUrl = streamUrl
        self.posterUrl = posterUrl
        self.itemId = itemId
    }
}

public struct ResumeEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var section: MediaSection
    public var playlistId: String
    public var title: String
    public var subtitle: String
    public var streamUrl: String
    public var posterUrl: String
    public var positionMs: Int64
    public var durationMs: Int64
    public var updatedAt: Int64

    public init(
        key: String,
        section: MediaSection,
        playlistId: String,
        title: String,
        subtitle: String = "",
        streamUrl: String,
        posterUrl: String = "",
        positionMs: Int64 = 0,
        durationMs: Int64 = 0,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.key = key
        self.section = section
        self.playlistId = playlistId
        self.title = title
        self.subtitle = subtitle
        self.streamUrl = streamUrl
        self.posterUrl = posterUrl
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.updatedAt = updatedAt
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var userAgent: String
    public var useOttHeaders: Bool
    /// Matches Android default ("ts") now that iOS uses a Hybrid AVPlayer + MobileVLCKit engine
    /// for instant native MPEG-TS, HLS, MKV, AVI & Catchup playback.
    public var xtreamLiveFormat: String
    public var liveFormatV353Migrated: Bool
    public var verifyBeforeSave: Bool
    public var allowInsecureTls: Bool
    public var aspectMode: Int          // 0 Fit, 1 Fill, 2 Zoom
    public var pipAutoEnter: Bool
    public var parentalEnabled: Bool
    public var parentalUserConfigured: Bool
    public var parentalPin: String
    public var parentalLockAdultAuto: Bool
    public var parentalHideAdultCategories: Bool
    public var parentalLockedCategoryIds: Set<String>
    public var savedMoviesSort: String
    public var savedSeriesSort: String
    public var preferredLanguage: String
    public var layoutMode: Int          // 0 Standard, 1 Compact, 2 Large
    public var hiddenLiveCategoryIds: Set<String>
    public var hiddenVodCategoryIds: Set<String>
    public var hiddenSeriesCategoryIds: Set<String>
    public var liveChannelSort: Int     // 0 Default, 1 Number, 2 A-Z, 3 Z-A
    /// 0 Internal Hybrid (AVPlayer + VLC), 1 Ask/Share, 2 VLC, 3 Infuse, 4 Outplayer
    public var externalPlayerMode: Int
    public var autoUpdateMode: Int      // 0 Smart 24h, 1 Every Open, 2 Manual
    public var use24HourTime: Bool
    public var subtitlesEnabled: Bool
    public var subtitleLanguage: String
    public var subtitleTextScale: Int   // 0 Small, 1 Normal, 2 Large
    public var deviceType: Int          // 0 Auto, 1 iPad/TV Layout, 2 iPhone Mobile

    public init(
        userAgent: String = AppConstants.defaultUserAgent,
        useOttHeaders: Bool = true,
        xtreamLiveFormat: String = "ts",
        liveFormatV353Migrated: Bool = true,
        verifyBeforeSave: Bool = true,
        allowInsecureTls: Bool = true,
        aspectMode: Int = 0,
        pipAutoEnter: Bool = true,
        parentalEnabled: Bool = true,
        parentalUserConfigured: Bool = false,
        parentalPin: String = "0000",
        parentalLockAdultAuto: Bool = true,
        parentalHideAdultCategories: Bool = false,
        parentalLockedCategoryIds: Set<String> = [],
        savedMoviesSort: String = SortOrder.added.rawValue,
        savedSeriesSort: String = SortOrder.added.rawValue,
        preferredLanguage: String = "",
        layoutMode: Int = 0,
        hiddenLiveCategoryIds: Set<String> = [],
        hiddenVodCategoryIds: Set<String> = [],
        hiddenSeriesCategoryIds: Set<String> = [],
        liveChannelSort: Int = 0,
        externalPlayerMode: Int = 0,
        autoUpdateMode: Int = 0,
        use24HourTime: Bool = false,
        subtitlesEnabled: Bool = false,
        subtitleLanguage: String = "",
        subtitleTextScale: Int = 1,
        deviceType: Int = 0
    ) {
        self.userAgent = userAgent
        self.useOttHeaders = useOttHeaders
        self.xtreamLiveFormat = xtreamLiveFormat
        self.liveFormatV353Migrated = liveFormatV353Migrated
        self.verifyBeforeSave = verifyBeforeSave
        self.allowInsecureTls = allowInsecureTls
        self.aspectMode = aspectMode
        self.pipAutoEnter = pipAutoEnter
        self.parentalEnabled = parentalEnabled
        self.parentalUserConfigured = parentalUserConfigured
        self.parentalPin = parentalPin
        self.parentalLockAdultAuto = parentalLockAdultAuto
        self.parentalHideAdultCategories = parentalHideAdultCategories
        self.parentalLockedCategoryIds = parentalLockedCategoryIds
        self.savedMoviesSort = savedMoviesSort
        self.savedSeriesSort = savedSeriesSort
        self.preferredLanguage = preferredLanguage
        self.layoutMode = layoutMode
        self.hiddenLiveCategoryIds = hiddenLiveCategoryIds
        self.hiddenVodCategoryIds = hiddenVodCategoryIds
        self.hiddenSeriesCategoryIds = hiddenSeriesCategoryIds
        self.liveChannelSort = liveChannelSort
        self.externalPlayerMode = externalPlayerMode
        self.autoUpdateMode = autoUpdateMode
        self.use24HourTime = use24HourTime
        self.subtitlesEnabled = subtitlesEnabled
        self.subtitleLanguage = subtitleLanguage
        self.subtitleTextScale = subtitleTextScale
        self.deviceType = deviceType
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppSettings()
        userAgent = (try? c.decode(String.self, forKey: .userAgent))?.nonEmptyOr(def.userAgent) ?? def.userAgent
        useOttHeaders = (try? c.decode(Bool.self, forKey: .useOttHeaders)) ?? def.useOttHeaders
        let migrated = (try? c.decode(Bool.self, forKey: .liveFormatV353Migrated)) ?? false
        let decodedFmt = (try? c.decode(String.self, forKey: .xtreamLiveFormat))?.nonEmptyOr(def.xtreamLiveFormat) ?? def.xtreamLiveFormat
        // One-time upgrade from pre-v3.5.3 AVPlayer-only default ("m3u8") to fast Android-parity ("ts")
        xtreamLiveFormat = (!migrated && decodedFmt == "m3u8") ? "ts" : decodedFmt
        liveFormatV353Migrated = true
        verifyBeforeSave = (try? c.decode(Bool.self, forKey: .verifyBeforeSave)) ?? def.verifyBeforeSave
        allowInsecureTls = (try? c.decode(Bool.self, forKey: .allowInsecureTls)) ?? def.allowInsecureTls
        aspectMode = (try? c.decode(Int.self, forKey: .aspectMode)) ?? def.aspectMode
        pipAutoEnter = (try? c.decode(Bool.self, forKey: .pipAutoEnter)) ?? def.pipAutoEnter
        let userCfg = (try? c.decode(Bool.self, forKey: .parentalUserConfigured)) ?? false
        parentalUserConfigured = userCfg
        parentalEnabled = userCfg ? ((try? c.decode(Bool.self, forKey: .parentalEnabled)) ?? true) : true
        let rawPin = (try? c.decode(String.self, forKey: .parentalPin)) ?? "0000"
        parentalPin = (rawPin.count == 4 && rawPin.allSatisfy(\.isNumber)) ? rawPin : "0000"
        parentalLockAdultAuto = (try? c.decode(Bool.self, forKey: .parentalLockAdultAuto)) ?? true
        parentalHideAdultCategories = (try? c.decode(Bool.self, forKey: .parentalHideAdultCategories)) ?? false
        parentalLockedCategoryIds = (try? c.decode(Set<String>.self, forKey: .parentalLockedCategoryIds)) ?? []
        let movSort = (try? c.decode(String.self, forKey: .savedMoviesSort)) ?? SortOrder.added.rawValue
        savedMoviesSort = SortOrder(rawValue: movSort)?.rawValue ?? SortOrder.added.rawValue
        let serSort = (try? c.decode(String.self, forKey: .savedSeriesSort)) ?? SortOrder.added.rawValue
        savedSeriesSort = SortOrder(rawValue: serSort)?.rawValue ?? SortOrder.added.rawValue
        preferredLanguage = (try? c.decode(String.self, forKey: .preferredLanguage)) ?? ""
        layoutMode = (try? c.decode(Int.self, forKey: .layoutMode)) ?? 0
        hiddenLiveCategoryIds = (try? c.decode(Set<String>.self, forKey: .hiddenLiveCategoryIds)) ?? []
        hiddenVodCategoryIds = (try? c.decode(Set<String>.self, forKey: .hiddenVodCategoryIds)) ?? []
        hiddenSeriesCategoryIds = (try? c.decode(Set<String>.self, forKey: .hiddenSeriesCategoryIds)) ?? []
        liveChannelSort = (try? c.decode(Int.self, forKey: .liveChannelSort)) ?? 0
        externalPlayerMode = (try? c.decode(Int.self, forKey: .externalPlayerMode)) ?? 0
        autoUpdateMode = (try? c.decode(Int.self, forKey: .autoUpdateMode)) ?? 0
        use24HourTime = (try? c.decode(Bool.self, forKey: .use24HourTime)) ?? false
        subtitlesEnabled = (try? c.decode(Bool.self, forKey: .subtitlesEnabled)) ?? false
        subtitleLanguage = (try? c.decode(String.self, forKey: .subtitleLanguage)) ?? ""
        subtitleTextScale = (try? c.decode(Int.self, forKey: .subtitleTextScale)) ?? 1
        deviceType = (try? c.decode(Int.self, forKey: .deviceType)) ?? 0
    }
}

public struct PlaybackRequest: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(key)_\(streamUrl)" }
    public var key: String
    public var title: String
    public var subtitle: String
    public var section: MediaSection
    public var streamUrl: String
    public var fallbackUrl: String
    public var posterUrl: String
    public var isLive: Bool
    public var startPositionMs: Int64
    public var channelQueue: [LiveChannel]
    public var currentQueueIndex: Int
    public var fromCatchup: Bool

    public init(
        key: String,
        title: String,
        subtitle: String,
        section: MediaSection,
        streamUrl: String,
        fallbackUrl: String = "",
        posterUrl: String = "",
        isLive: Bool,
        startPositionMs: Int64 = 0,
        channelQueue: [LiveChannel] = [],
        currentQueueIndex: Int = -1,
        fromCatchup: Bool = false
    ) {
        self.key = key
        self.title = title
        self.subtitle = subtitle
        self.section = section
        self.streamUrl = streamUrl
        self.fallbackUrl = fallbackUrl
        self.posterUrl = posterUrl
        self.isLive = isLive
        self.startPositionMs = startPositionMs
        self.channelQueue = channelQueue
        self.currentQueueIndex = currentQueueIndex
        self.fromCatchup = fromCatchup
    }
}

public struct EpgProgram: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(startEpoch)_\(stopEpoch)_\(title)" }
    public var title: String
    public var start: String
    public var end: String
    public var description: String
    public var startEpoch: Int64
    public var stopEpoch: Int64
    public var hasArchive: Bool

    public init(
        title: String,
        start: String = "",
        end: String = "",
        description: String = "",
        startEpoch: Int64 = 0,
        stopEpoch: Int64 = 0,
        hasArchive: Bool = false
    ) {
        self.title = title
        self.start = start
        self.end = end
        self.description = description
        self.startEpoch = startEpoch
        self.stopEpoch = stopEpoch
        self.hasArchive = hasArchive
    }
}

public struct CustomOrderData: Codable, Equatable, Sendable {
    public var liveCategoryOrder: [String]
    public var vodCategoryOrder: [String]
    public var seriesCategoryOrder: [String]
    public var liveChannelOrders: [String: [String]]

    public init(
        liveCategoryOrder: [String] = [],
        vodCategoryOrder: [String] = [],
        seriesCategoryOrder: [String] = [],
        liveChannelOrders: [String: [String]] = [:]
    ) {
        self.liveCategoryOrder = liveCategoryOrder
        self.vodCategoryOrder = vodCategoryOrder
        self.seriesCategoryOrder = seriesCategoryOrder
        self.liveChannelOrders = liveChannelOrders
    }
}

public struct CastMember: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { name.lowercased() + "_" + role.lowercased() }
    public var name: String
    public var role: String
    public var photoUrl: String

    public init(name: String, role: String = "Cast", photoUrl: String = "") {
        self.name = name
        self.role = role
        self.photoUrl = photoUrl
    }
}

public struct VodRichDetail: Equatable, Sendable {
    public var movieId: String
    public var plot: String
    public var genre: String
    public var castText: String
    public var director: String
    public var releaseDate: String
    public var duration: String
    public var rating: String
    public var backdropUrl: String
    public var addedTimestamp: Int64
    public var castMembers: [CastMember]
    public var isLoading: Bool

    public init(
        movieId: String,
        plot: String = "",
        genre: String = "",
        castText: String = "",
        director: String = "",
        releaseDate: String = "",
        duration: String = "",
        rating: String = "",
        backdropUrl: String = "",
        addedTimestamp: Int64 = 0,
        castMembers: [CastMember] = [],
        isLoading: Bool = false
    ) {
        self.movieId = movieId
        self.plot = plot
        self.genre = genre
        self.castText = castText
        self.director = director
        self.releaseDate = releaseDate
        self.duration = duration
        self.rating = rating
        self.backdropUrl = backdropUrl
        self.addedTimestamp = addedTimestamp
        self.castMembers = castMembers
        self.isLoading = isLoading
    }
}

public struct SeriesRichDetail: Equatable, Sendable {
    public var seriesId: String
    public var plot: String
    public var genre: String
    public var castText: String
    public var director: String
    public var releaseDate: String
    public var rating: String
    public var duration: String
    public var backdropUrl: String
    public var addedTimestamp: Int64
    public var castMembers: [CastMember]
    public var seasons: [SeriesSeasonGroup]
    public var isLoading: Bool

    public init(
        seriesId: String,
        plot: String = "",
        genre: String = "",
        castText: String = "",
        director: String = "",
        releaseDate: String = "",
        rating: String = "",
        duration: String = "",
        backdropUrl: String = "",
        addedTimestamp: Int64 = 0,
        castMembers: [CastMember] = [],
        seasons: [SeriesSeasonGroup] = [],
        isLoading: Bool = false
    ) {
        self.seriesId = seriesId
        self.plot = plot
        self.genre = genre
        self.castText = castText
        self.director = director
        self.releaseDate = releaseDate
        self.rating = rating
        self.duration = duration
        self.backdropUrl = backdropUrl
        self.addedTimestamp = addedTimestamp
        self.castMembers = castMembers
        self.seasons = seasons
        self.isLoading = isLoading
    }
}

public struct DownloadTaskInfo: Codable, Identifiable, Equatable, Sendable {
    public var id: String { key }
    public var key: String
    public var taskId: Int64
    public var title: String
    public var subtitle: String
    public var streamUrl: String
    public var fileName: String
    public var relativePath: String
    /// 1 = pending, 2 = running, 4 = paused, 8 = completed, 16 = failed
    public var status: Int
    public var bytesDownloaded: Int64
    public var bytesTotal: Int64
    public var localFileUrl: String
    public var speedBytesPerSec: Int64
    public var lastUpdatedAtMs: Int64

    public init(
        key: String,
        taskId: Int64,
        title: String,
        subtitle: String = "",
        streamUrl: String = "",
        fileName: String = "",
        relativePath: String = "",
        status: Int = 1,
        bytesDownloaded: Int64 = 0,
        bytesTotal: Int64 = 0,
        localFileUrl: String = "",
        speedBytesPerSec: Int64 = 0,
        lastUpdatedAtMs: Int64 = 0
    ) {
        self.key = key
        self.taskId = taskId
        self.title = title
        self.subtitle = subtitle
        self.streamUrl = streamUrl
        self.fileName = fileName
        self.relativePath = relativePath
        self.status = status
        self.bytesDownloaded = bytesDownloaded
        self.bytesTotal = bytesTotal
        self.localFileUrl = localFileUrl
        self.speedBytesPerSec = speedBytesPerSec
        self.lastUpdatedAtMs = lastUpdatedAtMs
    }

    public var progressPercent: Int {
        guard bytesTotal > 0 else { return 0 }
        return min(100, max(0, Int((bytesDownloaded * 100) / bytesTotal)))
    }
    public var isCompleted: Bool { status == 8 }
    public var isFailed: Bool { status == 16 }
    public var isActive: Bool { status == 1 || status == 2 || status == 4 }
}

public struct DeviceLicenseInfo: Codable, Equatable, Sendable {
    public var macAddress: String
    public var deviceKey: String
    public var hardwareFingerprint: String
    public var status: String
    public var statusLabel: String
    public var isAllowed: Bool
    public var isTrial: Bool
    public var isLifetime: Bool
    public var daysRemaining: Int
    public var hoursRemaining: Int
    public var trialStartedAtMs: Int64
    public var expiresAtMs: Int64
    public var expiresDisplay: String
    public var portalUrl: String
    public var qrLoginUrl: String
    public var lastSyncedAtMs: Int64
    public var demoRemoved: Bool
    public var demoPlaylistUrl: String

    public init(
        macAddress: String = "",
        deviceKey: String = "",
        hardwareFingerprint: String = "",
        status: String = "trial",
        statusLabel: String = "7-Day Trial",
        isAllowed: Bool = true,
        isTrial: Bool = true,
        isLifetime: Bool = false,
        daysRemaining: Int = 7,
        hoursRemaining: Int = 168,
        trialStartedAtMs: Int64 = 0,
        expiresAtMs: Int64 = 0,
        expiresDisplay: String = "",
        portalUrl: String = AppConstants.portalBaseUrl,
        qrLoginUrl: String = "",
        lastSyncedAtMs: Int64 = 0,
        demoRemoved: Bool = false,
        demoPlaylistUrl: String = AppConstants.demoPlaylistUrl
    ) {
        self.macAddress = macAddress
        self.deviceKey = deviceKey
        self.hardwareFingerprint = hardwareFingerprint
        self.status = status
        self.statusLabel = statusLabel
        self.isAllowed = isAllowed
        self.isTrial = isTrial
        self.isLifetime = isLifetime
        self.daysRemaining = daysRemaining
        self.hoursRemaining = hoursRemaining
        self.trialStartedAtMs = trialStartedAtMs
        self.expiresAtMs = expiresAtMs
        self.expiresDisplay = expiresDisplay
        self.portalUrl = portalUrl
        self.qrLoginUrl = qrLoginUrl
        self.lastSyncedAtMs = lastSyncedAtMs
        self.demoRemoved = demoRemoved
        self.demoPlaylistUrl = demoPlaylistUrl
    }

    public func effectiveQrUrl() -> String {
        let trimmedQr = qrLoginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQr.isEmpty { return trimmedQr }
        if !macAddress.isEmpty && !deviceKey.isEmpty {
            let base = portalUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return "\(base)/?mac=\(macAddress)&key=\(deviceKey)"
        }
        return portalUrl
    }
}

public struct AppUpdateInfo: Equatable, Sendable {
    public var versionCode: Int
    public var versionName: String
    public var downloadUrl: String
    public var releaseNotes: String
    public var forceUpdate: Bool
    public var isIosSpecific: Bool

    public init(
        versionCode: Int = 0,
        versionName: String = "",
        downloadUrl: String = "",
        releaseNotes: String = "",
        forceUpdate: Bool = false,
        isIosSpecific: Bool = false
    ) {
        self.versionCode = versionCode
        self.versionName = versionName
        self.downloadUrl = downloadUrl
        self.releaseNotes = releaseNotes
        self.forceUpdate = forceUpdate
        self.isIosSpecific = isIosSpecific
    }
}

public struct SupportContactInfo: Codable, Equatable, Sendable {
    public var whatsappNumber: String
    public var telegramHandle: String
    public var supportEmail: String

    public init(
        whatsappNumber: String = "916281606881",
        telegramHandle: String = "@Bindaas_provider",
        supportEmail: String = "support@broplayer.online"
    ) {
        self.whatsappNumber = whatsappNumber
        self.telegramHandle = telegramHandle
        self.supportEmail = supportEmail
    }
}

public struct AppNotificationItem: Codable, Identifiable, Equatable, Sendable {
    public var id: Int64
    public var title: String
    public var message: String
    public var audience: String
    public var senderName: String
    public var createdAt: String
    public var isRead: Bool

    public init(
        id: Int64 = 0,
        title: String = "",
        message: String = "",
        audience: String = "ALL",
        senderName: String = "Owner",
        createdAt: String = "",
        isRead: Bool = false
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.audience = audience
        self.senderName = senderName
        self.createdAt = createdAt
        self.isRead = isRead
    }
}

public struct DeviceIdentity: Equatable, Sendable {
    public var macAddress: String
    public var hardwareFingerprint: String
    public var deviceModel: String
    public var fallbackDeviceKey: String

    public init(
        macAddress: String,
        hardwareFingerprint: String,
        deviceModel: String,
        fallbackDeviceKey: String
    ) {
        self.macAddress = macAddress
        self.hardwareFingerprint = hardwareFingerprint
        self.deviceModel = deviceModel
        self.fallbackDeviceKey = fallbackDeviceKey
    }
}

public extension String {
    func nonEmptyOr(_ fallback: String) -> String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    var urlQueryEncoded: String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }
}
