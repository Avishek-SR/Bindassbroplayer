package com.bindaas.broplayer.data

import android.content.Context
import com.google.gson.Gson
import com.google.gson.GsonBuilder
import com.google.gson.reflect.TypeToken
import java.io.File

class StorageManager(context: Context) {
    private val appCtx = context.applicationContext
    private val dir: File = appCtx.filesDir
    private val prefs = appCtx.getSharedPreferences("bindaas_bro_player_prefs", Context.MODE_PRIVATE)
    private val gson: Gson = GsonBuilder().create()

    private val playlistsFile = File(dir, "saved_playlists.json")
    private val activeIdFile = File(dir, "active_playlist_id.txt")
    private val cachedContentFile = File(dir, "cached_active_content.json")
    private val favoritesFile = File(dir, "favorites.json")
    private val resumeFile = File(dir, "resume_history.json")
    private val settingsFile = File(dir, "settings.json")
    private val customOrdersFile = File(dir, "custom_sort_orders.json")
    private val deviceLicenseFile = File(dir, "device_license.json")

    private data class CachedPlaylistBundle(
        val playlistId: String = "",
        val content: LoadedPlaylistContent = LoadedPlaylistContent()
    )

    fun loadPlaylists(): List<SavedPlaylist> {
        return readJsonList(playlistsFile, object : TypeToken<List<SavedPlaylist>>() {})
    }

    fun savePlaylists(list: List<SavedPlaylist>) {
        writeJson(playlistsFile, list)
    }

    fun upsertPlaylists(incoming: List<SavedPlaylist>): List<SavedPlaylist> {
        val existing = loadPlaylists().toMutableList()
        for (item in incoming) {
            val exportKey = item.effectiveExportUrl().lowercase()
            val matchIdx = existing.indexOfFirst {
                it.id == item.id ||
                    (item.cloudId > 0L && it.cloudId == item.cloudId) ||
                    (exportKey.isNotBlank() && it.effectiveExportUrl().lowercase() == exportKey)
            }
            if (matchIdx >= 0) {
                val prev = existing[matchIdx]
                val isCloudStub = item.status == "Cloud Synced"
                val hasIncomingExpiry = item.expTimestamp != null ||
                    (item.expiryDate.isNotBlank() && !item.expiryDate.equals("Unlimited", ignoreCase = true))
                existing[matchIdx] = item.copy(
                    id = prev.id,
                    cloudId = if (item.cloudId > 0L) item.cloudId else prev.cloudId,
                    isProtected = item.isProtected || prev.isProtected,
                    m3uUrl = item.m3uUrl.ifBlank { prev.m3uUrl },
                    serverUrl = item.serverUrl.ifBlank { prev.serverUrl },
                    username = item.username.ifBlank { prev.username },
                    password = item.password.ifBlank { prev.password },
                    rawM3uText = item.rawM3uText.ifBlank { prev.rawM3uText },
                    status = if (isCloudStub && prev.status.isNotBlank() && prev.status != "Ready" && prev.status != "Cloud Synced") prev.status else item.status,
                    expTimestamp = item.expTimestamp ?: prev.expTimestamp,
                    expiryDate = if (hasIncomingExpiry) item.expiryDate else prev.expiryDate,
                    activeCons = item.activeCons ?: prev.activeCons,
                    maxCons = item.maxCons ?: prev.maxCons,
                    isTrial = item.isTrial || prev.isTrial,
                    channelsCount = if (item.channelsCount > 0) item.channelsCount else prev.channelsCount,
                    moviesCount = if (item.moviesCount > 0) item.moviesCount else prev.moviesCount,
                    seriesCount = if (item.seriesCount > 0) item.seriesCount else prev.seriesCount,
                    serverTimezone = item.serverTimezone.takeIf { it.isNotBlank() && it != "UTC" } ?: prev.serverTimezone,
                    lastCheckedAt = if (isCloudStub && prev.lastCheckedAt > 0L) prev.lastCheckedAt else item.lastCheckedAt
                )
            } else {
                existing.add(0, item)
            }
        }
        savePlaylists(existing)
        return existing
    }

