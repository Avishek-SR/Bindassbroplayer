import SwiftUI
import Combine
import UIKit

enum AppRoute: Equatable, Hashable {
    case home
    case browser(MediaSection)
    case catchup
    case playlists
    case account
    case settings
    case player(PlaybackRequest)
}

enum ParentalModalMode: Equatable, Identifiable {
    case unlockSession(targetSection: MediaSection?, targetCategoryId: String?, targetLabel: String, afterUnlockId: String?)
    case enableWithNewPin
    case changePin
    case disableLock

    var id: String {
        switch self {
        case .unlockSession(let s, let c, let l, let a): return "unlock_\(s?.rawValue ?? "")_\(c ?? "")_\(l)_\(a ?? "")"
        case .enableWithNewPin: return "enable"
        case .changePin: return "change"
        case .disableLock: return "disable"
        }
    }
}

@MainActor
final class PlayerController: ObservableObject {
    @Published var currentRoute: AppRoute = .home
    @Published var playlists: [SavedPlaylist] = []
    @Published var activePlaylist: SavedPlaylist?
    @Published var content: LoadedPlaylistContent = LoadedPlaylistContent()
    @Published var favorites: [FavoriteEntry] = []
    @Published var resumeHistory: [ResumeEntry] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var isLoadingContent: Bool = false
    @Published var loadingStatus: String = ""
    @Published var isBatchImporting: Bool = false
    @Published var batchImportProgress: String = ""

    @Published var selectedSeriesForDetail: SeriesItem?
    @Published var selectedSeriesRichDetail: SeriesRichDetail?
    @Published var selectedSeriesSeasons: [SeriesSeasonGroup] = []
    @Published var isLoadingSeriesDetail: Bool = false

    @Published var selectedMovieForDetail: VodMovie?
    @Published var selectedVodRichDetail: VodRichDetail?

    @Published var selectedPersonName: String?
    @Published var personRelatedMovies: [VodMovie] = []
    @Published var personRelatedSeries: [SeriesItem] = []
    @Published var isSearchingPerson: Bool = false

    @Published var selectedLiveChannelId: String?
    @Published var selectedCategoryBySection: [MediaSection: String] = [:]
    @Published var searchQueryBySection: [MediaSection: String] = [:]
    @Published var sortOrderBySection: [MediaSection: SortOrder] = [:]
    @Published var customOrders: CustomOrderData = CustomOrderData()

    @Published var downloads: [String: DownloadTaskInfo] = [:]
    @Published var showDownloadsDialog: Bool = false

    @Published var parentalUnlocked: Bool = false
    @Published var unlockedAdultCategoryKey: String?
    @Published var parentalModalMode: ParentalModalMode?
    @Published var showCategoryLockManager: Bool = false
    @Published var showParentalHub: Bool = false

    @Published var epgPrograms: [EpgProgram] = []
    @Published var isLoadingEpg: Bool = false
    @Published var isLiveFullscreen: Bool = false
    @Published var statusBanner: String = ""

    @Published var deviceLicense: DeviceLicenseInfo = DeviceLicenseInfo()
    @Published var isCloudSyncing: Bool = false
    @Published var showTrialExpiredGate: Bool = false

    @Published var availableAppUpdate: AppUpdateInfo?
    @Published var showAppUpdateDialog: Bool = false

    @Published var supportContact: SupportContactInfo = SupportContactInfo()
    @Published var notifications: [AppNotificationItem] = []
    @Published var unreadNotificationsCount: Int = 0
    @Published var showNotificationsDialog: Bool = false
    @Published var showContactDialog: Bool = false

    /// Persistent shared AVPlayer instance for Live TV preview <-> fullscreen with zero reload!
    let livePlayerEngine = AvPlayerEngine()
    let downloadManager = VideoDownloadManager()

    private let storage = StorageManager()
    private let repo = IptvRepository()
    private var cancellables = Set<AnyCancellable>()
    private var vodDetailCache: [String: VodRichDetail] = [:]
    private var seriesDetailCache: [String: SeriesRichDetail] = [:]
    private var pendingAfterUnlockActions: [String: () -> Void] = [:]
    private var cachedIdentity: DeviceIdentity?
    private var moviesAutoRetriedForId: String = ""
    private var bannerClearTask: Task<Void, Never>?

