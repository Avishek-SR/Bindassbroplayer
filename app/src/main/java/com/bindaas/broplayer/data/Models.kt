package com.bindaas.broplayer.data

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

enum class PlaylistType {
    M3U_URL,
    XTREAM,
    LOCAL_M3U
}

enum class MediaSection {
    LIVE,
    MOVIES,
    SERIES
}

enum class SortOrder(val label: String) {
    ADDED("Recently Updated"),
    DEFAULT("Default Order"),
    NUMBER("Order by Number"),
    NAME_ASC("Order by A-Z"),
    NAME_DESC("Order by Z-A"),
    RATING("Top Rated")
}

data class SavedPlaylist(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val type: PlaylistType = PlaylistType.M3U_URL,
    val m3uUrl: String = "",
    val serverUrl: String = "",
    val username: String = "",
    val password: String = "",
    val rawM3uText: String = "",
    val status: String = "Ready",
    val expiryDate: String = "Unlimited",
    val expTimestamp: Long? = null,
    val activeCons: Int? = null,
    val maxCons: Int? = null,
    val isTrial: Boolean = false,
    val channelsCount: Int = 0,
    val moviesCount: Int = 0,
    val seriesCount: Int = 0,
    val lastCheckedAt: Long = System.currentTimeMillis(),
    val isWorking: Boolean = true,
    val serverTimezone: String = "UTC",
    val cloudId: Long = 0L,
    val isProtected: Boolean = false,
    val isDemo: Boolean = false
) {
    fun effectiveExportUrl(): String {
        if (m3uUrl.isNotBlank()) return m3uUrl.trim()
        if (serverUrl.isNotBlank() && username.isNotBlank()) {
            val base = serverUrl.trim().trimEnd('/')
            return "$base/get.php?username=${username.trim()}&password=${password.trim()}&type=m3u_plus&output=ts"
        }
        return ""
    }

    fun formattedExpiry(): String {
        val ts = expTimestamp
        if (ts != null && ts > 0L) {
            val nowSec = System.currentTimeMillis() / 1000L
            val days = ((ts - nowSec) / 86400L).toInt()
            val dateStr = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(ts * 1000L))
            return if (days >= 0) "$dateStr (${days}d)" else "$dateStr (Expired)"
        }
        return expiryDate.ifBlank { "unlimited" }
    }
}

data class MediaCategory(
    val id: String,
    val name: String,
    val count: Int = 0
)

data class LiveChannel(
    val id: String,
    val num: Int,
    val name: String,
    val streamUrl: String,
    val logoUrl: String = "",
    val categoryId: String = "uncategorized",
    val categoryName: String = "Uncategorized",
    val epgId: String = "",
    val streamIdInt: Int? = null,
    val tvArchive: Boolean = false,
    val tvArchiveDurationDays: Int = 0
)

data class VodMovie(
    val id: String,
    val num: Int,
    val name: String,
    val streamUrl: String,
    val posterUrl: String = "",
    val categoryId: String = "uncategorized",
    val categoryName: String = "Uncategorized",
    val containerExt: String = "mp4",
    val rating: String = "",
    val plot: String = "",
    val addedTimestamp: Long = 0L,
    val duration: String = "",
    val genre: String = "",
    val cast: String = "",
    val director: String = "",
    val releaseDate: String = "",
    val backdropUrl: String = ""
)

data class SeriesItem(
    val id: String,
    val num: Int,
    val name: String,
    val coverUrl: String = "",
    val categoryId: String = "uncategorized",
    val categoryName: String = "Uncategorized",
    val rating: String = "",
    val plot: String = "",
    val genre: String = "",
    val cast: String = "",
    val releaseDate: String = "",
    val addedTimestamp: Long = 0L,
    val director: String = "",
    val backdropUrl: String = "",
    val episodeRunTime: String = ""
)

data class SeriesEpisode(
    val id: String,
    val seasonNum: Int,
    val episodeNum: Int,
    val title: String,
    val streamUrl: String,
    val containerExt: String = "mp4",
    val duration: String = ""
)