    fun deletePlaylist(id: String): List<SavedPlaylist> {
        val updated = loadPlaylists().filterNot { it.id == id }
        savePlaylists(updated)
        if (loadActivePlaylistId() == id) {
            saveActivePlaylistId(updated.firstOrNull()?.id ?: "")
        }
        return updated
    }

    fun loadActivePlaylistId(): String {
        val fromPrefs = prefs.getString("active_playlist_id", "")?.trim().orEmpty()
        if (fromPrefs.isNotEmpty()) return fromPrefs
        return try {
            if (activeIdFile.exists()) activeIdFile.readText().trim() else ""
        } catch (_: Exception) {
            ""
        }
    }

    fun saveActivePlaylistId(id: String) {
        try {
            prefs.edit().putString("active_playlist_id", id).commit()
            activeIdFile.writeText(id)
        } catch (_: Exception) {
        }
    }

    fun saveCachedContent(playlistId: String, content: LoadedPlaylistContent) {
        try {
            val bundle = CachedPlaylistBundle(playlistId = playlistId, content = content)
            cachedContentFile.bufferedWriter().use { writer ->
                gson.toJson(bundle, writer)
            }
        } catch (_: Exception) {
        }
    }

    @Suppress("UNNECESSARY_SAFE_CALL", "USELESS_ELVIS")
    fun loadCachedContent(playlistId: String): LoadedPlaylistContent? {
        return try {
            if (!cachedContentFile.exists()) return null
            val bundle = cachedContentFile.bufferedReader().use { reader ->
                gson.fromJson(reader, CachedPlaylistBundle::class.java)
            }
            if (bundle == null || bundle.playlistId != playlistId) return null
            val c = bundle.content
            val safeMovies = (c.vodMovies ?: emptyList()).map { mv ->
                val dur: String? = mv.duration
                val gen: String? = mv.genre
                val cst: String? = mv.cast
                val dir: String? = mv.director
                val rel: String? = mv.releaseDate
                val bg: String? = mv.backdropUrl
                val plt: String? = mv.plot
                if (dur != null && gen != null && cst != null && dir != null && rel != null && bg != null && plt != null) {
                    mv
                } else {
                    mv.copy(
                        plot = plt.orEmpty(),
                        duration = dur.orEmpty(),
                        genre = gen.orEmpty(),
                        cast = cst.orEmpty(),
                        director = dir.orEmpty(),
                        releaseDate = rel.orEmpty(),
                        backdropUrl = bg.orEmpty()
                    )
                }
            }
            val safeSeries = (c.seriesItems ?: emptyList()).map { sr ->
                val dir: String? = sr.director
                val bg: String? = sr.backdropUrl
                val rt: String? = sr.episodeRunTime
                if (dir != null && bg != null && rt != null) sr
                else sr.copy(
                    director = dir.orEmpty(),
                    backdropUrl = bg.orEmpty(),
                    episodeRunTime = rt.orEmpty()
                )
            }
            LoadedPlaylistContent(
                liveCategories = c.liveCategories ?: emptyList(),
                liveChannels = c.liveChannels ?: emptyList(),
                vodCategories = c.vodCategories ?: emptyList(),
                vodMovies = safeMovies,
                seriesCategories = c.seriesCategories ?: emptyList(),
                seriesItems = safeSeries,
                isXtreamBacked = c.isXtreamBacked
            )
        } catch (_: Exception) {
            null
        }
    }

    fun loadFavorites(): List<FavoriteEntry> {
        return readJsonList(favoritesFile, object : TypeToken<List<FavoriteEntry>>() {})
    }

    fun saveFavorites(list: List<FavoriteEntry>) {
        writeJson(favoritesFile, list)
    }

    fun loadResumeHistory(): List<ResumeEntry> {
        return readJsonList(resumeFile, object : TypeToken<List<ResumeEntry>>() {})
            .sortedByDescending { it.updatedAt }
    }

