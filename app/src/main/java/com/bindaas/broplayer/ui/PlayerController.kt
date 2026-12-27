package com.bindaas.broplayer.ui

import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import com.bindaas.broplayer.BuildConfig
import com.bindaas.broplayer.data.ApkDownloadRegistry
import com.bindaas.broplayer.data.ApkDownloadStatus
import com.bindaas.broplayer.data.ApkUpdateService
import com.bindaas.broplayer.data.AppNotificationItem
import com.bindaas.broplayer.data.AppSettings
import com.bindaas.broplayer.data.AppUpdateInfo
import com.bindaas.broplayer.data.BatchDownloadRequest
import com.bindaas.broplayer.data.CustomOrderData
import com.bindaas.broplayer.data.DeviceIdentity
import com.bindaas.broplayer.data.DeviceIdentityManager
import com.bindaas.broplayer.data.DeviceLicenseInfo
import com.bindaas.broplayer.data.DownloadTaskInfo
import com.bindaas.broplayer.data.EpgProgram
import com.bindaas.broplayer.data.FavoriteEntry
import com.bindaas.broplayer.data.IptvRepository
import com.bindaas.broplayer.data.IstTimeHelper
import com.bindaas.broplayer.data.LiveChannel
import com.bindaas.broplayer.data.LoadedPlaylistContent
import com.bindaas.broplayer.data.M3uParser
import com.bindaas.broplayer.data.MediaSection
import com.bindaas.broplayer.data.PanelApiClient
import com.bindaas.broplayer.data.ParentalHelper
import com.bindaas.broplayer.data.PlaybackRequest
import com.bindaas.broplayer.data.PlaylistType
import com.bindaas.broplayer.data.ResumeEntry
import com.bindaas.broplayer.data.SavedPlaylist
import com.bindaas.broplayer.data.SeriesEpisode
import com.bindaas.broplayer.data.SeriesItem
import com.bindaas.broplayer.data.SeriesRichDetail
import com.bindaas.broplayer.data.SeriesSeasonGroup
import com.bindaas.broplayer.data.SortOrder
import com.bindaas.broplayer.data.StorageManager
import com.bindaas.broplayer.data.SupportContactInfo
import com.bindaas.broplayer.data.VideoDownloadManager
import com.bindaas.broplayer.data.VodMovie
import com.bindaas.broplayer.data.VodRichDetail
import java.io.File
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

sealed interface AppScreen {
    data object Home : AppScreen
    data class Browser(val section: MediaSection) : AppScreen
    data object Catchup : AppScreen
    data object Playlists : AppScreen
    data object Account : AppScreen
    data object Settings : AppScreen
    data class Player(val request: PlaybackRequest) : AppScreen
}

sealed interface ParentalModalMode {
    data class UnlockSession(
        val targetSection: MediaSection? = null,
        val targetCategoryId: String? = null,
        val targetLabel: String = "",
        val afterUnlock: (() -> Unit)? = null
    ) : ParentalModalMode
    data object EnableWithNewPin : ParentalModalMode
    data object ChangePin : ParentalModalMode
    data object DisableLock : ParentalModalMode
}

sealed interface PipCommand {
    data object TogglePlayPause : PipCommand
    data object SeekForward : PipCommand
    data object SeekBackward : PipCommand
    data object NextChannel : PipCommand
    data object PrevChannel : PipCommand
}

data class BindaasUiState(
    val currentScreen: AppScreen = AppScreen.Home,
    val playlists: List<SavedPlaylist> = emptyList(),
    val activePlaylist: SavedPlaylist? = null,
    val content: LoadedPlaylistContent = LoadedPlaylistContent(),
    val favorites: List<FavoriteEntry> = emptyList(),
    val resumeHistory: List<ResumeEntry> = emptyList(),
    val settings: AppSettings = AppSettings(),
    val isLoadingContent: Boolean = false,
    val loadingStatus: String = "",
    val batchImportProgress: String = "",
    val isBatchImporting: Boolean = false,
    val selectedSeriesForDetail: SeriesItem? = null,
    val selectedSeriesRichDetail: SeriesRichDetail? = null,
    val selectedSeriesSeasons: List<SeriesSeasonGroup> = emptyList(),
    val isLoadingSeriesDetail: Boolean = false,
    val selectedMovieForDetail: VodMovie? = null,
    val selectedVodRichDetail: VodRichDetail? = null,
    val selectedPersonName: String? = null,
    val personRelatedMovies: List<VodMovie> = emptyList(),
    val personRelatedSeries: List<SeriesItem> = emptyList(),
    val isSearchingPerson: Boolean = false,
    val selectedLiveChannelId: String? = null,
    val selectedCategoryBySection: Map<MediaSection, String> = emptyMap(),
    val searchQueryBySection: Map<MediaSection, String> = emptyMap(),
    val sortOrderBySection: Map<MediaSection, SortOrder> = emptyMap(),
    val customOrders: CustomOrderData = CustomOrderData(),
    val downloads: Map<String, DownloadTaskInfo> = emptyMap(),
    val showDownloadsDialog: Boolean = false,
    val parentalUnlocked: Boolean = false,
    val unlockedAdultCategoryKey: String? = null,
    val parentalModalMode: ParentalModalMode? = null,
    val showCategoryLockManager: Boolean = false,
    val showParentalHub: Boolean = false,
    val epgPrograms: List<EpgProgram> = emptyList(),
    val isLoadingEpg: Boolean = false,
    val isLiveFullscreen: Boolean = false,
    val statusBanner: String = "",
    val deviceLicense: DeviceLicenseInfo = DeviceLicenseInfo(),
    val isCloudSyncing: Boolean = false,
    val showTrialExpiredGate: Boolean = false,
    val availableAppUpdate: AppUpdateInfo? = null,
    val showAppUpdateDialog: Boolean = false,
    val isDownloadingAppUpdate: Boolean = false,
    val appUpdateDownloadProgress: Int = 0,
    val apkDownloadStatus: ApkDownloadStatus = ApkDownloadStatus(),
    val isTvDevice: Boolean = false,
    val supportContact: SupportContactInfo = SupportContactInfo(),
    val notifications: List<AppNotificationItem> = emptyList(),
    val unreadNotificationsCount: Int = 0,
    val showNotificationsDialog: Boolean = false,
    val showContactDialog: Boolean = false
)

const val CATEGORY_RESUME = "__resume__"
const val CATEGORY_ALL = "__all__"
const val CATEGORY_FAVORITES = "__favorites__"

class PlayerController(context: Context) {
    private val appCtx = context.applicationContext
    private val storage = StorageManager(appCtx)
    private val repo = IptvRepository()
    private val downloadManager = VideoDownloadManager(appCtx)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private var sharedLivePlayer: ExoPlayer? = null
    private var sharedLiveStreamUrl: String = ""

    private val _state = MutableStateFlow(BindaasUiState())
    val state: StateFlow<BindaasUiState> = _state.asStateFlow()

    private val vodDetailCache = ConcurrentHashMap<String, VodRichDetail>()
    private val seriesDetailCache = ConcurrentHashMap<String, SeriesRichDetail>()
    @Volatile
    private var cachedIdentity: DeviceIdentity? = null