data class SeriesSeasonGroup(
    val seasonNum: Int,
    val episodes: List<SeriesEpisode>
)

data class LoadedPlaylistContent(
    val liveCategories: List<MediaCategory> = emptyList(),
    val liveChannels: List<LiveChannel> = emptyList(),
    val vodCategories: List<MediaCategory> = emptyList(),
    val vodMovies: List<VodMovie> = emptyList(),
    val seriesCategories: List<MediaCategory> = emptyList(),
    val seriesItems: List<SeriesItem> = emptyList(),
    val isXtreamBacked: Boolean = false
)

data class FavoriteEntry(
    val key: String,
    val section: MediaSection,
    val title: String,
    val streamUrl: String = "",
    val posterUrl: String = "",
    val itemId: String = ""
)

data class ResumeEntry(
    val key: String,
    val section: MediaSection,
    val playlistId: String,
    val title: String,
    val subtitle: String = "",
    val streamUrl: String,
    val posterUrl: String = "",
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val updatedAt: Long = System.currentTimeMillis()
)

data class AppSettings(
    val userAgent: String = "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)",
    val useOttHeaders: Boolean = true,
    val xtreamLiveFormat: String = "ts",
    val verifyBeforeSave: Boolean = true,
    val allowInsecureTls: Boolean = true,
    val aspectMode: Int = 0,
    val pipAutoEnter: Boolean = true,
    val parentalEnabled: Boolean = true,
    val parentalUserConfigured: Boolean = false,
    val parentalPin: String = "0000",
    val parentalLockAdultAuto: Boolean = true,
    val parentalHideAdultCategories: Boolean = false,
    val parentalHideCfgV22: Boolean = false,
    val parentalLockedCategoryIds: Set<String> = emptySet(),
    val savedMoviesSort: String = SortOrder.ADDED.name,
    val savedSeriesSort: String = SortOrder.ADDED.name,
    val preferredLanguage: String = "",
    val layoutMode: Int = 0,
    val hiddenLiveCategoryIds: Set<String> = emptySet(),
    val hiddenVodCategoryIds: Set<String> = emptySet(),
    val hiddenSeriesCategoryIds: Set<String> = emptySet(),
    val liveChannelSort: Int = 0,
    val externalPlayerMode: Int = 0,
    val autoUpdateMode: Int = 0,
    val use24HourTime: Boolean = false,
    val subtitlesEnabled: Boolean = false,
    val subtitleLanguage: String = "",
    val subtitleTextScale: Int = 1,
    val deviceType: Int = 0
)

data class PlaybackRequest(
    val key: String,
    val title: String,
    val subtitle: String,
    val section: MediaSection,
    val streamUrl: String,
    val fallbackUrl: String = "",
    val posterUrl: String = "",
    val isLive: Boolean,
    val startPositionMs: Long = 0L,
    val channelQueue: List<LiveChannel> = emptyList(),
    val currentQueueIndex: Int = -1,
    val fromCatchup: Boolean = false
)

data class EpgProgram(
    val title: String,
    val start: String = "",
    val end: String = "",
    val description: String = "",
    val startEpoch: Long = 0L,
    val stopEpoch: Long = 0L,
    val hasArchive: Boolean = false
)

data class CustomOrderData(
    val liveCategoryOrder: List<String> = emptyList(),
    val vodCategoryOrder: List<String> = emptyList(),
    val seriesCategoryOrder: List<String> = emptyList(),
    val liveChannelOrders: Map<String, List<String>> = emptyMap()
)

data class CastMember(
    val name: String,
    val role: String = "Cast",
    val photoUrl: String = ""
)

data class VodRichDetail(
    val movieId: String,
    val plot: String = "",
    val genre: String = "",
    val castText: String = "",
    val director: String = "",
    val releaseDate: String = "",
    val duration: String = "",
    val rating: String = "",
    val backdropUrl: String = "",
    val addedTimestamp: Long = 0L,
    val castMembers: List<CastMember> = emptyList(),
    val isLoading: Boolean = false
)