    fun upsertResume(entry: ResumeEntry): List<ResumeEntry> {
        val current = loadResumeHistory().filterNot { it.key == entry.key }.toMutableList()
        current.add(0, entry)
        val trimmed = current.take(120)
        writeJson(resumeFile, trimmed)
        return trimmed
    }

    fun clearResumeHistory(section: MediaSection? = null) {
        if (section == null) {
            writeJson(resumeFile, emptyList<ResumeEntry>())
        } else {
            val remaining = loadResumeHistory().filterNot { it.section == section }
            writeJson(resumeFile, remaining)
        }
    }

    @Suppress("UNNECESSARY_SAFE_CALL", "USELESS_ELVIS")
    fun loadSettings(): AppSettings {
        return try {
            if (!settingsFile.exists()) return AppSettings()
            val text = settingsFile.readText()
            val parsed = gson.fromJson(text, AppSettings::class.java) ?: return AppSettings()
            val obj = gson.fromJson(text, com.google.gson.JsonObject::class.java)
            val uaRaw: String? = parsed.userAgent
            val fmtRaw: String? = parsed.xtreamLiveFormat
            val pinRaw: String? = parsed.parentalPin
            val lockedRaw: Set<String>? = parsed.parentalLockedCategoryIds
            val langRaw: String? = parsed.preferredLanguage
            val hiddenLiveRaw: Set<String>? = parsed.hiddenLiveCategoryIds
            val hiddenVodRaw: Set<String>? = parsed.hiddenVodCategoryIds
            val hiddenSeriesRaw: Set<String>? = parsed.hiddenSeriesCategoryIds
            val subLangRaw: String? = parsed.subtitleLanguage
            val hasUserCfg = obj != null && obj.has("parentalUserConfigured") && obj.get("parentalUserConfigured").asBoolean
            val hasHideCfgV22 = obj != null && obj.has("parentalHideCfgV22") && obj.get("parentalHideCfgV22").asBoolean
            val movSortRaw: String? = parsed.savedMoviesSort
            val serSortRaw: String? = parsed.savedSeriesSort
            AppSettings(
                userAgent = uaRaw?.takeIf { it.isNotBlank() } ?: "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)",
                useOttHeaders = parsed.useOttHeaders,
                xtreamLiveFormat = fmtRaw?.takeIf { it.isNotBlank() } ?: "ts",
                verifyBeforeSave = parsed.verifyBeforeSave,
                allowInsecureTls = parsed.allowInsecureTls,
                aspectMode = parsed.aspectMode,
                pipAutoEnter = if (obj != null && obj.has("pipAutoEnter")) parsed.pipAutoEnter else true,
                parentalEnabled = if (hasUserCfg) parsed.parentalEnabled else true,
                parentalUserConfigured = hasUserCfg,
                parentalPin = pinRaw?.takeIf { it.length == 4 && it.all(Char::isDigit) } ?: "0000",
                parentalLockAdultAuto = if (obj != null && obj.has("parentalLockAdultAuto")) parsed.parentalLockAdultAuto else true,
                parentalHideAdultCategories = if (hasHideCfgV22) parsed.parentalHideAdultCategories else false,
                parentalHideCfgV22 = hasHideCfgV22,
                parentalLockedCategoryIds = lockedRaw?.toSet() ?: emptySet(),
                savedMoviesSort = movSortRaw?.takeIf { s -> SortOrder.entries.any { it.name == s } } ?: SortOrder.ADDED.name,
                savedSeriesSort = serSortRaw?.takeIf { s -> SortOrder.entries.any { it.name == s } } ?: SortOrder.ADDED.name,
                preferredLanguage = langRaw ?: "",
                layoutMode = parsed.layoutMode,
                hiddenLiveCategoryIds = hiddenLiveRaw?.toSet() ?: emptySet(),
                hiddenVodCategoryIds = hiddenVodRaw?.toSet() ?: emptySet(),
                hiddenSeriesCategoryIds = hiddenSeriesRaw?.toSet() ?: emptySet(),
                liveChannelSort = parsed.liveChannelSort,
                externalPlayerMode = parsed.externalPlayerMode,
                autoUpdateMode = parsed.autoUpdateMode,
                use24HourTime = parsed.use24HourTime,
                subtitlesEnabled = parsed.subtitlesEnabled,
                subtitleLanguage = subLangRaw ?: "",
                subtitleTextScale = if (obj != null && obj.has("subtitleTextScale")) parsed.subtitleTextScale else 1,
                deviceType = parsed.deviceType
            )
        } catch (_: Exception) {
            AppSettings()
        }
    }