    init() {
        downloadManager.$tasks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] map in
                self?.downloads = map
            }
            .store(in: &cancellables)

        bootstrap()
    }

    private func bootstrap() {
        var loadedPlaylists = storage.loadPlaylists()
        var activeId = storage.loadActivePlaylistId()
        if loadedPlaylists.isEmpty && !storage.hasUserAddedRealPlaylist() {
            if let demo = createInitialDemoPlaylist() {
                loadedPlaylists = [demo]
                storage.savePlaylists(loadedPlaylists)
                activeId = demo.id
                storage.saveActivePlaylistId(demo.id)
            }
        }
        let active = loadedPlaylists.first { $0.id == activeId } ?? loadedPlaylists.first
        if let active = active, activeId != active.id {
            storage.saveActivePlaylistId(active.id)
        }
        let favs = storage.loadFavorites()
        let resume = storage.loadResumeHistory()
        let loadedSettings = storage.loadSettings()
        let cached = active.flatMap { storage.loadCachedContent(playlistId: $0.id) }
        let orders = active.map { storage.loadCustomOrders(playlistId: $0.id) } ?? CustomOrderData()
        let identity = DeviceIdentityManager.resolveIdentity()
        cachedIdentity = identity
        let savedLic = storage.loadDeviceLicense()
        let initialLic = buildInitialLocalLicense(identity: identity, saved: savedLic)
        if savedLic == nil { storage.saveDeviceLicense(initialLic) }

        playlists = loadedPlaylists
        activePlaylist = active
        content = cached ?? LoadedPlaylistContent()
        favorites = favs
        resumeHistory = resume
        settings = loadedSettings
        customOrders = orders
        sortOrderBySection = [
            .movies: SortOrder(rawValue: loadedSettings.savedMoviesSort) ?? .added,
            .series: SortOrder(rawValue: loadedSettings.savedSeriesSort) ?? .added
        ]
        deviceLicense = initialLic
        showTrialExpiredGate = !initialLic.isAllowed && active != nil
        currentRoute = active == nil ? .playlists : .home

        let hasCache = cached.map { !$0.isEmpty } ?? false
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let shouldRefresh: Bool
        if let active = active {
            shouldRefresh = !hasCache
                || loadedSettings.autoUpdateMode == 1
                || (loadedSettings.autoUpdateMode == 0 && (nowMs - active.lastCheckedAt > 24 * 3_600_000))
            if !hasCache {
                isLoadingContent = true
                loadingStatus = "Loading \(active.name)..."
            }
        } else {
            shouldRefresh = false
        }

        Task {
            await syncDeviceWithPanel(showToast: false)
            await checkForAppUpdate(manualCheck: false)
            if shouldRefresh, initialLic.isAllowed, let active = active {
                await loadPlaylistContent(active)
            }
        }
    }

    func showToast(_ message: String) {
        statusBanner = message
        bannerClearTask?.cancel()
        bannerClearTask = Task {
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            if self.statusBanner == message {
                self.statusBanner = ""
            }
        }
    }

    private func buildInitialLocalLicense(identity: DeviceIdentity, saved: DeviceLicenseInfo?) -> DeviceLicenseInfo {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if var saved = saved, !saved.macAddress.isEmpty, !saved.deviceKey.isEmpty {
            if !saved.isLifetime && saved.expiresAtMs > 0 && nowMs > saved.expiresAtMs {
                saved.status = "expired"
                saved.statusLabel = "Expired"
                saved.isAllowed = false
                saved.isTrial = false
                saved.daysRemaining = 0
                saved.hoursRemaining = 0
            }
            return saved
        }
        return DeviceLicenseInfo(
            macAddress: identity.macAddress,
            deviceKey: identity.fallbackDeviceKey,
            hardwareFingerprint: identity.hardwareFingerprint,
            status: "trial",
            statusLabel: "Trial (7d left)",
            isAllowed: true,
            isTrial: true,
            isLifetime: false,
            daysRemaining: 7,
            hoursRemaining: 168,
            trialStartedAtMs: nowMs,
            expiresAtMs: nowMs + 7 * 86_400_000,
            expiresDisplay: "7-Day Trial"
        )
    }

    // MARK: - Navigation

    func navigate(to route: AppRoute) {
        let isPlaybackRoute: Bool
        switch route {
        case .browser, .catchup, .player: isPlaybackRoute = true
        default: isPlaybackRoute = false
        }
        if isPlaybackRoute && !deviceLicense.isAllowed {
            livePlayerEngine.stopAndClear()
            showTrialExpiredGate = true
            showToast("7-day trial expired. Activate your MAC to unlock streaming.")
            return
        }

        let stayingInLive: Bool
        switch route {
        case .browser(.live): stayingInLive = true
        case .player(let req) where req.isLive && !req.fromCatchup: stayingInLive = true
        default: stayingInLive = false
        }
        if !stayingInLive {
            livePlayerEngine.stopAndClear()
        }

        let clearAdult: Bool
        switch route {
        case .home, .catchup, .playlists, .settings, .account: clearAdult = true
        case .browser(let sec): clearAdult = !(unlockedAdultCategoryKey?.hasPrefix("\(sec.rawValue):") ?? false)
        case .player: clearAdult = false
        }

        currentRoute = route
        isLiveFullscreen = false
        if clearAdult { unlockedAdultCategoryKey = nil }
        selectedSeriesForDetail = nil
        selectedSeriesRichDetail = nil
        selectedMovieForDetail = nil
        selectedVodRichDetail = nil
        selectedPersonName = nil
        showDownloadsDialog = false
        parentalModalMode = nil
        showCategoryLockManager = false
        showParentalHub = false

        if case .browser(.movies) = route,
           let active = activePlaylist,
           content.vodMovies.isEmpty,
           !isLoadingContent,
           moviesAutoRetriedForId != active.id {
            moviesAutoRetriedForId = active.id
            retryLoadMovies()
        }
    }

    func openExternalUrl(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }

    func copyToClipboard(label: String, value: String) {
        guard !value.isEmpty else { return }
        UIPasteboard.general.string = value
        showToast("Copied \(label)")
    }

    // MARK: - Cloud Sync & Updates

    func syncCloudNow() {
        Task { await syncDeviceWithPanel(showToast: true) }
    }

    func syncDeviceWithPanel(showToast notify: Bool) async {
        isCloudSyncing = true
        let identity = cachedIdentity ?? DeviceIdentityManager.resolveIdentity()
        cachedIdentity = identity
        let result = await PanelApiClient.registerOrSyncDevice(identity: identity, appVersion: AppConstants.versionName)
        guard result.ok, let freshLicense = result.license else {
            isCloudSyncing = false
            if notify { showToast("Cloud sync failed: \(result.error)") }
            return
        }
        storage.saveDeviceLicense(freshLicense)
        let merged = await mergeCloudAndLocalPlaylists(license: freshLicense, cloudList: result.cloudPlaylists)
        let curActive = activePlaylist
        let updatedActive = curActive.flatMap { a in
            merged.first { $0.id == a.id || (a.cloudId > 0 && $0.cloudId == a.cloudId) }
        } ?? merged.first
        let switched = updatedActive != nil && curActive?.id != updatedActive?.id
        if switched, let ua = updatedActive {
            storage.saveActivePlaylistId(ua.id)
        }
        if let c = result.supportContact {
            supportContact = SupportContactInfo(
                whatsappNumber: c.whatsappNumber.nonEmptyOr(supportContact.whatsappNumber),
                telegramHandle: c.telegramHandle.nonEmptyOr(supportContact.telegramHandle),
                supportEmail: c.supportEmail.nonEmptyOr(supportContact.supportEmail)
            )
        }
        deviceLicense = freshLicense
        playlists = merged
        activePlaylist = updatedActive
        notifications = result.notifications
        unreadNotificationsCount = result.unreadNotifications
        isCloudSyncing = false

        if !freshLicense.isAllowed && currentRoute != .playlists && currentRoute != .account {
            showTrialExpiredGate = true
        }
        if notify {
            showToast("Synced • \(freshLicense.statusLabel) • \(merged.count) playlists")
        }

        if switched, let ua = updatedActive, freshLicense.isAllowed {
            await loadPlaylistContent(ua)
        } else if let ua = updatedActive, !ua.isDemo, ua.type == .xtream, ua.expTimestamp == nil, freshLicense.isAllowed {
            let verified = await repo.verifyPlaylist(ua, settings: settings)
            if verified.expTimestamp != nil || verified.expiryDate != ua.expiryDate || verified.status != ua.status {
                let list = storage.upsertPlaylists([verified])
                playlists = list
                if activePlaylist?.id == verified.id { activePlaylist = verified }
            }
        }
    }

    func checkForAppUpdate(manualCheck: Bool) async {
        if manualCheck { showToast("Checking for iOS app updates...") }
        if let info = await PanelApiClient.fetchLatestIosUpdate(), info.versionCode > AppConstants.versionCode {
            availableAppUpdate = info
            showAppUpdateDialog = true
            if manualCheck { showToast("Update available: v\(info.versionName)") }
        } else if manualCheck {
            showToast("You are on the latest iOS version (v\(AppConstants.versionName))")
        }
    }

    func openUpdateUrl() {
        guard let urlStr = availableAppUpdate?.downloadUrl, !urlStr.isEmpty else { return }
        openExternalUrl(urlStr)
    }

    // MARK: - Notifications

    func markNotificationRead(_ id: Int64) {
        notifications = notifications.map { item in
            var copy = item
            if copy.id == id { copy.isRead = true }
            return copy
        }
        unreadNotificationsCount = notifications.filter { !$0.isRead }.count
        guard !deviceLicense.macAddress.isEmpty, !deviceLicense.deviceKey.isEmpty else { return }
        Task {
            if let (list, unread) = await PanelApiClient.markNotificationRead(mac: deviceLicense.macAddress, deviceKey: deviceLicense.deviceKey, notificationId: id) {
                notifications = list
                unreadNotificationsCount = unread
            }
        }
    }

    func markAllNotificationsRead() {
        notifications = notifications.map { var c = $0; c.isRead = true; return c }
        unreadNotificationsCount = 0
        guard !deviceLicense.macAddress.isEmpty, !deviceLicense.deviceKey.isEmpty else { return }
        Task {
            if let (list, unread) = await PanelApiClient.markNotificationRead(mac: deviceLicense.macAddress, deviceKey: deviceLicense.deviceKey, notificationId: 0) {
                notifications = list
                unreadNotificationsCount = unread
            }
        }
    }

    // MARK: - Demo & Playlists

    private func createInitialDemoPlaylist() -> SavedPlaylist? {
        guard let url = Bundle.main.url(forResource: "demo_playlist", withExtension: "m3u"),
              let demoText = try? String(contentsOf: url, encoding: .utf8),
              !demoText.isEmpty else {
            return nil
        }
        let parsed = M3uParser.parseM3uContent(demoText)
        return SavedPlaylist(
            id: AppConstants.demoPlaylistId,
            name: "Bindaas Demo Playlist (Preview)",
            type: .localM3u,
            rawM3uText: demoText,
            status: "Demo Preview",
            expiryDate: "7-Day Trial",
            isTrial: true,
            channelsCount: parsed.liveChannels.count,
            moviesCount: parsed.vodMovies.count,
            seriesCount: parsed.seriesItems.count,
            isWorking: true,
            isDemo: true
        )
    }

    private func removeDemoFromLocal() {
        storage.setUserAddedRealPlaylist(true)
        let remaining = storage.loadPlaylists().filter { !$0.isDemo && $0.id != AppConstants.demoPlaylistId }
        storage.savePlaylists(remaining)
    }

    private func mergeCloudAndLocalPlaylists(license: DeviceLicenseInfo, cloudList: [SavedPlaylist]) async -> [SavedPlaylist] {
        let hadCloudOrRemoved = license.demoRemoved || !cloudList.isEmpty
        if hadCloudOrRemoved { storage.setUserAddedRealPlaylist(true) }

        let local = storage.loadPlaylists().filter { item in
            !(hadCloudOrRemoved && (item.isDemo || item.id == AppConstants.demoPlaylistId))
        }
        let cloudUrls = Set(cloudList.map { $0.effectiveExportUrl().lowercased() }.filter { !$0.isEmpty })
        let cloudIds = Set(cloudList.map(\.cloudId).filter { $0 > 0 })

        let filtered = local.filter { item in
            !(item.cloudId > 0 && !cloudIds.contains(item.cloudId) && !cloudUrls.contains(item.effectiveExportUrl().lowercased()))
        }
        storage.savePlaylists(filtered)
        var afterUpsert = cloudList.isEmpty ? filtered : storage.upsertPlaylists(cloudList)

        let missingOnCloud = afterUpsert.filter { item in
            !item.isDemo
                && item.id != AppConstants.demoPlaylistId
                && item.type != .localM3u
                && item.cloudId == 0
                && !item.effectiveExportUrl().isEmpty
                && !cloudUrls.contains(item.effectiveExportUrl().lowercased())
        }
        if !missingOnCloud.isEmpty {
            var syncedBack: [SavedPlaylist] = []
            for pl in missingOnCloud {
                if case .success(let saved) = await PanelApiClient.savePlaylistToCloud(mac: license.macAddress, deviceKey: license.deviceKey, playlist: pl) {
                    syncedBack.append(saved)
                }
            }
            if !syncedBack.isEmpty {
                afterUpsert = storage.upsertPlaylists(syncedBack)
            }
        }
        return afterUpsert
    }

    func preparePlaylistForEdit(_ playlist: SavedPlaylist, onReady: @escaping (SavedPlaylist) -> Void) {
        guard playlist.cloudId > 0, !deviceLicense.macAddress.isEmpty, !deviceLicense.deviceKey.isEmpty else {
            onReady(playlist)
            return
        }
        Task {
            isCloudSyncing = true
            let res = await PanelApiClient.fetchCloudPlaylists(mac: deviceLicense.macAddress, deviceKey: deviceLicense.deviceKey)
            isCloudSyncing = false
            if let matched = res.cloudPlaylists.first(where: { $0.cloudId == playlist.cloudId }) {
                var copy = playlist
                copy.name = matched.name
                copy.type = matched.type
                copy.m3uUrl = matched.m3uUrl
                copy.serverUrl = matched.serverUrl
                copy.username = matched.username
                copy.password = matched.password
                copy.isProtected = matched.isProtected
                onReady(copy)
            } else {
                onReady(playlist)
            }
        }
    }

    func reloadActivePlaylist() {
        Task { await syncDeviceWithPanel(showToast: false) }
        guard let active = activePlaylist else {
            currentRoute = .playlists
            showToast("Add or pick a saved playlist first")
            return
        }
        guard deviceLicense.isAllowed else {
            showTrialExpiredGate = true
            return
        }
        Task { await loadPlaylistContent(active) }
    }

    func retryLoadMovies() {
        guard let active = activePlaylist else { return }
        Task {
            isLoadingContent = true
            loadingStatus = "Loading Movies..."
            let (vodCats, vodMovies) = await repo.loadVodSectionOnly(playlist: active, settings: settings)
            if !vodMovies.isEmpty {
                var merged = content
                merged.vodCategories = vodCats
                merged.vodMovies = vodMovies
                var meta = active
                meta.moviesCount = vodMovies.count
                let list = storage.upsertPlaylists([meta])
                storage.saveCachedContent(playlistId: meta.id, content: merged)
                playlists = list
                activePlaylist = meta
                content = merged
                showToast("Loaded \(vodMovies.count) Movies")
            } else {
                showToast("Panel returned 0 VOD movies for this playlist")
            }
            isLoadingContent = false
            loadingStatus = ""
        }
    }

    func selectAndLoadPlaylist(_ playlist: SavedPlaylist) {
        guard deviceLicense.isAllowed else {
            activePlaylist = playlist
            showTrialExpiredGate = true
            showToast("7-day trial expired. Activate your MAC to continue.")
            return
        }
        let switched = activePlaylist?.id != playlist.id
        storage.saveActivePlaylistId(playlist.id)
        activePlaylist = playlist
        content = storage.loadCachedContent(playlistId: playlist.id) ?? LoadedPlaylistContent()
        customOrders = storage.loadCustomOrders(playlistId: playlist.id)
        unlockedAdultCategoryKey = nil
        if switched {
            selectedLiveChannelId = nil
            selectedCategoryBySection = [:]
            searchQueryBySection = [:]
        }
        currentRoute = .home
        showToast("Loaded \(playlist.name)")
        Task { await loadPlaylistContent(playlist) }
    }

    private func loadPlaylistContent(_ playlist: SavedPlaylist) async {
        isLoadingContent = true
        loadingStatus = "Loading \(playlist.name)..."
        do {
            let refreshed = playlist.type != .localM3u
                ? await repo.verifyPlaylist(playlist, settings: settings)
                : playlist
            let loaded = try await repo.loadFullContent(playlist: refreshed, settings: settings)
            var finalPl = refreshed
            finalPl.channelsCount = loaded.liveChannels.count
            finalPl.moviesCount = loaded.vodMovies.count
            finalPl.seriesCount = loaded.seriesItems.count
            finalPl.isWorking = !loaded.isEmpty || refreshed.isWorking
            let list = storage.upsertPlaylists([finalPl])
            storage.saveActivePlaylistId(finalPl.id)
            storage.saveCachedContent(playlistId: finalPl.id, content: loaded)
            playlists = list
            activePlaylist = finalPl
            content = loaded
        } catch {
            showToast("Load error: \(error.localizedDescription)")
        }
        isLoadingContent = false
        loadingStatus = ""
    }

    func addSingleM3uOrXtream(
        customName: String,
        m3uUrl: String,
        serverUrl: String,
        username: String,
        password: String,
        isXtreamMode: Bool,
        isProtected: Bool = false,
        pin: String = "",
        editingPlaylistId: String = "",
        editingCloudId: Int64 = 0
    ) {
        Task {
            let targetId = editingPlaylistId.nonEmptyOr(UUID().uuidString)
            let draft: SavedPlaylist
            if isXtreamMode {
                var cleanServer = serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !cleanServer.lowercased().hasPrefix("http://") && !cleanServer.lowercased().hasPrefix("https://") {
                    cleanServer = "http://\(cleanServer)"
                }
                let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
                let p = password.trimmingCharacters(in: .whitespacesAndNewlines)
                let defaultName = cleanServer.replacingOccurrences(of: "http://", with: "").replacingOccurrences(of: "https://", with: "")
                draft = SavedPlaylist(
                    id: targetId,
                    name: customName.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyOr(defaultName),
                    type: .xtream,
                    m3uUrl: "\(cleanServer)/get.php?username=\(u)&password=\(p)&type=m3u_plus&output=\(settings.xtreamLiveFormat)",
                    serverUrl: cleanServer,
                    username: u,
                    password: p,
                    cloudId: editingCloudId
                )
            } else {
                var cleanUrl = m3uUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanUrl.lowercased().hasPrefix("http://") && !cleanUrl.lowercased().hasPrefix("https://") {
                    cleanUrl = "http://\(cleanUrl)"
                }
                let xt = M3uParser.extractXtreamFromUrl(cleanUrl)
                let fallback = xt.map { "Playlist (\($0.username))" } ?? "M3U Playlist"
                draft = SavedPlaylist(
                    id: targetId,
                    name: customName.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyOr(fallback),
                    type: xt != nil ? .xtream : .m3uUrl,
                    m3uUrl: cleanUrl,
                    serverUrl: xt?.serverUrl ?? "",
                    username: xt?.username ?? "",
                    password: xt?.password ?? "",
                    cloudId: editingCloudId
                )
            }

            isBatchImporting = true
            batchImportProgress = "Testing & syncing to Cloud Portal..."
            let verified: SavedPlaylist
            if settings.verifyBeforeSave {
                verified = await repo.verifyPlaylist(draft, settings: settings)
            } else {
                var copy = draft
                copy.status = "Saved"
                copy.isWorking = true
                verified = copy
            }

            if !verified.isWorking && settings.verifyBeforeSave {
                isBatchImporting = false
                batchImportProgress = ""
                showToast("Check failed (\(verified.status)). Turn off 'Verify M3U Before Saving' in Settings to force save.")
                return
            }

            var finalPl = verified
            if !deviceLicense.macAddress.isEmpty && !deviceLicense.deviceKey.isEmpty {
                if case .success(let synced) = await PanelApiClient.savePlaylistToCloud(
                    mac: deviceLicense.macAddress,
                    deviceKey: deviceLicense.deviceKey,
                    playlist: verified,
                    isProtected: isProtected,
                    pin: pin
                ) {
                    finalPl = synced
                }
            }

            removeDemoFromLocal()
            let updated = storage.upsertPlaylists([finalPl])
            storage.saveActivePlaylistId(finalPl.id)
            playlists = updated
            activePlaylist = finalPl
            isBatchImporting = false
            batchImportProgress = ""
            currentRoute = deviceLicense.isAllowed ? .home : .playlists
            showToast(finalPl.cloudId > 0 ? "Saved & synced \(finalPl.name) to Cloud Portal!" : "Saved \(finalPl.name) locally")
            if deviceLicense.isAllowed {
                await loadPlaylistContent(finalPl)
            }
        }
    }

    func importLocalM3uText(name: String, rawText: String) {
        let upper = rawText.uppercased()
        if upper.contains("#EXTINF") || upper.contains("#EXTM3U") {
            Task {
                let draft = SavedPlaylist(
                    name: name.nonEmptyOr("Local File Playlist"),
                    type: .localM3u,
                    rawM3uText: rawText,
                    status: "Local M3U"
                )
                let verified = await repo.verifyPlaylist(draft, settings: settings)
                removeDemoFromLocal()
                let updated = storage.upsertPlaylists([verified])
                storage.saveActivePlaylistId(verified.id)
                playlists = updated
                activePlaylist = verified
                currentRoute = .home
                showToast("Imported \(verified.channelsCount) live + \(verified.moviesCount) movies")
                await loadPlaylistContent(verified)
            }
        } else if !M3uParser.extractUrlsFromMessyText(rawText).isEmpty {
            batchImportUrls(rawText)
        } else {
            showToast("No #EXTM3U entries or URLs found in input")
        }
    }

    func batchImportUrls(_ rawText: String) {
        Task {
            isBatchImporting = true
            batchImportProgress = "Scanning & testing M3U URLs..."
            let working = await repo.batchImportWorkingM3us(
                rawTextOrUrls: rawText,
                settings: settings,
                verifyEach: settings.verifyBeforeSave
            ) { [weak self] done, total, okCount in
                Task { @MainActor [weak self] in
                    self?.batchImportProgress = "Checked \(done) / \(total) • Working found: \(okCount)"
                }
            }
            guard !working.isEmpty else {
                isBatchImporting = false
                batchImportProgress = ""
                showToast("0 working M3Us found in pasted/imported list")
                return
            }
            var syncedWorking: [SavedPlaylist] = []
            for pl in working {
                if !deviceLicense.macAddress.isEmpty && !deviceLicense.deviceKey.isEmpty,
                   case .success(let saved) = await PanelApiClient.savePlaylistToCloud(mac: deviceLicense.macAddress, deviceKey: deviceLicense.deviceKey, playlist: pl) {
                    syncedWorking.append(saved)
                } else {
                    syncedWorking.append(pl)
                }
            }
            removeDemoFromLocal()
            let updated = storage.upsertPlaylists(syncedWorking)
            let curReal = activePlaylist.flatMap { ($0.isDemo || $0.id == AppConstants.demoPlaylistId) ? nil : $0 }
            let target = curReal ?? updated.first
            playlists = updated
            activePlaylist = target
            isBatchImporting = false
            batchImportProgress = ""
            showToast("Saved & cloud-synced \(syncedWorking.count) working M3U playlists!")
            if curReal == nil, let first = target, deviceLicense.isAllowed {
                storage.saveActivePlaylistId(first.id)
                await loadPlaylistContent(first)
            }
        }
    }

    func retestPlaylist(_ playlist: SavedPlaylist) {
        Task {
            showToast("Testing \(playlist.name)...")
            let checked = await repo.verifyPlaylist(playlist, settings: settings)
            let updated = storage.upsertPlaylists([checked])
            playlists = updated
            if activePlaylist?.id == checked.id { activePlaylist = checked }
            showToast("\(checked.name): \(checked.status)")
        }
    }

    func deletePlaylist(_ playlist: SavedPlaylist) {
        let wasActive = activePlaylist?.id == playlist.id
        let updated = storage.deletePlaylist(id: playlist.id)
        let newActive = wasActive ? updated.first : activePlaylist
        playlists = updated
        activePlaylist = newActive
        if newActive == nil || wasActive { content = LoadedPlaylistContent() }
        showToast("Removed \(playlist.name)")

        if !deviceLicense.macAddress.isEmpty && !deviceLicense.deviceKey.isEmpty && playlist.type != .localM3u {
            Task {
                _ = await PanelApiClient.deletePlaylistFromCloud(mac: deviceLicense.macAddress, deviceKey: deviceLicense.deviceKey, playlist: playlist)
            }
        }
        if wasActive, let na = newActive, deviceLicense.isAllowed {
            storage.saveActivePlaylistId(na.id)
            Task { await loadPlaylistContent(na) }
        }
    }

    func exportSavedPlaylistsText() -> String {
        storage.exportAllPlaylistsText()
    }

    // MARK: - Favorites & Resume

    func toggleFavorite(_ entry: FavoriteEntry) {
        if favorites.contains(where: { $0.key == entry.key }) {
            favorites.removeAll { $0.key == entry.key }
        } else {
            favorites.insert(entry, at: 0)
        }
        storage.saveFavorites(favorites)
    }

    func isFavorite(_ key: String) -> Bool {
        favorites.contains { $0.key == key }
    }

    func recordPlaybackProgress(_ req: PlaybackRequest, positionMs: Int64, durationMs: Int64) {
        let entry = ResumeEntry(
            key: req.key,
            section: req.section,
            playlistId: activePlaylist?.id ?? "",
            title: req.title,
            subtitle: req.subtitle,
            streamUrl: req.streamUrl,
            posterUrl: req.posterUrl,
            positionMs: max(0, positionMs),
            durationMs: max(0, durationMs)
        )
        resumeHistory = storage.upsertResume(entry)
    }

    func clearWatchHistory(section: MediaSection? = nil) {
        storage.clearResumeHistory(section: section)
        if let sec = section {
            resumeHistory.removeAll { $0.section == sec }
            showToast("Cleared \(sec.displayTitle) watch history")
        } else {
            resumeHistory = []
            showToast("Watch history cleared")
        }
    }

    // MARK: - Parental Controls

    func selectCategoryCheckingLock(section: MediaSection, categoryId: String, categoryName: String) {
        let catKey = "\(section.rawValue):\(categoryId)"
        let tempUnlocked = parentalUnlocked || unlockedAdultCategoryKey == catKey
        if categoryId != AppConstants.categoryAll && categoryId != AppConstants.categoryFavorites && categoryId != AppConstants.categoryResume,
           ParentalHelper.isCategoryLocked(categoryId: categoryId, categoryName: categoryName, settings: settings, parentalUnlocked: tempUnlocked) {
            unlockedAdultCategoryKey = nil
            parentalModalMode = .unlockSession(targetSection: section, targetCategoryId: categoryId, targetLabel: categoryName, afterUnlockId: nil)
            return
        }
        selectedCategoryBySection[section] = categoryId
        if unlockedAdultCategoryKey != catKey {
            unlockedAdultCategoryKey = nil
        }
    }

    func requestUnlockParental(afterUnlock: (() -> Void)? = nil) {
        let aid = afterUnlock.map { action -> String in
            let id = UUID().uuidString
            pendingAfterUnlockActions[id] = action
            return id
        }
        parentalModalMode = .unlockSession(targetSection: nil, targetCategoryId: nil, targetLabel: "", afterUnlockId: aid)
    }

    func requestEnableParental() {
        parentalModalMode = .enableWithNewPin
    }

    func requestChangeParentalPin() {
        if settings.parentalEnabled && !parentalUnlocked {
            let aid = UUID().uuidString
            pendingAfterUnlockActions[aid] = { [weak self] in
                self?.parentalModalMode = .changePin
            }
            parentalModalMode = .unlockSession(targetSection: nil, targetCategoryId: nil, targetLabel: "Verify current PIN", afterUnlockId: aid)
        } else {
            parentalModalMode = .changePin
        }
    }

    func openParentalControlHub() {
        if settings.parentalEnabled && !parentalUnlocked {
            let aid = UUID().uuidString
            pendingAfterUnlockActions[aid] = { [weak self] in
                self?.showParentalHub = true
            }
            parentalModalMode = .unlockSession(targetSection: nil, targetCategoryId: nil, targetLabel: "Parental Control", afterUnlockId: aid)
        } else {
            showParentalHub = true
        }
    }

    func requestDisableParental() {
        guard settings.parentalEnabled else { return }
        if parentalUnlocked {
            updateSettings { $0.parentalEnabled = false; $0.parentalUserConfigured = true }
            parentalUnlocked = false
            showToast("18+ Lock disabled")
        } else {
            parentalModalMode = .disableLock
        }
    }

    func verifyParentalPin(_ pin: String) -> Bool {
        guard pin == settings.parentalPin, let mode = parentalModalMode else { return false }
        switch mode {
        case .disableLock:
            updateSettings { $0.parentalEnabled = false; $0.parentalUserConfigured = true }
            parentalUnlocked = false
            parentalModalMode = nil
            showToast("18+ Lock disabled")
        case .unlockSession(let sec, let catId, _, let afterId):
            if let sec = sec, let catId = catId {
                unlockedAdultCategoryKey = "\(sec.rawValue):\(catId)"
                selectedCategoryBySection[sec] = catId
                parentalModalMode = nil
            } else {
                parentalUnlocked = true
                parentalModalMode = nil
                showToast("18+ & locked categories unlocked")
            }
            if let aid = afterId, let action = pendingAfterUnlockActions.removeValue(forKey: aid) {
                action()
            }
        default:
            parentalUnlocked = true
            parentalModalMode = nil
        }
        return true
    }

    func saveNewParentalPin(_ newPin: String, enableParental: Bool) {
        updateSettings {
            $0.parentalPin = newPin
            if enableParental { $0.parentalEnabled = true }
            $0.parentalUserConfigured = true
        }
        parentalModalMode = nil
        parentalUnlocked = false
        showToast(enableParental ? "18+ Lock enabled (PIN saved)" : "Parental PIN updated")
    }

    func lockParentalNow() {
        parentalUnlocked = false
        unlockedAdultCategoryKey = nil
        for sec in MediaSection.allCases {
            guard let catId = selectedCategoryBySection[sec],
                  catId != AppConstants.categoryAll,
                  catId != AppConstants.categoryFavorites,
                  catId != AppConstants.categoryResume else { continue }
            let name: String
            switch sec {
            case .live: name = content.liveCategories.first { $0.id == catId }?.name ?? ""
            case .movies: name = content.vodCategories.first { $0.id == catId }?.name ?? ""
            case .series: name = content.seriesCategories.first { $0.id == catId }?.name ?? ""
            }
            if ParentalHelper.isCategoryLocked(categoryId: catId, categoryName: name, settings: settings, parentalUnlocked: false) {
                selectedCategoryBySection[sec] = AppConstants.categoryAll
            }
        }
        showToast("Parental lock engaged")
    }

    func toggleCategoryLock(_ categoryId: String) {
        updateSettings {
            if $0.parentalLockedCategoryIds.contains(categoryId) {
                $0.parentalLockedCategoryIds.remove(categoryId)
            } else {
                $0.parentalLockedCategoryIds.insert(categoryId)
            }
        }
    }

    func setShowCategoryLockManager(_ show: Bool) {
        if !show {
            showCategoryLockManager = false
            return
        }
        if settings.parentalEnabled && !parentalUnlocked {
            let aid = UUID().uuidString
            pendingAfterUnlockActions[aid] = { [weak self] in
                self?.showCategoryLockManager = true
            }
            parentalModalMode = .unlockSession(targetSection: nil, targetCategoryId: nil, targetLabel: "Manage locked categories", afterUnlockId: aid)
        } else {
            showCategoryLockManager = true
        }
    }

    // MARK: - Settings & Custom Sorting

    func updateSettings(_ transform: (inout AppSettings) -> Void) {
        var copy = settings
        transform(&copy)
        settings = copy
        livePlayerEngine.setAutoPip(copy.pipAutoEnter)
        storage.saveSettings(copy)
    }

    func setSectionSortOrder(_ section: MediaSection, order: SortOrder) {
        sortOrderBySection[section] = order
        if section == .movies { updateSettings { $0.savedMoviesSort = order.rawValue } }
        if section == .series { updateSettings { $0.savedSeriesSort = order.rawValue } }
    }

    func toggleHiddenCategory(section: MediaSection, categoryId: String) {
        updateSettings {
            switch section {
            case .live:
                if $0.hiddenLiveCategoryIds.contains(categoryId) { $0.hiddenLiveCategoryIds.remove(categoryId) }
                else { $0.hiddenLiveCategoryIds.insert(categoryId) }
            case .movies:
                if $0.hiddenVodCategoryIds.contains(categoryId) { $0.hiddenVodCategoryIds.remove(categoryId) }
                else { $0.hiddenVodCategoryIds.insert(categoryId) }
            case .series:
                if $0.hiddenSeriesCategoryIds.contains(categoryId) { $0.hiddenSeriesCategoryIds.remove(categoryId) }
                else { $0.hiddenSeriesCategoryIds.insert(categoryId) }
            }
        }
    }

    func saveCustomCategoryOrder(section: MediaSection, orderedIds: [String]) {
        switch section {
        case .live: customOrders.liveCategoryOrder = orderedIds
        case .movies: customOrders.vodCategoryOrder = orderedIds
        case .series: customOrders.seriesCategoryOrder = orderedIds
        }
        if let activeId = activePlaylist?.id {
            storage.saveCustomOrders(playlistId: activeId, data: customOrders)
        }
        showToast("Category order saved")
    }

    func saveCustomChannelOrder(categoryKey: String, orderedIds: [String]) {
        customOrders.liveChannelOrders[categoryKey] = orderedIds
        if settings.liveChannelSort != 0 {
            updateSettings { $0.liveChannelSort = 0 }
        }
        if let activeId = activePlaylist?.id {
            storage.saveCustomOrders(playlistId: activeId, data: customOrders)
        }
        showToast("Channel order saved")
    }

    // MARK: - EPG & Playback Launchers

    func loadChannelEpg(_ channel: LiveChannel) {
        selectedLiveChannelId = channel.id
        epgPrograms = []
        guard let active = activePlaylist, channel.streamIdInt != nil else {
            isLoadingEpg = false
            return
        }
        isLoadingEpg = true
        Task {
            let progs = await repo.fetchShortEpg(playlist: active, streamId: channel.id, settings: settings)
            if selectedLiveChannelId == channel.id {
                epgPrograms = progs
                isLoadingEpg = false
            }
        }
    }

    func openLiveChannel(_ channel: LiveChannel, queue: [LiveChannel]) {
        if settings.externalPlayerMode == 0, case .browser(.live) = currentRoute {
            selectedLiveChannelId = channel.id
            isLiveFullscreen = true
            loadChannelEpg(channel)
            return
        }
        let idx = max(0, queue.firstIndex(where: { $0.id == channel.id }) ?? 0)
        selectedLiveChannelId = channel.id
        let resolved = OrderHelpers.resolveLiveUrls(
            streamUrl: channel.streamUrl,
            preferredFormat: settings.xtreamLiveFormat
        )
        let req = PlaybackRequest(
            key: "live_\(channel.id)",
            title: channel.name,
            subtitle: channel.categoryName,
            section: .live,
            streamUrl: resolved.primary,
            fallbackUrl: resolved.fallback,
            posterUrl: channel.logoUrl,
            isLive: true,
            channelQueue: queue,
            currentQueueIndex: idx
        )
        launchPlaybackOrExternal(req)
    }

    func playCatchupProgram(channel: LiveChannel, program: EpgProgram, fromCatchupScreen: Bool = false) {
        guard let active = activePlaylist else { return }
        let (primary, fallback) = repo.buildCatchupUrls(playlist: active, channel: channel, program: program, settings: settings)
        guard !primary.isEmpty else {
            showToast("Catchup not supported for this program")
            return
        }
        let timeLabel = IstTimeHelper.formatIstDateAndTime(epochSec: program.startEpoch, rawFallback: program.start, use24Hour: settings.use24HourTime)
        let req = PlaybackRequest(
            key: "catchup_\(channel.id)_\(program.startEpoch)",
            title: "\(channel.name) • \(program.title)",
            subtitle: "Catchup • \(timeLabel)",
            section: .live,
            streamUrl: primary,
            fallbackUrl: fallback,
            posterUrl: channel.logoUrl,
            isLive: false,
            fromCatchup: fromCatchupScreen
        )
        launchPlaybackOrExternal(req)
    }

    func openMovieDetail(_ movie: VodMovie) {
        let cached = vodDetailCache[movie.id]
        selectedMovieForDetail = movie
        selectedVodRichDetail = cached ?? VodRichDetail(
            movieId: movie.id,
            plot: movie.plot,
            genre: movie.genre,
            castText: movie.cast,
            director: movie.director,
            releaseDate: movie.releaseDate,
            duration: movie.duration,
            rating: movie.rating,
            backdropUrl: movie.backdropUrl.nonEmptyOr(movie.posterUrl),
            addedTimestamp: movie.addedTimestamp,
            isLoading: activePlaylist != nil && activePlaylist?.type != .localM3u
        )
        selectedSeriesForDetail = nil
        selectedSeriesRichDetail = nil
        selectedPersonName = nil

        guard let active = activePlaylist, active.type != .localM3u, cached == nil else { return }
        Task {
            let detail = await repo.loadVodDetail(playlist: active, movie: movie, settings: settings)
            vodDetailCache[movie.id] = detail
            if selectedMovieForDetail?.id == movie.id {
                selectedVodRichDetail = detail
            }
        }
    }

    func playMovie(_ movie: VodMovie, resumePosMs: Int64 = 0) {
        let doneTask = downloads["movie_\(movie.id)"].flatMap { $0.isCompleted ? $0 : nil }
        let localUrl = doneTask.flatMap { downloadManager.localFileIfExists(for: $0)?.absoluteString }
        let req = PlaybackRequest(
            key: "movie_\(movie.id)",
            title: movie.name,
            subtitle: localUrl != nil ? "Offline • \(movie.categoryName)" : movie.categoryName,
            section: .movies,
            streamUrl: localUrl ?? movie.streamUrl,
            fallbackUrl: localUrl != nil ? movie.streamUrl : "",
            posterUrl: movie.posterUrl,
            isLive: false,
            startPositionMs: resumePosMs
        )
        launchPlaybackOrExternal(req)
    }

    func openSeriesDetail(_ series: SeriesItem) {
        if series.plot.lowercased().hasPrefix("http") {
            let req = PlaybackRequest(
                key: "series_m3u_\(series.id)",
                title: series.name,
                subtitle: series.categoryName,
                section: .series,
                streamUrl: series.plot,
                posterUrl: series.coverUrl,
                isLive: false
            )
            launchPlaybackOrExternal(req)
            return
        }
        let cached = seriesDetailCache[series.id]
        selectedSeriesForDetail = series
        selectedSeriesRichDetail = cached ?? SeriesRichDetail(
            seriesId: series.id,
            plot: series.plot,
            genre: series.genre,
            castText: series.cast,
            director: series.director,
            releaseDate: series.releaseDate,
            rating: series.rating,
            duration: series.episodeRunTime,
            backdropUrl: series.backdropUrl.nonEmptyOr(series.coverUrl),
            addedTimestamp: series.addedTimestamp,
            seasons: [],
            isLoading: activePlaylist != nil
        )
        selectedSeriesSeasons = cached?.seasons ?? []
        isLoadingSeriesDetail = activePlaylist != nil && cached == nil
        selectedMovieForDetail = nil
        selectedVodRichDetail = nil
        selectedPersonName = nil

        guard let active = activePlaylist, cached == nil else { return }
        Task {
            let detail = await repo.loadSeriesDetail(playlist: active, series: series, settings: settings)
            seriesDetailCache[series.id] = detail
            if selectedSeriesForDetail?.id == series.id {
                selectedSeriesRichDetail = detail
                selectedSeriesSeasons = detail.seasons
                isLoadingSeriesDetail = false
            }
        }
    }

    func playEpisode(_ series: SeriesItem, ep: SeriesEpisode, resumePosMs: Int64 = 0) {
        let doneTask = downloads["ep_\(ep.id)"].flatMap { $0.isCompleted ? $0 : nil }
        let localUrl = doneTask.flatMap { downloadManager.localFileIfExists(for: $0)?.absoluteString }
        let req = PlaybackRequest(
            key: "ep_\(ep.id)",
            title: "\(series.name) • S\(ep.seasonNum)E\(ep.episodeNum)",
            subtitle: localUrl != nil ? "Offline • \(ep.title)" : ep.title,
            section: .series,
            streamUrl: localUrl ?? ep.streamUrl,
            fallbackUrl: localUrl != nil ? ep.streamUrl : "",
            posterUrl: series.coverUrl,
            isLive: false,
            startPositionMs: resumePosMs
        )
        launchPlaybackOrExternal(req)
    }

    func openResumeItem(_ entry: ResumeEntry) {
        let isLive = entry.section == .live
        let liveQueue = isLive ? content.liveChannels : []
        let resolved: (primary: String, fallback: String) = isLive
            ? OrderHelpers.resolveLiveUrls(streamUrl: entry.streamUrl, preferredFormat: settings.xtreamLiveFormat)
            : (entry.streamUrl, "")
        let matchedIdx = isLive
            ? (liveQueue.firstIndex(where: { $0.streamUrl == entry.streamUrl || "live_\($0.id)" == entry.key }) ?? 0)
            : 0
        let req = PlaybackRequest(
            key: entry.key,
            title: entry.title,
            subtitle: entry.subtitle,
            section: entry.section,
            streamUrl: resolved.primary,
            fallbackUrl: resolved.fallback,
            posterUrl: entry.posterUrl,
            isLive: isLive,
            startPositionMs: isLive ? 0 : entry.positionMs,
            channelQueue: liveQueue,
            currentQueueIndex: matchedIdx
        )
        launchPlaybackOrExternal(req)
    }

    func openPersonContent(_ personName: String) {
        let clean = personName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let needle = clean.lowercased()
        let lockedVod = ParentalHelper.computeLockedCategoryIds(categories: content.vodCategories, settings: settings, parentalUnlocked: parentalUnlocked)
        let lockedSeries = ParentalHelper.computeLockedCategoryIds(categories: content.seriesCategories, settings: settings, parentalUnlocked: parentalUnlocked)

        selectedPersonName = clean
        personRelatedMovies = []
        personRelatedSeries = []
        isSearchingPerson = true

        let mvSnapshot = content.vodMovies
        let srSnapshot = content.seriesItems
        let vodCache = vodDetailCache
        let serCache = seriesDetailCache

        Task {
            let matchedMovies = mvSnapshot.filter { mv in
                guard !lockedVod.contains(mv.categoryId) else { return false }
                let rich = vodCache[mv.id]
                let fields = [mv.cast, mv.director, mv.plot, mv.name, rich?.castText ?? "", rich?.director ?? "", rich?.plot ?? ""]
                return fields.contains { $0.lowercased().contains(needle) }
            }
            let matchedSeries = srSnapshot.filter { sr in
                guard !lockedSeries.contains(sr.categoryId) else { return false }
                let rich = serCache[sr.id]
                let fields = [sr.cast, sr.director, sr.plot, sr.name, rich?.castText ?? "", rich?.director ?? "", rich?.plot ?? ""]
                return fields.contains { $0.lowercased().contains(needle) }
            }
            if selectedPersonName == clean {
                personRelatedMovies = matchedMovies
                personRelatedSeries = matchedSeries
                isSearchingPerson = false
            }
        }
    }

    func dismissDetails() {
        selectedSeriesForDetail = nil
        selectedSeriesRichDetail = nil
        selectedMovieForDetail = nil
        selectedVodRichDetail = nil
        selectedPersonName = nil
        showDownloadsDialog = false
        parentalModalMode = nil
        showCategoryLockManager = false
        showParentalHub = false
    }

    func launchPlaybackOrExternal(_ req: PlaybackRequest) {
        guard deviceLicense.isAllowed else {
            livePlayerEngine.stopAndClear()
            showTrialExpiredGate = true
            showToast("7-day trial expired. Activate your MAC to unlock streaming.")
            return
        }
        if !req.isLive || req.fromCatchup {
            livePlayerEngine.stopAndClear()
        }
        let extMode = settings.externalPlayerMode
        if extMode >= 2 && !req.streamUrl.hasPrefix("file://") {
            if let extUrl = OrderHelpers.externalPlayerUrl(mode: extMode, streamUrl: req.streamUrl, title: req.title),
               UIApplication.shared.canOpenURL(extUrl) {
                UIApplication.shared.open(extUrl)
                return
            }
            showToast("Selected external player not installed — playing internally")
        }
        navigate(to: .player(req))
    }

    func openInExternalVlc(streamUrl: String, title: String) {
        if let vlcUrl = OrderHelpers.externalPlayerUrl(mode: 2, streamUrl: streamUrl, title: title),
           UIApplication.shared.canOpenURL(vlcUrl) {
            UIApplication.shared.open(vlcUrl)
        } else if let appStore = URL(string: "https://apps.apple.com/app/vlc-media-player/id650377962") {
            showToast("Install VLC for Mobile to play .ts/.mkv/.avi streams")
            UIApplication.shared.open(appStore)
        }
    }

    // MARK: - Downloads

    func downloadMovie(_ movie: VodMovie) {
        let ext = movie.containerExt.nonEmptyOr(OrderHelpers.guessExtFromUrl(movie.streamUrl))
        let ok = downloadManager.enqueueDownload(
            key: "movie_\(movie.id)",
            title: movie.name,
            subtitle: movie.categoryName,
            streamUrl: movie.streamUrl,
            subFolder: "Movies",
            ext: ext,
            settings: settings
        )
        showToast(ok ? "Downloading \(movie.name)..." : "Already in downloads")
    }

    func downloadEpisode(_ series: SeriesItem, ep: SeriesEpisode) {
        let ext = ep.containerExt.nonEmptyOr(OrderHelpers.guessExtFromUrl(ep.streamUrl))
        let sLabel = String(format: "%02d", ep.seasonNum)
        let eLabel = String(format: "%02d", ep.episodeNum)
        let safeSeries = OrderHelpers.sanitizeFileName(series.name, maxLen: 50, fallback: "Series")
        let ok = downloadManager.enqueueDownload(
            key: "ep_\(ep.id)",
            title: "\(series.name) S\(sLabel)E\(eLabel) - \(ep.title)",
            subtitle: "\(series.name) • Season \(ep.seasonNum)",
            streamUrl: ep.streamUrl,
            subFolder: "Series/\(safeSeries)/Season \(ep.seasonNum)",
            ext: ext,
            settings: settings
        )
        showToast(ok ? "Downloading S\(sLabel)E\(eLabel)..." : "Episode already in downloads")
    }

    func downloadSeasonEpisodes(_ series: SeriesItem, seasonNum: Int, episodes: [SeriesEpisode]) {
        guard !episodes.isEmpty else { return }
        let safeSeries = OrderHelpers.sanitizeFileName(series.name, maxLen: 50, fallback: "Series")
        let batch = episodes.map { ep in
            let ext = ep.containerExt.nonEmptyOr(OrderHelpers.guessExtFromUrl(ep.streamUrl))
            let sLabel = String(format: "%02d", ep.seasonNum)
            let eLabel = String(format: "%02d", ep.episodeNum)
            return BatchDownloadRequest(
                key: "ep_\(ep.id)",
                title: "\(series.name) S\(sLabel)E\(eLabel) - \(ep.title)",
                subtitle: "\(series.name) • Season \(ep.seasonNum)",
                streamUrl: ep.streamUrl,
                subFolder: "Series/\(safeSeries)/Season \(ep.seasonNum)",
                ext: ext
            )
        }
        let queued = downloadManager.enqueueBatchDownloads(batch, settings: settings)
        showToast(queued > 0 ? "Queued \(queued) episodes from Season \(seasonNum)" : "All Season \(seasonNum) episodes already queued")
    }

    func downloadAllSeriesEpisodes(_ series: SeriesItem, seasons: [SeriesSeasonGroup]) {
        let all = seasons.flatMap(\.episodes)
        guard !all.isEmpty else { return }
        let safeSeries = OrderHelpers.sanitizeFileName(series.name, maxLen: 50, fallback: "Series")
        let batch = all.map { ep in
            let ext = ep.containerExt.nonEmptyOr(OrderHelpers.guessExtFromUrl(ep.streamUrl))
            let sLabel = String(format: "%02d", ep.seasonNum)
            let eLabel = String(format: "%02d", ep.episodeNum)
            return BatchDownloadRequest(
                key: "ep_\(ep.id)",
                title: "\(series.name) S\(sLabel)E\(eLabel) - \(ep.title)",
                subtitle: "\(series.name) • Season \(ep.seasonNum)",
                streamUrl: ep.streamUrl,
                subFolder: "Series/\(safeSeries)/Season \(ep.seasonNum)",
                ext: ext
            )
        }
        let queued = downloadManager.enqueueBatchDownloads(batch, settings: settings)
        showToast(queued > 0 ? "Queued \(queued) episodes for \(series.name)" : "All episodes already queued or downloaded")
    }

    func playOfflineDownload(_ task: DownloadTaskInfo) {
        let localUrl = downloadManager.localFileIfExists(for: task)?.absoluteString
        let sec: MediaSection = (task.key.hasPrefix("ep_") || task.key.hasPrefix("series_")) ? .series : .movies
        let resumePos = resumeHistory.first { $0.key == task.key }?.positionMs ?? 0
        let req = PlaybackRequest(
            key: task.key,
            title: task.title,
            subtitle: localUrl != nil ? "Offline • \(task.subtitle)" : task.subtitle,
            section: sec,
            streamUrl: localUrl ?? task.streamUrl,
            fallbackUrl: task.streamUrl,
            posterUrl: "",
            isLive: false,
            startPositionMs: resumePos
        )
        navigate(to: .player(req))
    }

    func removeDownload(_ key: String) {
        downloadManager.removeDownload(key: key)
        showToast("Download removed")
    }

    func clearFinishedDownloads() {
        downloadManager.clearFinished()
        showToast("Cleared completed downloads")
    }
}