data class SeriesRichDetail(
    val seriesId: String,
    val plot: String = "",
    val genre: String = "",
    val castText: String = "",
    val director: String = "",
    val releaseDate: String = "",
    val rating: String = "",
    val duration: String = "",
    val backdropUrl: String = "",
    val addedTimestamp: Long = 0L,
    val castMembers: List<CastMember> = emptyList(),
    val seasons: List<SeriesSeasonGroup> = emptyList(),
    val isLoading: Boolean = false
)

data class DownloadTaskInfo(
    val key: String,
    val dmId: Long,
    val title: String,
    val subtitle: String = "",
    val streamUrl: String = "",
    val fileName: String = "",
    val status: Int = 1,
    val bytesDownloaded: Long = 0L,
    val bytesTotal: Long = 0L,
    val localUri: String = "",
    val speedBytesPerSec: Long = 0L,
    val lastUpdatedAtMs: Long = 0L
) {
    val progressPercent: Int
        get() = if (bytesTotal > 0L) ((bytesDownloaded * 100L) / bytesTotal).toInt().coerceIn(0, 100) else 0
    val isCompleted: Boolean
        get() = status == 8
    val isFailed: Boolean
        get() = status == 16
    val isActive: Boolean
        get() = status == 1 || status == 2 || status == 4
}

data class ApkDownloadStatus(
    val dmId: Long = -1L,
    val versionCode: Int = 0,
    val versionName: String = "",
    val fileName: String = "",
    val status: Int = 0,
    val bytesDownloaded: Long = 0L,
    val bytesTotal: Long = 0L,
    val speedBytesPerSec: Long = 0L,
    val localUri: String = "",
    val savedDisplayPath: String = ""
) {
    val progressPercent: Int
        get() = if (bytesTotal > 0L) ((bytesDownloaded * 100L) / bytesTotal).toInt().coerceIn(0, 100) else 0
    val isActive: Boolean
        get() = dmId > 0L && (status == 1 || status == 2 || status == 4)
    val isCompleted: Boolean
        get() = dmId > 0L && status == 8 && localUri.isNotBlank()
    val isFailed: Boolean
        get() = dmId > 0L && status == 16
}

data class DeviceLicenseInfo(
    val macAddress: String = "",
    val deviceKey: String = "",
    val hardwareFingerprint: String = "",
    val status: String = "trial",
    val statusLabel: String = "7-Day Trial",
    val isAllowed: Boolean = true,
    val isTrial: Boolean = true,
    val isLifetime: Boolean = false,
    val daysRemaining: Int = 7,
    val hoursRemaining: Int = 168,
    val trialStartedAtMs: Long = 0L,
    val expiresAtMs: Long = 0L,
    val expiresDisplay: String = "",
    val portalUrl: String = "https://broplayer.online/broplayer/",
    val qrLoginUrl: String = "",
    val lastSyncedAtMs: Long = 0L,
    val demoRemoved: Boolean = false,
    val demoPlaylistUrl: String = "https://broplayer.online/broplayer/demo.m3u"
) {
    fun effectiveQrUrl(): String {
        if (qrLoginUrl.isNotBlank()) return qrLoginUrl
        if (macAddress.isNotBlank() && deviceKey.isNotBlank()) {
            return "${portalUrl.trimEnd('/')}/?mac=$macAddress&key=$deviceKey"
        }
        return portalUrl
    }
}

data class AppUpdateInfo(
    val versionCode: Int = 0,
    val versionName: String = "",
    val downloadUrl: String = "",
    val releaseNotes: String = "",
    val forceUpdate: Boolean = false
)

data class SupportContactInfo(
    val whatsappNumber: String = "916281606881",
    val telegramHandle: String = "@Bindaas_provider",
    val supportEmail: String = "support@broplayer.online"
)

data class AppNotificationItem(
    val id: Long = 0L,
    val title: String = "",
    val message: String = "",
    val audience: String = "ALL",
    val senderName: String = "Owner",
    val createdAt: String = "",
    val isRead: Boolean = false
)