    fun saveSettings(settings: AppSettings) {
        writeJson(settingsFile, settings)
    }

    @Suppress("UNNECESSARY_SAFE_CALL", "USELESS_ELVIS")
    fun loadCustomOrders(playlistId: String): CustomOrderData {
        if (playlistId.isBlank()) return CustomOrderData()
        return try {
            if (!customOrdersFile.exists()) return CustomOrderData()
            val mapType = object : TypeToken<Map<String, CustomOrderData>>() {}.type
            val map: Map<String, CustomOrderData> = customOrdersFile.bufferedReader().use {
                gson.fromJson(it, mapType) ?: emptyMap()
            }
            val raw = map[playlistId] ?: return CustomOrderData()
            CustomOrderData(
                liveCategoryOrder = raw.liveCategoryOrder ?: emptyList(),
                vodCategoryOrder = raw.vodCategoryOrder ?: emptyList(),
                seriesCategoryOrder = raw.seriesCategoryOrder ?: emptyList(),
                liveChannelOrders = raw.liveChannelOrders ?: emptyMap()
            )
        } catch (_: Exception) {
            CustomOrderData()
        }
    }

    fun saveCustomOrders(playlistId: String, data: CustomOrderData) {
        if (playlistId.isBlank()) return
        try {
            val mapType = object : TypeToken<MutableMap<String, CustomOrderData>>() {}.type
            val current: MutableMap<String, CustomOrderData> = if (customOrdersFile.exists()) {
                customOrdersFile.bufferedReader().use {
                    gson.fromJson<MutableMap<String, CustomOrderData>>(it, mapType)
                } ?: mutableMapOf()
            } else {
                mutableMapOf()
            }
            current[playlistId] = data
            writeJson(customOrdersFile, current)
        } catch (_: Exception) {
        }
    }

    fun saveDeviceLicense(license: DeviceLicenseInfo) {
        writeJson(deviceLicenseFile, license)
    }

    fun loadDeviceLicense(): DeviceLicenseInfo? {
        return try {
            if (!deviceLicenseFile.exists()) return null
            deviceLicenseFile.bufferedReader().use { reader ->
                gson.fromJson(reader, DeviceLicenseInfo::class.java)
            }
        } catch (_: Exception) {
            null
        }
    }

    fun hasUserAddedRealPlaylist(): Boolean {
        return prefs.getBoolean("has_real_playlist", false)
    }

    fun setUserAddedRealPlaylist(added: Boolean) {
        prefs.edit().putBoolean("has_real_playlist", added).apply()
    }

    fun exportAllPlaylistsText(): String {
        return loadPlaylists()
            .mapNotNull { it.effectiveExportUrl().takeIf { u -> u.isNotBlank() } }
            .distinct()
            .joinToString("\n")
    }

    private fun <T> readJsonList(file: File, token: TypeToken<List<T>>): List<T> {
        return try {
            if (!file.exists()) return emptyList()
            file.bufferedReader().use { reader ->
                gson.fromJson<List<T>>(reader, token.type) ?: emptyList()
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun writeJson(file: File, value: Any) {
        try {
            file.bufferedWriter().use { writer ->
                gson.toJson(value, writer)
            }
        } catch (_: Exception) {
        }
    }
}