    @OptIn(UnstableApi::class)
    fun acquireLivePlayer(settings: AppSettings): ExoPlayer {
        sharedLivePlayer?.let { return it }
        val headers = LinkedHashMap<String, String>()
        if (settings.useOttHeaders || settings.userAgent.startsWith("OTTPlayer")) {
            headers["X-Requested-With"] = "com.ottplayermobile"
            headers["Referer"] = "https://ottplayer.tv/"
        }
        val httpFactory = DefaultHttpDataSource.Factory()
            .setUserAgent(settings.userAgent.ifBlank { "VLC/3.0.20 LibVLC/3.0.20" })
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
            .apply { if (headers.isNotEmpty()) setDefaultRequestProperties(headers) }

        val dataSourceFactory = DefaultDataSource.Factory(appCtx, httpFactory)
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(3_500, 25_000, 1_000, 2_000)
            .build()

        return ExoPlayer.Builder(appCtx)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
            .setLoadControl(loadControl)
            .build()
            .apply {
                val trackBuilder = trackSelectionParameters.buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, !settings.subtitlesEnabled)
                if (settings.preferredLanguage.isNotBlank()) {
                    trackBuilder.setPreferredAudioLanguage(settings.preferredLanguage)
                }
                if (settings.subtitleLanguage.isNotBlank()) {
                    trackBuilder.setPreferredTextLanguage(settings.subtitleLanguage)
                }
                trackSelectionParameters = trackBuilder.build()
                playWhenReady = true
            }
            .also { sharedLivePlayer = it }
    }

    fun getSharedLiveUrl(): String = sharedLiveStreamUrl

    fun setSharedLiveUrl(url: String) {
        sharedLiveStreamUrl = url
    }

    fun pauseSharedLivePlayer() {
        sharedLivePlayer?.pause()
    }

    fun releaseLivePlayer() {
        sharedLivePlayer?.let { p ->
            try {
                p.stop()
                p.release()
            } catch (_: Exception) {
            }
        }
        sharedLivePlayer = null
        sharedLiveStreamUrl = ""
    }

    fun releaseAll() {
        releaseLivePlayer()
    }

    fun setSelectedLiveChannelId(channelId: String) {
        if (channelId.isNotBlank() && _state.value.selectedLiveChannelId != channelId) {
            _state.update { it.copy(selectedLiveChannelId = channelId) }
        }
    }

    fun setLiveFullscreen(fullscreen: Boolean) {
        if (_state.value.isLiveFullscreen != fullscreen) {
            _state.update { it.copy(isLiveFullscreen = fullscreen) }
        }
    }

    private val _pipCommands = MutableSharedFlow<PipCommand>(extraBufferCapacity = 16)
    val pipCommands: SharedFlow<PipCommand> = _pipCommands.asSharedFlow()

    private val _externalPlayEvents = MutableSharedFlow<Pair<PlaybackRequest, Int>>(extraBufferCapacity = 4)
    val externalPlayEvents: SharedFlow<Pair<PlaybackRequest, Int>> = _externalPlayEvents.asSharedFlow()

    private val _installApkEvents = MutableSharedFlow<Uri>(extraBufferCapacity = 2)
    val installApkEvents: SharedFlow<Uri> = _installApkEvents.asSharedFlow()

    private val _openPlayStoreUpdateEvents = MutableSharedFlow<String>(extraBufferCapacity = 2)
    val openPlayStoreUpdateEvents: SharedFlow<String> = _openPlayStoreUpdateEvents.asSharedFlow()

    fun sendPipCommand(cmd: PipCommand) {
        _pipCommands.tryEmit(cmd)
    }

    companion object {
        const val DEMO_PLAYLIST_ID = "demo_playlist_builtin"
    }

    private fun detectIsTvDevice(deviceTypeSetting: Int): Boolean {
        return when (deviceTypeSetting) {
            1 -> true
            2 -> false
            else -> {
                val uiModeTv = (appCtx.resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK) == Configuration.UI_MODE_TYPE_TELEVISION
                val hasLeanback = appCtx.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                val noTouch = !appCtx.packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
                uiModeTv || hasLeanback || noTouch
            }
        }
    }

    init {
        ApkDownloadRegistry.restoreFromPrefs(appCtx)

        scope.launch {
            downloadManager.tasks.collect { taskMap ->
                _state.update { it.copy(downloads = taskMap) }
            }
        }

        scope.launch {
            ApkDownloadRegistry.status.collect { apkSt ->
                _state.update { cur ->
                    val sameVersion = cur.availableAppUpdate == null || cur.availableAppUpdate.versionCode == apkSt.versionCode
                    cur.copy(
                        apkDownloadStatus = apkSt,
                        isDownloadingAppUpdate = sameVersion && apkSt.isActive,
                        appUpdateDownloadProgress = if (sameVersion) apkSt.progressPercent else 0
                    )
                }
                val availVer = _state.value.availableAppUpdate?.versionCode ?: 0
                if (apkSt.isCompleted && apkSt.versionCode > BuildConfig.VERSION_CODE && (availVer == 0 || apkSt.versionCode == availVer) && ApkDownloadRegistry.shouldAutoPrompt(appCtx, apkSt.versionCode)) {
                    ApkDownloadRegistry.markPrompted(appCtx, apkSt.versionCode)
                    runCatching { Uri.parse(apkSt.localUri) }.getOrNull()?.let { uri ->
                        _installApkEvents.tryEmit(uri)
                    }
                } else if (apkSt.isFailed && sameVersionOrIdle(apkSt.versionCode)) {
                    _state.update {
                        it.copy(
                            isDownloadingAppUpdate = false,
                            statusBanner = "APK update download failed. Tap Download & Install to retry."
                        )
                    }
                }
            }
        }

        scope.launch {
            val loaded = withContext(Dispatchers.IO) {
                var playlists = storage.loadPlaylists()
                var activeId = storage.loadActivePlaylistId()
                if (playlists.isEmpty() && !storage.hasUserAddedRealPlaylist()) {
                    val demo = createInitialDemoPlaylist()
                    if (demo != null) {
                        playlists = listOf(demo)
                        storage.savePlaylists(playlists)
                        activeId = demo.id
                        storage.saveActivePlaylistId(demo.id)
                    }
                }
                val active = playlists.firstOrNull { it.id == activeId } ?: playlists.firstOrNull()
                if (active != null && activeId != active.id) {
                    storage.saveActivePlaylistId(active.id)
                }
                val favorites = storage.loadFavorites()
                val resume = storage.loadResumeHistory()
                val settings = storage.loadSettings()
                val cached = active?.let { storage.loadCachedContent(it.id) }
                val customOrders = active?.let { storage.loadCustomOrders(it.id) } ?: CustomOrderData()
                val identity = DeviceIdentityManager.resolveIdentity(appCtx)
                cachedIdentity = identity
                val savedLicense = storage.loadDeviceLicense()
                val initialLicense = buildInitialLocalLicense(identity, savedLicense)
                if (savedLicense == null) {
                    storage.saveDeviceLicense(initialLicense)
                }
                Tuple8(playlists, active, favorites, resume, settings, cached, customOrders, initialLicense)
            }

            val playlists = loaded.a
            val active = loaded.b
            val favorites = loaded.c
            val resume = loaded.d
            val settings = loaded.e
            val cached = loaded.f
            val customOrders = loaded.g
            val initialLicense = loaded.h
            val restoredSorts = mapOf(
                MediaSection.MOVIES to (SortOrder.entries.firstOrNull { it.name == settings.savedMoviesSort } ?: SortOrder.ADDED),
                MediaSection.SERIES to (SortOrder.entries.firstOrNull { it.name == settings.savedSeriesSort } ?: SortOrder.ADDED)
            )
            val hasCache = cached != null && (
                cached.liveChannels.isNotEmpty() ||
                    cached.vodMovies.isNotEmpty() ||
                    cached.seriesItems.isNotEmpty()
                )

            val shouldRefresh = active != null && (
                !hasCache ||
                    settings.autoUpdateMode == 1 ||
                    (settings.autoUpdateMode == 0 && (System.currentTimeMillis() - active.lastCheckedAt > 24L * 3600_000L))
                )

            _state.value = BindaasUiState(
                currentScreen = if (active == null) AppScreen.Playlists else AppScreen.Home,
                playlists = playlists,
                activePlaylist = active,
                content = cached ?: LoadedPlaylistContent(),
                favorites = favorites,
                resumeHistory = resume,
                settings = settings,
                sortOrderBySection = restoredSorts,
                customOrders = customOrders,
                isTvDevice = detectIsTvDevice(settings.deviceType),
                isLoadingContent = active != null && !hasCache,
                loadingStatus = if (active != null && !hasCache) "Loading ${active.name}..." else "",
                deviceLicense = initialLicense,
                showTrialExpiredGate = !initialLicense.isAllowed && active != null
            )

            syncDeviceWithPanel(showToast = false)
            checkForAppUpdate(manualCheck = false)

            if (shouldRefresh && initialLicense.isAllowed) {
                active?.let { loadPlaylistContent(it) }
            }
        }
    }

    private data class Tuple8<A, B, C, D, E, F, G, H>(
        val a: A, val b: B, val c: C, val d: D, val e: E, val f: F, val g: G, val h: H
    )

    private fun buildInitialLocalLicense(identity: DeviceIdentity, saved: DeviceLicenseInfo?): DeviceLicenseInfo {
        val now = System.currentTimeMillis()
        if (saved != null && saved.macAddress.isNotBlank() && saved.deviceKey.isNotBlank()) {
            if (!saved.isLifetime && saved.expiresAtMs > 0L && now > saved.expiresAtMs) {
                return saved.copy(
                    status = "expired",
                    statusLabel = "Expired",
                    isAllowed = false,
                    isTrial = false,
                    daysRemaining = 0,
                    hoursRemaining = 0
                )
            }
            return saved
        }
        val sevenDaysMs = 7L * 86400_000L
        return DeviceLicenseInfo(
            macAddress = identity.macAddress,
            deviceKey = identity.fallbackDeviceKey,
            hardwareFingerprint = identity.hardwareFingerprint,
            status = "trial",
            statusLabel = "Trial (7d left)",
            isAllowed = true,
            isTrial = true,
            isLifetime = false,
            daysRemaining = 7,
            hoursRemaining = 168,
            trialStartedAtMs = now,
            expiresAtMs = now + sevenDaysMs,
            expiresDisplay = "7-Day Trial"
        )
    }

    fun dismissTrialExpiredGate() {
        _state.update { it.copy(showTrialExpiredGate = false) }
    }

    fun setShowNotificationsDialog(show: Boolean) {
        _state.update { it.copy(showNotificationsDialog = show, showContactDialog = if (show) false else it.showContactDialog) }
    }

    fun setShowContactDialog(show: Boolean) {
        _state.update { it.copy(showContactDialog = show, showNotificationsDialog = if (show) false else it.showNotificationsDialog) }
    }

    fun markNotificationRead(notificationId: Long) {
        val lic = _state.value.deviceLicense
        _state.update { cur ->
            val updated = cur.notifications.map { if (it.id == notificationId) it.copy(isRead = true) else it }
            cur.copy(notifications = updated, unreadNotificationsCount = updated.count { !it.isRead })
        }
        if (lic.macAddress.isNotBlank() && lic.deviceKey.isNotBlank()) {
            scope.launch {
                val synced = PanelApiClient.markNotificationRead(lic.macAddress, lic.deviceKey, notificationId)
                if (synced != null) {
                    _state.update { it.copy(notifications = synced.first, unreadNotificationsCount = synced.second) }
                }
            }
        }
    }

    fun markAllNotificationsRead() {
        val lic = _state.value.deviceLicense
        _state.update { cur ->
            val updated = cur.notifications.map { it.copy(isRead = true) }
            cur.copy(notifications = updated, unreadNotificationsCount = 0)
        }
        if (lic.macAddress.isNotBlank() && lic.deviceKey.isNotBlank()) {
            scope.launch {
                val synced = PanelApiClient.markNotificationRead(lic.macAddress, lic.deviceKey, 0L)
                if (synced != null) {
                    _state.update { it.copy(notifications = synced.first, unreadNotificationsCount = synced.second) }
                }
            }
        }
    }

    fun checkForAppUpdate(manualCheck: Boolean) {
        scope.launch {
            if (manualCheck) {
                _state.update { it.copy(statusBanner = "Checking for app updates...") }
            }
            val info = PanelApiClient.fetchLatestAppVersion()
            if (info != null && info.versionCode > BuildConfig.VERSION_CODE) {
                _state.update {
                    it.copy(
                        availableAppUpdate = info,
                        showAppUpdateDialog = true,
                        statusBanner = if (manualCheck) "Update available: v${info.versionName}" else it.statusBanner
                    )
                }
            } else if (manualCheck) {
                _state.update {
                    it.copy(statusBanner = "You are on the latest version (v${BuildConfig.VERSION_NAME})")
                }
            }
        }
    }

    private fun sameVersionOrIdle(versionCode: Int): Boolean {
        val avail = _state.value.availableAppUpdate?.versionCode ?: 0
        return avail == 0 || avail == versionCode
    }

    fun onSystemDownloadComplete(dmId: Long) {
        downloadManager.onSystemDownloadComplete(dmId)
    }

    fun dismissAppUpdateDialog() {
        val upd = _state.value.availableAppUpdate
        if (upd?.forceUpdate == true && !_state.value.isDownloadingAppUpdate) return
        _state.update { it.copy(showAppUpdateDialog = false) }
    }

    fun reopenAppUpdateDialog() {
        val cur = _state.value
        if (cur.availableAppUpdate != null) {
            _state.update { it.copy(showAppUpdateDialog = true) }
        } else {
            checkForAppUpdate(manualCheck = true)
        }
    }

    fun downloadAndInstallAppUpdate() {
        val info = _state.value.availableAppUpdate ?: return
        if (!BuildConfig.ENABLE_SELF_UPDATE) {
            _state.update { it.copy(showAppUpdateDialog = false) }
            _openPlayStoreUpdateEvents.tryEmit(BuildConfig.APPLICATION_ID)
            return
        }
        val cur = ApkDownloadRegistry.status.value
        if (cur.isCompleted && cur.versionCode == info.versionCode && cur.localUri.isNotBlank()) {
            ApkDownloadRegistry.markPrompted(appCtx, info.versionCode)
            runCatching { Uri.parse(cur.localUri) }.getOrNull()?.let { uri ->
                _installApkEvents.tryEmit(uri)
            }
            return
        }
        if (cur.isActive && cur.versionCode == info.versionCode) {
            return
        }
        ApkUpdateService.startDownload(appCtx, info)
        _state.update {
            it.copy(
                isDownloadingAppUpdate = true,
                appUpdateDownloadProgress = 0,
                statusBanner = "Fast background download started (saving to Downloads/BindaasBroPlayer)..."
            )
        }
    }

    fun preparePlaylistForEdit(playlist: SavedPlaylist, onReady: (SavedPlaylist) -> Unit) {
        val lic = _state.value.deviceLicense
        if (playlist.cloudId <= 0L || lic.macAddress.isBlank() || lic.deviceKey.isBlank()) {
            onReady(playlist)
            return
        }
        scope.launch {
            _state.update { it.copy(isCloudSyncing = true) }
            val res = PanelApiClient.fetchCloudPlaylists(lic.macAddress, lic.deviceKey)
            val matched = res.cloudPlaylists.firstOrNull { it.cloudId == playlist.cloudId }
            _state.update { it.copy(isCloudSyncing = false) }
            if (matched != null) {
                onReady(
                    playlist.copy(
                        name = matched.name,
                        type = matched.type,
                        m3uUrl = matched.m3uUrl,
                        serverUrl = matched.serverUrl,
                        username = matched.username,
                        password = matched.password,
                        isProtected = matched.isProtected
                    )
                )
            } else {
                onReady(playlist)
            }
        }
    }

    fun syncCloudNow() {
        syncDeviceWithPanel(showToast = true)
    }

    fun syncDeviceWithPanel(showToast: Boolean) {
        scope.launch {
            _state.update { it.copy(isCloudSyncing = true) }
            val identity = withContext(Dispatchers.IO) {
                cachedIdentity ?: DeviceIdentityManager.resolveIdentity(appCtx).also { cachedIdentity = it }
            }
            val result = PanelApiClient.registerOrSyncDevice(identity, BuildConfig.VERSION_NAME)
            if (!result.ok || result.license == null) {
                _state.update {
                    it.copy(
                        isCloudSyncing = false,
                        statusBanner = if (showToast) "Cloud sync failed: ${result.error}" else it.statusBanner
                    )
                }
                return@launch
            }

            val freshLicense = result.license
            withContext(Dispatchers.IO) {
                storage.saveDeviceLicense(freshLicense)
            }

            val merged = withContext(Dispatchers.IO) {
                mergeCloudAndLocalPlaylists(freshLicense, result.cloudPlaylists)
            }

            val curActive = _state.value.activePlaylist
            val updatedActive = curActive?.let { a -> merged.firstOrNull { it.id == a.id || (a.cloudId > 0L && it.cloudId == a.cloudId) } }
                ?: merged.firstOrNull()

            val switchedPlaylist = updatedActive != null && (curActive == null || curActive.id != updatedActive.id)
            if (switchedPlaylist && updatedActive != null) {
                storage.saveActivePlaylistId(updatedActive.id)
            }

            _state.update { cur ->
                val resolvedContact = result.supportContact?.let { c ->
                    SupportContactInfo(
                        whatsappNumber = c.whatsappNumber.ifBlank { cur.supportContact.whatsappNumber },
                        telegramHandle = c.telegramHandle.ifBlank { cur.supportContact.telegramHandle },
                        supportEmail = c.supportEmail.ifBlank { cur.supportContact.supportEmail }
                    )
                } ?: cur.supportContact
                cur.copy(
                    deviceLicense = freshLicense,
                    playlists = merged,
                    activePlaylist = updatedActive,
                    supportContact = resolvedContact,
                    notifications = result.notifications,
                    unreadNotificationsCount = result.unreadNotifications,
                    isCloudSyncing = false,
                    showTrialExpiredGate = !freshLicense.isAllowed && cur.currentScreen !is AppScreen.Playlists && cur.currentScreen !is AppScreen.Account,
                    statusBanner = if (showToast) "Synced • ${freshLicense.statusLabel} • ${merged.size} playlists" else cur.statusBanner
                )
            }

            if (switchedPlaylist && updatedActive != null && freshLicense.isAllowed) {
                loadPlaylistContent(updatedActive)
            } else if (
                updatedActive != null &&
                !updatedActive.isDemo &&
                updatedActive.type == PlaylistType.XTREAM &&
                updatedActive.expTimestamp == null &&
                freshLicense.isAllowed
            ) {
                val verified = withContext(Dispatchers.IO) {
                    repo.verifyPlaylist(updatedActive, _state.value.settings)
                }
                if (verified.expTimestamp != null || verified.expiryDate != updatedActive.expiryDate || verified.status != updatedActive.status) {
                    val refreshedList = withContext(Dispatchers.IO) { storage.upsertPlaylists(listOf(verified)) }
                    _state.update { cur ->
                        cur.copy(
                            playlists = refreshedList,
                            activePlaylist = if (cur.activePlaylist?.id == verified.id) verified else cur.activePlaylist
                        )
                    }
                }
            }
        }
    }

    private fun createInitialDemoPlaylist(): SavedPlaylist? {
        return try {
            val demoText = appCtx.assets.open("demo_playlist.m3u").bufferedReader().use { it.readText() }
            if (demoText.isBlank()) return null
            val parsed = M3uParser.parseM3uContent(demoText)
            SavedPlaylist(
                id = DEMO_PLAYLIST_ID,
                name = "Bindaas Demo Playlist (Preview)",
                type = PlaylistType.LOCAL_M3U,
                rawM3uText = demoText,
                status = "Demo Preview",
                expiryDate = "7-Day Trial",
                channelsCount = parsed.liveChannels.size,
                moviesCount = parsed.vodMovies.size,
                seriesCount = parsed.seriesItems.size,
                isTrial = true,
                isWorking = true,
                isDemo = true
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun removeDemoFromLocal() {
        storage.setUserAddedRealPlaylist(true)
        val remaining = storage.loadPlaylists().filterNot { it.isDemo || it.id == DEMO_PLAYLIST_ID }
        storage.savePlaylists(remaining)
    }

    private suspend fun mergeCloudAndLocalPlaylists(
        license: DeviceLicenseInfo,
        cloudList: List<SavedPlaylist>
    ): List<SavedPlaylist> {
        val hadCloudOrRemoved = license.demoRemoved || cloudList.isNotEmpty()
        if (hadCloudOrRemoved) {
            storage.setUserAddedRealPlaylist(true)
        }
        val local = storage.loadPlaylists()
            .filterNot { hadCloudOrRemoved && (it.isDemo || it.id == DEMO_PLAYLIST_ID) }
            .toMutableList()
        val cloudUrls = cloudList.mapNotNull { it.effectiveExportUrl().lowercase().takeIf(String::isNotBlank) }.toSet()
        val cloudIds = cloudList.map { it.cloudId }.filter { it > 0L }.toSet()

        // Remove previously cloud-originated items that were deleted on the website
        val filtered = local.filterNot { item ->
            item.cloudId > 0L && !cloudIds.contains(item.cloudId) && !cloudUrls.contains(item.effectiveExportUrl().lowercase())
        }.toMutableList()

        // Upsert cloud playlists into local list
        storage.savePlaylists(filtered)
        var afterUpsert = if (cloudList.isNotEmpty()) {
            storage.upsertPlaylists(cloudList)
        } else {
            filtered
        }

        // Push any local non-demo remote-URL playlists that haven't been saved to the website yet
        val missingOnCloud = afterUpsert.filter {
            !it.isDemo &&
                it.id != DEMO_PLAYLIST_ID &&
                it.type != PlaylistType.LOCAL_M3U &&
                it.cloudId == 0L &&
                it.effectiveExportUrl().isNotBlank() &&
                !cloudUrls.contains(it.effectiveExportUrl().lowercase())
        }
        if (missingOnCloud.isNotEmpty()) {
            val syncedBack = ArrayList<SavedPlaylist>()
            for (pl in missingOnCloud) {
                val res = PanelApiClient.savePlaylistToCloud(license.macAddress, license.deviceKey, pl)
                res.getOrNull()?.let { syncedBack.add(it) }
            }
            if (syncedBack.isNotEmpty()) {
                afterUpsert = storage.upsertPlaylists(syncedBack)
            }
        }
        return afterUpsert
    }

    private var moviesAutoRetriedForId: String = ""

    fun navigateTo(screen: AppScreen) {
        val isPlaybackRoute = screen is AppScreen.Browser || screen is AppScreen.Catchup || screen is AppScreen.Player
        if (isPlaybackRoute && !_state.value.deviceLicense.isAllowed) {
            releaseLivePlayer()
            _state.update {
                it.copy(
                    showTrialExpiredGate = true,
                    statusBanner = "7-day trial expired. Activate your MAC to unlock streaming."
                )
            }
            return
        }
        val stayingInLiveSession =
            (screen is AppScreen.Browser && screen.section == MediaSection.LIVE) ||
                (screen is AppScreen.Player && screen.request.isLive && !screen.request.fromCatchup)
        if (!stayingInLiveSession) {
            releaseLivePlayer()
        }
        _state.update { cur ->
            val clearAdult = when (screen) {
                is AppScreen.Home, is AppScreen.Catchup, is AppScreen.Playlists, is AppScreen.Settings, is AppScreen.Account -> true
                is AppScreen.Browser -> cur.unlockedAdultCategoryKey?.startsWith("${screen.section.name}:") != true
                else -> false
            }
            cur.copy(
                currentScreen = screen,
                isLiveFullscreen = false,
                unlockedAdultCategoryKey = if (clearAdult) null else cur.unlockedAdultCategoryKey,
                selectedSeriesForDetail = null,
                selectedSeriesRichDetail = null,
                selectedMovieForDetail = null,
                selectedVodRichDetail = null,
                selectedPersonName = null,
                showDownloadsDialog = false,
                parentalModalMode = null,
                showCategoryLockManager = false,
                showParentalHub = false
            )
        }
        if (screen is AppScreen.Browser && screen.section == MediaSection.MOVIES) {
            val s = _state.value
            val active = s.activePlaylist
            if (active != null && s.content.vodMovies.isEmpty() && !s.isLoadingContent && moviesAutoRetriedForId != active.id) {
                moviesAutoRetriedForId = active.id
                retryLoadMovies()
            }
        }
    }

    fun setSectionCategory(section: MediaSection, categoryId: String) {
        _state.update { cur ->
            val key = "${section.name}:$categoryId"
            val keepAdult = cur.unlockedAdultCategoryKey == key
            cur.copy(
                selectedCategoryBySection = cur.selectedCategoryBySection + (section to categoryId),
                unlockedAdultCategoryKey = if (keepAdult) cur.unlockedAdultCategoryKey else null
            )
        }
    }

    fun selectCategoryCheckingLock(section: MediaSection, categoryId: String, categoryName: String) {
        val s = _state.value
        val catKey = "${section.name}:$categoryId"
        val isTempUnlockedForThisCat = s.parentalUnlocked || s.unlockedAdultCategoryKey == catKey
        if (categoryId != CATEGORY_ALL && categoryId != CATEGORY_FAVORITES && categoryId != CATEGORY_RESUME &&
            ParentalHelper.isCategoryLocked(categoryId, categoryName, s.settings, isTempUnlockedForThisCat)
        ) {
            _state.update {
                it.copy(
                    unlockedAdultCategoryKey = null,
                    parentalModalMode = ParentalModalMode.UnlockSession(
                        targetSection = section,
                        targetCategoryId = categoryId,
                        targetLabel = categoryName
                    )
                )
            }
            return
        }
        setSectionCategory(section, categoryId)
    }

    fun requestUnlockParental(onUnlocked: (() -> Unit)? = null) {
        _state.update {
            it.copy(parentalModalMode = ParentalModalMode.UnlockSession(afterUnlock = onUnlocked))
        }
    }

    fun requestEnableParental() {
        _state.update { it.copy(parentalModalMode = ParentalModalMode.EnableWithNewPin) }
    }

    fun requestChangeParentalPin() {
        val s = _state.value
        if (s.settings.parentalEnabled && !s.parentalUnlocked) {
            _state.update {
                it.copy(
                    parentalModalMode = ParentalModalMode.UnlockSession(
                        targetLabel = "Verify current PIN to change PIN",
                        afterUnlock = {
                            _state.update { cur -> cur.copy(parentalModalMode = ParentalModalMode.ChangePin) }
                        }
                    )
                )
            }
        } else {
            _state.update { it.copy(parentalModalMode = ParentalModalMode.ChangePin) }
        }
    }

    fun openParentalControlHub() {
        val s = _state.value
        if (s.settings.parentalEnabled && !s.parentalUnlocked) {
            _state.update {
                it.copy(
                    parentalModalMode = ParentalModalMode.UnlockSession(
                        targetLabel = "Enter PIN to access Parental Control",
                        afterUnlock = { _state.update { cur -> cur.copy(showParentalHub = true) } }
                    )
                )
            }
        } else {
            _state.update { it.copy(showParentalHub = true) }
        }
    }

    fun closeParentalControlHub() {
        _state.update { it.copy(showParentalHub = false) }
    }

    fun requestDisableParental() {
        val s = _state.value
        if (!s.settings.parentalEnabled) return
        if (s.parentalUnlocked) {
            updateSettings { it.copy(parentalEnabled = false, parentalUserConfigured = true) }
            _state.update { it.copy(parentalUnlocked = false, statusBanner = "18+ Lock disabled") }
        } else {
            _state.update { it.copy(parentalModalMode = ParentalModalMode.DisableLock) }
        }
    }

    fun dismissParentalModal() {
        _state.update { it.copy(parentalModalMode = null) }
    }

    fun verifyParentalPin(pin: String): Boolean {
        val s = _state.value
        val expected = s.settings.parentalPin
        if (pin != expected) return false
        val mode = s.parentalModalMode
        when (mode) {
            is ParentalModalMode.DisableLock -> {
                updateSettings { it.copy(parentalEnabled = false, parentalUserConfigured = true) }
                _state.update {
                    it.copy(
                        parentalUnlocked = false,
                        parentalModalMode = null,
                        statusBanner = "18+ Lock disabled"
                    )
                }
            }
            is ParentalModalMode.UnlockSession -> {
                _state.update { cur ->
                    if (mode.targetSection != null && mode.targetCategoryId != null) {
                        val key = "${mode.targetSection.name}:${mode.targetCategoryId}"
                        cur.copy(
                            unlockedAdultCategoryKey = key,
                            parentalModalMode = null,
                            selectedCategoryBySection = cur.selectedCategoryBySection + (mode.targetSection to mode.targetCategoryId)
                        )
                    } else {
                        cur.copy(
                            parentalUnlocked = true,
                            parentalModalMode = null,
                            statusBanner = "18+ & locked categories unlocked"
                        )
                    }
                }
                mode.afterUnlock?.invoke()
            }
            else -> {
                _state.update { it.copy(parentalUnlocked = true, parentalModalMode = null) }
            }
        }
        return true
    }

    fun saveNewParentalPin(newPin: String, enableParental: Boolean) {
        updateSettings {
            it.copy(
                parentalPin = newPin,
                parentalEnabled = if (enableParental) true else it.parentalEnabled,
                parentalUserConfigured = true
            )
        }
        _state.update {
            it.copy(
                parentalModalMode = null,
                parentalUnlocked = false,
                statusBanner = if (enableParental) "18+ Lock enabled (PIN saved)" else "Parental PIN updated"
            )
        }
    }

    fun lockParentalNow() {
        val s = _state.value
        val resetCats = s.selectedCategoryBySection.mapValues { (sec, catId) ->
            val catName = when (sec) {
                MediaSection.LIVE -> s.content.liveCategories.firstOrNull { it.id == catId }?.name.orEmpty()
                MediaSection.MOVIES -> s.content.vodCategories.firstOrNull { it.id == catId }?.name.orEmpty()
                MediaSection.SERIES -> s.content.seriesCategories.firstOrNull { it.id == catId }?.name.orEmpty()
            }
            if (catId != CATEGORY_ALL && catId != CATEGORY_FAVORITES && catId != CATEGORY_RESUME &&
                ParentalHelper.isCategoryLocked(catId, catName, s.settings, parentalUnlocked = false)
            ) {
                CATEGORY_ALL
            } else catId
        }
        _state.update {
            it.copy(
                parentalUnlocked = false,
                unlockedAdultCategoryKey = null,
                selectedCategoryBySection = resetCats,
                statusBanner = "Parental lock engaged"
            )
        }
    }

    fun toggleCategoryLock(categoryId: String) {
        updateSettings { cur ->
            val nextSet = if (cur.parentalLockedCategoryIds.contains(categoryId)) {
                cur.parentalLockedCategoryIds - categoryId
            } else {
                cur.parentalLockedCategoryIds + categoryId
            }
            cur.copy(parentalLockedCategoryIds = nextSet)
        }
    }

    fun setShowCategoryLockManager(show: Boolean) {
        if (!show) {
            _state.update { it.copy(showCategoryLockManager = false) }
            return
        }
        val s = _state.value
        if (s.settings.parentalEnabled && !s.parentalUnlocked) {
            _state.update {
                it.copy(
                    parentalModalMode = ParentalModalMode.UnlockSession(
                        targetLabel = "Enter PIN to manage locked categories",
                        afterUnlock = { _state.update { cur -> cur.copy(showCategoryLockManager = true) } }
                    )
                )
            }
        } else {
            _state.update { it.copy(showCategoryLockManager = true) }
        }
    }

    fun setSectionSearch(section: MediaSection, query: String) {
        _state.update { it.copy(searchQueryBySection = it.searchQueryBySection + (section to query)) }
    }

    fun setSectionSortOrder(section: MediaSection, order: SortOrder) {
        _state.update { it.copy(sortOrderBySection = it.sortOrderBySection + (section to order)) }
        when (section) {
            MediaSection.MOVIES -> updateSettings { it.copy(savedMoviesSort = order.name) }
            MediaSection.SERIES -> updateSettings { it.copy(savedSeriesSort = order.name) }
            MediaSection.LIVE -> Unit
        }
    }

    fun saveCustomCategoryOrder(section: MediaSection, orderedIds: List<String>) {
        val activeId = _state.value.activePlaylist?.id.orEmpty()
        val cur = _state.value.customOrders
        val next = when (section) {
            MediaSection.LIVE -> cur.copy(liveCategoryOrder = orderedIds)
            MediaSection.MOVIES -> cur.copy(vodCategoryOrder = orderedIds)
            MediaSection.SERIES -> cur.copy(seriesCategoryOrder = orderedIds)
        }
        _state.update { it.copy(customOrders = next, statusBanner = "Category order saved") }
        if (activeId.isNotBlank()) {
            scope.launch(Dispatchers.IO) { storage.saveCustomOrders(activeId, next) }
        }
    }

    fun saveCustomChannelOrder(categoryKey: String, orderedChannelIds: List<String>) {
        val activeId = _state.value.activePlaylist?.id.orEmpty()
        val cur = _state.value.customOrders
        val nextMap = cur.liveChannelOrders + (categoryKey to orderedChannelIds)
        val next = cur.copy(liveChannelOrders = nextMap)
        if (_state.value.settings.liveChannelSort != 0) {
            updateSettings { it.copy(liveChannelSort = 0) }
        }
        _state.update { it.copy(customOrders = next, statusBanner = "Channel order saved") }
        if (activeId.isNotBlank()) {
            scope.launch(Dispatchers.IO) { storage.saveCustomOrders(activeId, next) }
        }
    }

    fun clearBanner() {
        _state.update { it.copy(statusBanner = "") }
    }

    fun reloadActivePlaylist() {
        syncDeviceWithPanel(showToast = false)
        val active = _state.value.activePlaylist
        if (active == null) {
            _state.update { it.copy(currentScreen = AppScreen.Playlists, statusBanner = "Add or pick a saved playlist first") }
            return
        }
        if (!_state.value.deviceLicense.isAllowed) {
            _state.update { it.copy(showTrialExpiredGate = true) }
            return
        }
        loadPlaylistContent(active)
    }

    fun retryLoadMovies() {
        val active = _state.value.activePlaylist ?: return
        scope.launch {
            _state.update { it.copy(isLoadingContent = true, loadingStatus = "Loading Movies...") }
            try {
                val (vodCats, vodMovies) = withContext(Dispatchers.IO) {
                    repo.loadVodSectionOnly(active, _state.value.settings)
                }
                if (vodMovies.isNotEmpty()) {
                    val mergedContent = _state.value.content.copy(
                        vodCategories = vodCats,
                        vodMovies = vodMovies
                    )
                    val updatedMeta = active.copy(moviesCount = vodMovies.size)
                    val updatedList = storage.upsertPlaylists(listOf(updatedMeta))
                    withContext(Dispatchers.IO) {
                        storage.saveCachedContent(updatedMeta.id, mergedContent)
                    }
                    _state.update {
                        it.copy(
                            playlists = updatedList,
                            activePlaylist = updatedMeta,
                            content = mergedContent,
                            isLoadingContent = false,
                            loadingStatus = "",
                            statusBanner = "Loaded ${vodMovies.size} Movies"
                        )
                    }
                } else {
                    _state.update {
                        it.copy(
                            isLoadingContent = false,
                            loadingStatus = "",
                            statusBanner = "Panel returned 0 VOD movies for this playlist"
                        )
                    }
                }
            } catch (e: Exception) {
                _state.update {
                    it.copy(
                        isLoadingContent = false,
                        loadingStatus = "",
                        statusBanner = "Movies load failed: ${e.message ?: "Error"}"
                    )
                }
            }
        }
    }

    fun selectAndLoadPlaylist(playlist: SavedPlaylist) {
        if (!_state.value.deviceLicense.isAllowed) {
            _state.update {
                it.copy(
                    activePlaylist = playlist,
                    showTrialExpiredGate = true,
                    statusBanner = "7-day trial expired. Activate your MAC to continue."
                )
            }
            return
        }
        val switchedPlaylist = _state.value.activePlaylist?.id != playlist.id
        storage.saveActivePlaylistId(playlist.id)
        val cached = storage.loadCachedContent(playlist.id) ?: LoadedPlaylistContent()
        val orders = storage.loadCustomOrders(playlist.id)
        _state.update {
            it.copy(
                activePlaylist = playlist,
                content = cached,
                customOrders = orders,
                unlockedAdultCategoryKey = null,
                selectedLiveChannelId = if (switchedPlaylist) null else it.selectedLiveChannelId,
                selectedCategoryBySection = if (switchedPlaylist) emptyMap() else it.selectedCategoryBySection,
                searchQueryBySection = if (switchedPlaylist) emptyMap() else it.searchQueryBySection,
                currentScreen = AppScreen.Home,
                statusBanner = "Loaded ${playlist.name}"
            )
        }
        loadPlaylistContent(playlist)
    }

    private fun loadPlaylistContent(playlist: SavedPlaylist) {
        scope.launch {
            _state.update {
                it.copy(
                    isLoadingContent = true,
                    loadingStatus = "Loading ${playlist.name}..."
                )
            }
            try {
                val settings = _state.value.settings
                val refreshedMeta = if (playlist.type != PlaylistType.LOCAL_M3U) {
                    repo.verifyPlaylist(playlist, settings)
                } else playlist
                val loaded = withContext(Dispatchers.IO) {
                    repo.loadFullContent(refreshedMeta, settings)
                }
                val finalPlaylist = refreshedMeta.copy(
                    channelsCount = loaded.liveChannels.size,
                    moviesCount = loaded.vodMovies.size,
                    seriesCount = loaded.seriesItems.size,
                    isWorking = loaded.liveChannels.isNotEmpty() || loaded.vodMovies.isNotEmpty() || loaded.seriesItems.isNotEmpty() || refreshedMeta.isWorking
                )
                val updatedList = storage.upsertPlaylists(listOf(finalPlaylist))
                storage.saveActivePlaylistId(finalPlaylist.id)
                withContext(Dispatchers.IO) {
                    storage.saveCachedContent(finalPlaylist.id, loaded)
                }
                _state.update {
                    it.copy(
                        playlists = updatedList,
                        activePlaylist = finalPlaylist,
                        content = loaded,
                        isLoadingContent = false,
                        loadingStatus = ""
                    )
                }
            } catch (e: Exception) {
                _state.update {
                    it.copy(
                        isLoadingContent = false,
                        loadingStatus = "",
                        statusBanner = "Load error: ${e.message ?: "Unable to connect"}"
                    )
                }
            }
        }
    }

    fun addSingleM3uOrXtream(
        customName: String,
        m3uUrl: String,
        serverUrl: String,
        username: String,
        password: String,
        isXtreamMode: Boolean,
        isProtected: Boolean = false,
        pin: String = "",
        editingPlaylistId: String = "",
        editingCloudId: Long = 0L
    ) {
        scope.launch {
            val settings = _state.value.settings
            val targetId = editingPlaylistId.ifBlank { UUID.randomUUID().toString() }
            val draft = if (isXtreamMode) {
                val cleanServer = serverUrl.trim().trimEnd('/').let {
                    if (it.startsWith("http://", true) || it.startsWith("https://", true)) it else "http://$it"
                }
                SavedPlaylist(
                    id = targetId,
                    name = customName.ifBlank { cleanServer.removePrefix("http://").removePrefix("https://") },
                    type = PlaylistType.XTREAM,
                    serverUrl = cleanServer,
                    username = username.trim(),
                    password = password.trim(),
                    m3uUrl = "$cleanServer/get.php?username=${username.trim()}&password=${password.trim()}&type=m3u_plus&output=${settings.xtreamLiveFormat}",
                    cloudId = editingCloudId
                )
            } else {
                val cleanUrl = m3uUrl.trim().let {
                    if (it.startsWith("http://", true) || it.startsWith("https://", true)) it else "http://$it"
                }
                val xt = M3uParser.extractXtreamFromUrl(cleanUrl)
                SavedPlaylist(
                    id = targetId,
                    name = customName.ifBlank { xt?.username?.let { u -> "Playlist ($u)" } ?: "M3U Playlist" },
                    type = if (xt != null) PlaylistType.XTREAM else PlaylistType.M3U_URL,
                    m3uUrl = cleanUrl,
                    serverUrl = xt?.serverUrl ?: "",
                    username = xt?.username ?: "",
                    password = xt?.password ?: "",
                    cloudId = editingCloudId
                )
            }

            _state.update { it.copy(isBatchImporting = true, batchImportProgress = "Testing & syncing to Cloud Portal...") }
            val verified = if (settings.verifyBeforeSave) {
                withContext(Dispatchers.IO) { repo.verifyPlaylist(draft, settings) }
            } else {
                draft.copy(status = "Saved", isWorking = true)
            }

            if (!verified.isWorking && settings.verifyBeforeSave) {
                _state.update {
                    it.copy(
                        isBatchImporting = false,
                        batchImportProgress = "",
                        statusBanner = "Playlist check failed (${verified.status}). Uncheck 'Verify before save' in Settings to force save."
                    )
                }
                return@launch
            }

            val lic = _state.value.deviceLicense
            val cloudSynced = if (lic.macAddress.isNotBlank() && lic.deviceKey.isNotBlank()) {
                PanelApiClient.savePlaylistToCloud(lic.macAddress, lic.deviceKey, verified, isProtected, pin)
                    .getOrNull() ?: verified
            } else verified

            // Automatically remove demo playlist when user adds their first real playlist
            removeDemoFromLocal()
            val updated = storage.upsertPlaylists(listOf(cloudSynced))
            storage.saveActivePlaylistId(cloudSynced.id)
            val allowed = _state.value.deviceLicense.isAllowed
            _state.update {
                it.copy(
                    playlists = updated,
                    activePlaylist = cloudSynced,
                    isBatchImporting = false,
                    batchImportProgress = "",
                    currentScreen = if (allowed) AppScreen.Home else AppScreen.Playlists,
                    statusBanner = if (cloudSynced.cloudId > 0L) {
                        "Saved & synced ${cloudSynced.name} to Cloud Portal!"
                    } else {
                        "Saved ${cloudSynced.name} locally"
                    }
                )
            }
            if (allowed) {
                loadPlaylistContent(cloudSynced)
            }
        }
    }

    fun importLocalM3uText(name: String, rawText: String) {
        scope.launch {
            val urls = M3uParser.extractUrlsFromMessyText(rawText)
            if (rawText.contains("#EXTINF", ignoreCase = true) || rawText.contains("#EXTM3U", ignoreCase = true)) {
                val draft = SavedPlaylist(
                    name = name.ifBlank { "Local File Playlist" },
                    type = PlaylistType.LOCAL_M3U,
                    rawM3uText = rawText,
                    status = "Local M3U"
                )
                val verified = repo.verifyPlaylist(draft, _state.value.settings)
                removeDemoFromLocal()
                val updated = storage.upsertPlaylists(listOf(verified))
                storage.saveActivePlaylistId(verified.id)
                _state.update {
                    it.copy(
                        playlists = updated,
                        activePlaylist = verified,
                        currentScreen = AppScreen.Home,
                        statusBanner = "Imported ${verified.channelsCount} live + ${verified.moviesCount} movies"
                    )
                }
                loadPlaylistContent(verified)
            } else if (urls.isNotEmpty()) {
                batchImportUrls(rawText)
            } else {
                _state.update { it.copy(statusBanner = "No #EXTM3U entries or URLs found in input") }
            }
        }
    }

    fun batchImportUrls(rawText: String) {
        scope.launch {
            val settings = _state.value.settings
            _state.update {
                it.copy(
                    isBatchImporting = true,
                    batchImportProgress = "Scanning & testing M3U URLs..."
                )
            }
            try {
                val working = repo.batchImportWorkingM3us(rawText, settings, settings.verifyBeforeSave) { done, total, okCount ->
                    _state.update {
                        it.copy(batchImportProgress = "Checked $done / $total • Working found: $okCount")
                    }
                }
                if (working.isEmpty()) {
                    _state.update {
                        it.copy(
                            isBatchImporting = false,
                            batchImportProgress = "",
                            statusBanner = "0 working M3Us found in pasted/imported list"
                        )
                    }
                    return@launch
                }
                val lic = _state.value.deviceLicense
                val syncedWorking = if (lic.macAddress.isNotBlank() && lic.deviceKey.isNotBlank()) {
                    working.map { pl ->
                        PanelApiClient.savePlaylistToCloud(lic.macAddress, lic.deviceKey, pl).getOrNull() ?: pl
                    }
                } else working
                removeDemoFromLocal()
                val updated = storage.upsertPlaylists(syncedWorking)
                val firstNew = updated.firstOrNull()
                val curActive = _state.value.activePlaylist?.takeUnless { it.isDemo || it.id == DEMO_PLAYLIST_ID }
                if (firstNew != null && curActive == null && lic.isAllowed) {
                    storage.saveActivePlaylistId(firstNew.id)
                    loadPlaylistContent(firstNew)
                }
                _state.update {
                    it.copy(
                        playlists = updated,
                        activePlaylist = curActive ?: firstNew,
                        isBatchImporting = false,
                        batchImportProgress = "",
                        statusBanner = "Saved & cloud-synced ${syncedWorking.size} working M3U playlists!"
                    )
                }
            } catch (e: Exception) {
                _state.update {
                    it.copy(
                        isBatchImporting = false,
                        batchImportProgress = "",
                        statusBanner = "Batch import error: ${e.message}"
                    )
                }
            }
        }
    }

    fun retestPlaylist(playlist: SavedPlaylist) {
        scope.launch {
            _state.update { it.copy(statusBanner = "Testing ${playlist.name}...") }
            val checked = withContext(Dispatchers.IO) { repo.verifyPlaylist(playlist, _state.value.settings) }
            val updated = storage.upsertPlaylists(listOf(checked))
            _state.update {
                it.copy(
                    playlists = updated,
                    activePlaylist = if (it.activePlaylist?.id == checked.id) checked else it.activePlaylist,
                    statusBanner = "${checked.name}: ${checked.status}"
                )
            }
        }
    }

    fun deletePlaylist(playlist: SavedPlaylist) {
        val wasActive = _state.value.activePlaylist?.id == playlist.id
        val updated = storage.deletePlaylist(playlist.id)
        val newActive = if (wasActive) updated.firstOrNull() else _state.value.activePlaylist
        _state.update {
            it.copy(
                playlists = updated,
                activePlaylist = newActive,
                content = if (newActive == null || wasActive) LoadedPlaylistContent() else it.content,
                statusBanner = "Removed ${playlist.name}"
            )
        }
        val lic = _state.value.deviceLicense
        if (lic.macAddress.isNotBlank() && lic.deviceKey.isNotBlank() && playlist.type != PlaylistType.LOCAL_M3U) {
            scope.launch(Dispatchers.IO) {
                PanelApiClient.deletePlaylistFromCloud(lic.macAddress, lic.deviceKey, playlist)
            }
        }
        if (wasActive && newActive != null && lic.isAllowed) {
            storage.saveActivePlaylistId(newActive.id)
            loadPlaylistContent(newActive)
        }
    }

    fun exportSavedPlaylistsText(): String = storage.exportAllPlaylistsText()

    fun toggleFavorite(entry: FavoriteEntry) {
        val current = _state.value.favorites.toMutableList()
        val exists = current.any { it.key == entry.key }
        val updated = if (exists) current.filterNot { it.key == entry.key } else listOf(entry) + current
        storage.saveFavorites(updated)
        _state.update { it.copy(favorites = updated) }
    }

    fun isFavorite(key: String): Boolean = _state.value.favorites.any { it.key == key }

    fun loadChannelEpg(channel: LiveChannel) {
        val active = _state.value.activePlaylist
        _state.update {
            it.copy(
                selectedLiveChannelId = channel.id,
                epgPrograms = emptyList(),
                isLoadingEpg = active != null && channel.streamIdInt != null
            )
        }
        if (active == null || channel.streamIdInt == null) return
        scope.launch {
            val programs = withContext(Dispatchers.IO) {
                repo.fetchShortEpg(active, channel.id, _state.value.settings)
            }
            _state.update {
                if (it.selectedLiveChannelId == channel.id) {
                    it.copy(epgPrograms = programs, isLoadingEpg = false)
                } else it
            }
        }
    }

    fun openLiveChannel(channel: LiveChannel, queue: List<LiveChannel>) {
        val extMode = _state.value.settings.externalPlayerMode
        val onLiveScreen = _state.value.currentScreen.let { it is AppScreen.Browser && it.section == MediaSection.LIVE }
        if (extMode == 0 && onLiveScreen) {
            _state.update { it.copy(selectedLiveChannelId = channel.id, isLiveFullscreen = true) }
            loadChannelEpg(channel)
            return
        }
        val idx = queue.indexOfFirst { it.id == channel.id }.coerceAtLeast(0)
        _state.update { it.copy(selectedLiveChannelId = channel.id) }
        val req = PlaybackRequest(
            key = "live_${channel.id}",
            title = channel.name,
            subtitle = channel.categoryName,
            section = MediaSection.LIVE,
            streamUrl = channel.streamUrl,
            fallbackUrl = toggleLiveExtension(channel.streamUrl),
            posterUrl = channel.logoUrl,
            isLive = true,
            startPositionMs = 0L,
            channelQueue = queue,
            currentQueueIndex = idx
        )
        launchPlaybackOrExternal(req)
    }

    fun playCatchupProgram(channel: LiveChannel, program: EpgProgram, fromCatchupScreen: Boolean = false) {
        val active = _state.value.activePlaylist ?: return
        val (primary, fallback) = repo.buildCatchupUrls(active, channel, program, _state.value.settings)
        if (primary.isBlank()) {
            _state.update { it.copy(statusBanner = "Catchup not supported for this program") }
            return
        }
        val req = PlaybackRequest(
            key = "catchup_${channel.id}_${program.startEpoch}",
            title = "${channel.name} • ${program.title}",
            subtitle = "Catchup • ${IstTimeHelper.formatIstDateAndTime(program.startEpoch, program.start, _state.value.settings.use24HourTime)}",
            section = MediaSection.LIVE,
            streamUrl = primary,
            fallbackUrl = fallback,
            posterUrl = channel.logoUrl,
            isLive = false,
            startPositionMs = 0L,
            fromCatchup = fromCatchupScreen
        )
        launchPlaybackOrExternal(req)
    }

    fun openMovieDetail(movie: VodMovie) {
        val active = _state.value.activePlaylist
        val cached = vodDetailCache[movie.id]
        val initial = cached ?: VodRichDetail(
            movieId = movie.id,
            plot = movie.plot,
            genre = movie.genre,
            castText = movie.cast,
            director = movie.director,
            releaseDate = movie.releaseDate,
            duration = movie.duration,
            rating = movie.rating,
            backdropUrl = movie.backdropUrl.ifBlank { movie.posterUrl },
            addedTimestamp = movie.addedTimestamp,
            isLoading = active != null && active.type != PlaylistType.LOCAL_M3U
        )
        _state.update {
            it.copy(
                selectedMovieForDetail = movie,
                selectedVodRichDetail = initial,
                selectedSeriesForDetail = null,
                selectedSeriesRichDetail = null,
                selectedPersonName = null
            )
        }
        if (active == null || active.type == PlaylistType.LOCAL_M3U || cached != null) return
        scope.launch {
            val detail = try {
                withContext(Dispatchers.IO) { repo.loadVodDetail(active, movie, _state.value.settings) }
            } catch (_: Exception) {
                initial.copy(isLoading = false)
            }
            vodDetailCache[movie.id] = detail
            _state.update { cur ->
                if (cur.selectedMovieForDetail?.id == movie.id) {
                    cur.copy(selectedVodRichDetail = detail)
                } else cur
            }
        }
    }

    fun playMovie(movie: VodMovie, resumePosMs: Long = 0L) {
        val doneTask = _state.value.downloads["movie_${movie.id}"]
            ?.takeIf { it.isCompleted && it.localUri.isNotBlank() }
        val req = PlaybackRequest(
            key = "movie_${movie.id}",
            title = movie.name,
            subtitle = if (doneTask != null) "Offline • ${movie.categoryName}" else movie.categoryName,
            section = MediaSection.MOVIES,
            streamUrl = doneTask?.localUri ?: movie.streamUrl,
            fallbackUrl = if (doneTask != null) movie.streamUrl else "",
            posterUrl = movie.posterUrl,
            isLive = false,
            startPositionMs = resumePosMs
        )
        launchPlaybackOrExternal(req)
    }

    fun openSeriesDetail(series: SeriesItem) {
        val active = _state.value.activePlaylist
        if (series.plot.startsWith("http", true)) {
            val req = PlaybackRequest(
                key = "series_m3u_${series.id}",
                title = series.name,
                subtitle = series.categoryName,
                section = MediaSection.SERIES,
                streamUrl = series.plot,
                posterUrl = series.coverUrl,
                isLive = false
            )
            launchPlaybackOrExternal(req)
            return
        }
        val cachedSeries = seriesDetailCache[series.id]
        val initialSeriesDetail = cachedSeries ?: SeriesRichDetail(
            seriesId = series.id,
            plot = series.plot,
            genre = series.genre,
            castText = series.cast,
            director = series.director,
            releaseDate = series.releaseDate,
            duration = series.episodeRunTime,
            rating = series.rating,
            backdropUrl = series.backdropUrl.ifBlank { series.coverUrl },
            addedTimestamp = series.addedTimestamp,
            seasons = emptyList(),
            isLoading = active != null
        )
        _state.update {
            it.copy(
                selectedSeriesForDetail = series,
                selectedSeriesRichDetail = initialSeriesDetail,
                selectedSeriesSeasons = cachedSeries?.seasons ?: emptyList(),
                isLoadingSeriesDetail = active != null && cachedSeries == null,
                selectedMovieForDetail = null,
                selectedVodRichDetail = null,
                selectedPersonName = null
            )
        }
        if (active == null || cachedSeries != null) {
            return
        }
        scope.launch {
            val detail = try {
                withContext(Dispatchers.IO) {
                    repo.loadSeriesDetail(active, series, _state.value.settings)
                }
            } catch (_: Exception) {
                initialSeriesDetail.copy(isLoading = false)
            }
            seriesDetailCache[series.id] = detail
            _state.update { cur ->
                if (cur.selectedSeriesForDetail?.id == series.id) {
                    cur.copy(
                        selectedSeriesRichDetail = detail,
                        selectedSeriesSeasons = detail.seasons,
                        isLoadingSeriesDetail = false
                    )
                } else cur
            }
        }
    }

    fun openPersonContent(personName: String) {
        val cleanName = personName.trim()
        if (cleanName.isBlank()) return
        val needle = cleanName.lowercase()
        val snap = _state.value
        val s = snap.settings
        val lockedVodCats = ParentalHelper.computeLockedCategoryIds(snap.content.vodCategories, s, snap.parentalUnlocked)
        val lockedSeriesCats = ParentalHelper.computeLockedCategoryIds(snap.content.seriesCategories, s, snap.parentalUnlocked)

        _state.update {
            it.copy(
                selectedPersonName = cleanName,
                personRelatedMovies = emptyList(),
                personRelatedSeries = emptyList(),
                isSearchingPerson = true
            )
        }

        scope.launch {
            val (matchedMovies, matchedSeries) = withContext(Dispatchers.Default) {
                val mvList = snap.content.vodMovies.filter { mv ->
                    if (lockedVodCats.contains(mv.categoryId)) return@filter false
                    val rich = vodDetailCache[mv.id]
                    val hay = listOf(
                        mv.cast,
                        mv.director,
                        mv.plot,
                        mv.name,
                        rich?.castText.orEmpty(),
                        rich?.director.orEmpty(),
                        rich?.plot.orEmpty()
                    )
                    hay.any { it.lowercase().contains(needle) }
                }.distinctBy { it.id }

                val srList = snap.content.seriesItems.filter { sr ->
                    if (lockedSeriesCats.contains(sr.categoryId)) return@filter false
                    val rich = seriesDetailCache[sr.id]
                    val hay = listOf(
                        sr.cast,
                        sr.director,
                        sr.plot,
                        sr.name,
                        rich?.castText.orEmpty(),
                        rich?.director.orEmpty(),
                        rich?.plot.orEmpty()
                    )
                    hay.any { it.lowercase().contains(needle) }
                }.distinctBy { it.id }

                mvList to srList
            }

            _state.update { cur ->
                if (cur.selectedPersonName == cleanName) {
                    cur.copy(
                        personRelatedMovies = matchedMovies,
                        personRelatedSeries = matchedSeries,
                        isSearchingPerson = false
                    )
                } else cur
            }
        }
    }

    fun closePersonContent() {
        _state.update {
            it.copy(
                selectedPersonName = null,
                personRelatedMovies = emptyList(),
                personRelatedSeries = emptyList(),
                isSearchingPerson = false
            )
        }
    }

    fun playEpisode(series: SeriesItem, ep: SeriesEpisode, resumePosMs: Long = 0L) {
        val doneTask = _state.value.downloads["ep_${ep.id}"]
            ?.takeIf { it.isCompleted && it.localUri.isNotBlank() }
        val req = PlaybackRequest(
            key = "ep_${ep.id}",
            title = "${series.name} • S${ep.seasonNum}E${ep.episodeNum}",
            subtitle = if (doneTask != null) "Offline • ${ep.title}" else ep.title,
            section = MediaSection.SERIES,
            streamUrl = doneTask?.localUri ?: ep.streamUrl,
            fallbackUrl = if (doneTask != null) ep.streamUrl else "",
            posterUrl = series.coverUrl,
            isLive = false,
            startPositionMs = resumePosMs
        )
        launchPlaybackOrExternal(req)
    }

    fun openResumeItem(entry: ResumeEntry) {
        val req = PlaybackRequest(
            key = entry.key,
            title = entry.title,
            subtitle = entry.subtitle,
            section = entry.section,
            streamUrl = entry.streamUrl,
            fallbackUrl = if (entry.section == MediaSection.LIVE) toggleLiveExtension(entry.streamUrl) else "",
            posterUrl = entry.posterUrl,
            isLive = entry.section == MediaSection.LIVE,
            startPositionMs = if (entry.section == MediaSection.LIVE) 0L else entry.positionMs,
            channelQueue = if (entry.section == MediaSection.LIVE) _state.value.content.liveChannels else emptyList()
        )
        launchPlaybackOrExternal(req)
    }

    private fun launchPlaybackOrExternal(req: PlaybackRequest) {
        if (!_state.value.deviceLicense.isAllowed) {
            releaseLivePlayer()
            _state.update {
                it.copy(
                    showTrialExpiredGate = true,
                    statusBanner = "7-day trial expired. Activate your MAC to unlock streaming."
                )
            }
            return
        }
        if (!req.isLive || req.fromCatchup) {
            releaseLivePlayer()
        }
        val extMode = _state.value.settings.externalPlayerMode
        if (extMode != 0 && !req.streamUrl.startsWith("content://", true)) {
            _externalPlayEvents.tryEmit(req to extMode)
            return
        }
        navigateTo(AppScreen.Player(req))
    }

    fun playInternalForced(req: PlaybackRequest) {
        navigateTo(AppScreen.Player(req))
    }

    fun dismissDetails() {
        _state.update {
            it.copy(
                selectedSeriesForDetail = null,
                selectedSeriesRichDetail = null,
                selectedMovieForDetail = null,
                selectedVodRichDetail = null,
                selectedPersonName = null,
                showDownloadsDialog = false,
                parentalModalMode = null,
                showCategoryLockManager = false,
                showParentalHub = false
            )
        }
    }

    fun setShowDownloads(show: Boolean) {
        _state.update { it.copy(showDownloadsDialog = show) }
    }

    fun downloadMovie(movie: VodMovie) {
        val ext = movie.containerExt.ifBlank { guessExtFromUrl(movie.streamUrl) }
        val ok = downloadManager.enqueueDownload(
            key = "movie_${movie.id}",
            title = movie.name,
            subtitle = movie.categoryName,
            streamUrl = movie.streamUrl,
            subFolder = "Movies",
            extension = ext,
            settings = _state.value.settings
        )
        _state.update {
            it.copy(
                statusBanner = if (ok) "Downloading ${movie.name}..." else "Already in downloads"
            )
        }
    }

    fun downloadM3uSeries(series: SeriesItem) {
        if (!series.plot.startsWith("http", true)) return
        val ext = guessExtFromUrl(series.plot)
        val ok = downloadManager.enqueueDownload(
            key = "series_m3u_${series.id}",
            title = series.name,
            subtitle = series.categoryName,
            streamUrl = series.plot,
            subFolder = "Series",
            extension = ext,
            settings = _state.value.settings
        )
        _state.update {
            it.copy(
                statusBanner = if (ok) "Downloading ${series.name}..." else "Already in downloads"
            )
        }
    }

    fun downloadEpisode(series: SeriesItem, ep: SeriesEpisode) {
        val ext = ep.containerExt.ifBlank { guessExtFromUrl(ep.streamUrl) }
        val sLabel = ep.seasonNum.toString().padStart(2, '0')
        val eLabel = ep.episodeNum.toString().padStart(2, '0')
        val safeSeries = series.name.replace(Regex("[^a-zA-Z0-9._\\- ]"), "_").trim().take(50).ifBlank { "Series" }
        val ok = downloadManager.enqueueDownload(
            key = "ep_${ep.id}",
            title = "${series.name} S${sLabel}E${eLabel} - ${ep.title}",
            subtitle = "${series.name} • Season ${ep.seasonNum}",
            streamUrl = ep.streamUrl,
            subFolder = "Series/$safeSeries/Season ${ep.seasonNum}",
            extension = ext,
            settings = _state.value.settings
        )
        _state.update {
            it.copy(
                statusBanner = if (ok) "Downloading S${sLabel}E${eLabel}..." else "Episode already in downloads"
            )
        }
    }

    fun downloadSeasonEpisodes(series: SeriesItem, seasonNum: Int, episodes: List<SeriesEpisode>) {
        if (episodes.isEmpty()) return
        val safeSeries = series.name.replace(Regex("[^a-zA-Z0-9._\\- ]"), "_").trim().take(50).ifBlank { "Series" }
        val settings = _state.value.settings
        scope.launch {
            val batch = episodes.map { ep ->
                val ext = ep.containerExt.ifBlank { guessExtFromUrl(ep.streamUrl) }
                val sLabel = ep.seasonNum.toString().padStart(2, '0')
                val eLabel = ep.episodeNum.toString().padStart(2, '0')
                BatchDownloadRequest(
                    key = "ep_${ep.id}",
                    title = "${series.name} S${sLabel}E${eLabel} - ${ep.title}",
                    subtitle = "${series.name} • Season ${ep.seasonNum}",
                    streamUrl = ep.streamUrl,
                    subFolder = "Series/$safeSeries/Season ${ep.seasonNum}",
                    extension = ext
                )
            }
            val queued = downloadManager.enqueueBatchDownloads(batch, settings)
            _state.update {
                it.copy(
                    statusBanner = if (queued > 0) "Queued $queued episodes from Season $seasonNum" else "All Season $seasonNum episodes already queued/downloaded"
                )
            }
        }
    }

    fun downloadAllSeriesEpisodes(series: SeriesItem, seasons: List<SeriesSeasonGroup>) {
        val allEpisodes = seasons.flatMap { it.episodes }
        if (allEpisodes.isEmpty()) return
        val safeSeries = series.name.replace(Regex("[^a-zA-Z0-9._\\- ]"), "_").trim().take(50).ifBlank { "Series" }
        val settings = _state.value.settings
        scope.launch {
            val batch = allEpisodes.map { ep ->
                val ext = ep.containerExt.ifBlank { guessExtFromUrl(ep.streamUrl) }
                val sLabel = ep.seasonNum.toString().padStart(2, '0')
                val eLabel = ep.episodeNum.toString().padStart(2, '0')
                BatchDownloadRequest(
                    key = "ep_${ep.id}",
                    title = "${series.name} S${sLabel}E${eLabel} - ${ep.title}",
                    subtitle = "${series.name} • Season ${ep.seasonNum}",
                    streamUrl = ep.streamUrl,
                    subFolder = "Series/$safeSeries/Season ${ep.seasonNum}",
                    extension = ext
                )
            }
            val queued = downloadManager.enqueueBatchDownloads(batch, settings)
            _state.update {
                it.copy(
                    statusBanner = if (queued > 0) "Queued $queued episodes for ${series.name}" else "All episodes already queued or downloaded"
                )
            }
        }
    }

    fun playOfflineDownload(task: DownloadTaskInfo) {
        val playUri = task.localUri.ifBlank { task.streamUrl }
        val sec = if (task.key.startsWith("ep_") || task.key.startsWith("series_")) MediaSection.SERIES else MediaSection.MOVIES
        val resumePos = _state.value.resumeHistory.firstOrNull { it.key == task.key }?.positionMs ?: 0L
        val req = PlaybackRequest(
            key = task.key,
            title = task.title,
            subtitle = if (task.localUri.isNotBlank()) "Offline • ${task.subtitle}" else task.subtitle,
            section = sec,
            streamUrl = playUri,
            fallbackUrl = task.streamUrl,
            posterUrl = "",
            isLive = false,
            startPositionMs = resumePos
        )
        navigateTo(AppScreen.Player(req))
    }

    fun removeDownload(key: String) {
        downloadManager.removeDownload(key)
        _state.update { it.copy(statusBanner = "Download removed") }
    }

    fun clearFinishedDownloads() {
        downloadManager.clearFinished()
        _state.update { it.copy(statusBanner = "Cleared completed downloads") }
    }

    private fun guessExtFromUrl(url: String): String {
        val clean = url.substringBefore('?').substringBefore('#').lowercase()
        return when {
            clean.endsWith(".mkv") -> "mkv"
            clean.endsWith(".avi") -> "avi"
            clean.endsWith(".ts") -> "ts"
            clean.endsWith(".mov") -> "mov"
            else -> "mp4"
        }
    }

    fun recordPlaybackProgress(req: PlaybackRequest, positionMs: Long, durationMs: Long) {
        val playlistId = _state.value.activePlaylist?.id ?: ""
        val entry = ResumeEntry(
            key = req.key,
            section = req.section,
            playlistId = playlistId,
            title = req.title,
            subtitle = req.subtitle,
            streamUrl = req.streamUrl,
            posterUrl = req.posterUrl,
            positionMs = positionMs.coerceAtLeast(0L),
            durationMs = durationMs.coerceAtLeast(0L),
            updatedAt = System.currentTimeMillis()
        )
        scope.launch {
            val updated = withContext(Dispatchers.IO) { storage.upsertResume(entry) }
            _state.update { it.copy(resumeHistory = updated) }
        }
    }

    fun updateSettings(transform: (AppSettings) -> AppSettings) {
        val next = transform(_state.value.settings)
        _state.update { it.copy(settings = next, isTvDevice = detectIsTvDevice(next.deviceType)) }
        scope.launch(Dispatchers.IO) {
            storage.saveSettings(next)
        }
    }

    fun toggleHiddenCategory(section: MediaSection, categoryId: String) {
        updateSettings { cur ->
            when (section) {
                MediaSection.LIVE -> {
                    val next = if (cur.hiddenLiveCategoryIds.contains(categoryId)) {
                        cur.hiddenLiveCategoryIds - categoryId
                    } else cur.hiddenLiveCategoryIds + categoryId
                    cur.copy(hiddenLiveCategoryIds = next)
                }
                MediaSection.MOVIES -> {
                    val next = if (cur.hiddenVodCategoryIds.contains(categoryId)) {
                        cur.hiddenVodCategoryIds - categoryId
                    } else cur.hiddenVodCategoryIds + categoryId
                    cur.copy(hiddenVodCategoryIds = next)
                }
                MediaSection.SERIES -> {
                    val next = if (cur.hiddenSeriesCategoryIds.contains(categoryId)) {
                        cur.hiddenSeriesCategoryIds - categoryId
                    } else cur.hiddenSeriesCategoryIds + categoryId
                    cur.copy(hiddenSeriesCategoryIds = next)
                }
            }
        }
    }

    fun clearWatchHistory(section: MediaSection? = null) {
        val next = if (section == null) emptyList() else _state.value.resumeHistory.filterNot { it.section == section }
        val label = when (section) {
            MediaSection.LIVE -> "Cleared Channels watch history"
            MediaSection.MOVIES -> "Cleared Movies watch history"
            MediaSection.SERIES -> "Cleared Series watch history"
            null -> "Watch history cleared"
        }
        _state.update { it.copy(resumeHistory = next, statusBanner = label) }
        scope.launch(Dispatchers.IO) {
            storage.clearResumeHistory(section)
        }
    }

    private fun toggleLiveExtension(url: String): String {
        return when {
            url.endsWith(".ts", ignoreCase = true) -> url.dropLast(3) + ".m3u8"
            url.endsWith(".m3u8", ignoreCase = true) -> url.dropLast(5) + ".ts"
            else -> ""
        }
    }
}
