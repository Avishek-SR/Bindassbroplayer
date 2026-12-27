import Foundation

public final class StorageManager: @unchecked Sendable {
    private let dir: URL
    private let fm = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let lock = NSLock()

    private let playlistsFile: URL
    private let activeIdFile: URL
    private let cachedContentFile: URL
    private let favoritesFile: URL
    private let resumeFile: URL
    private let settingsFile: URL
    private let customOrdersFile: URL
    private let deviceLicenseFile: URL
    private let realPlaylistFlagFile: URL

    private struct CachedPlaylistBundle: Codable {
        var playlistId: String
        var content: LoadedPlaylistContent
    }

    public init(baseDirectory: URL? = nil) {
        if let base = baseDirectory {
            self.dir = base
        } else {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first!
            self.dir = appSupport.appendingPathComponent("BindaasBroPlayer", isDirectory: true)
        }
        try? fm.createDirectory(at: self.dir, withIntermediateDirectories: true)

        playlistsFile = dir.appendingPathComponent("saved_playlists.json")
        activeIdFile = dir.appendingPathComponent("active_playlist_id.txt")
        cachedContentFile = dir.appendingPathComponent("cached_active_content.json")
        favoritesFile = dir.appendingPathComponent("favorites.json")
        resumeFile = dir.appendingPathComponent("resume_history.json")
        settingsFile = dir.appendingPathComponent("settings.json")
        customOrdersFile = dir.appendingPathComponent("custom_sort_orders.json")
        deviceLicenseFile = dir.appendingPathComponent("device_license.json")
        realPlaylistFlagFile = dir.appendingPathComponent("has_real_playlist.txt")
    }

    public func loadPlaylists() -> [SavedPlaylist] {
        readJson(playlistsFile, as: [SavedPlaylist].self) ?? []
    }

    public func savePlaylists(_ list: [SavedPlaylist]) {
        writeJson(playlistsFile, value: list)
    }

    @discardableResult
    public func upsertPlaylists(_ incoming: [SavedPlaylist]) -> [SavedPlaylist] {
        lock.lock()
        defer { lock.unlock() }

        var existing = readJsonUnlocked(playlistsFile, as: [SavedPlaylist].self) ?? []
        for item in incoming {
            let exportKey = item.effectiveExportUrl().lowercased()
            let matchIdx = existing.firstIndex { prev in
                prev.id == item.id
                    || (item.cloudId > 0 && prev.cloudId == item.cloudId)
                    || (!exportKey.isEmpty && prev.effectiveExportUrl().lowercased() == exportKey)
            }
            if let idx = matchIdx {
                let prev = existing[idx]
                let isCloudStub = item.status == "Cloud Synced"
                let hasIncomingExpiry = item.expTimestamp != nil
                    || (!item.expiryDate.isEmpty && item.expiryDate.caseInsensitiveCompare("Unlimited") != .orderedSame)

                existing[idx] = SavedPlaylist(
                    id: prev.id,
                    name: item.name,
                    type: item.type,
                    m3uUrl: item.m3uUrl.nonEmptyOr(prev.m3uUrl),
                    serverUrl: item.serverUrl.nonEmptyOr(prev.serverUrl),
                    username: item.username.nonEmptyOr(prev.username),
                    password: item.password.nonEmptyOr(prev.password),
                    rawM3uText: item.rawM3uText.nonEmptyOr(prev.rawM3uText),
                    status: (isCloudStub && !prev.status.isEmpty && prev.status != "Ready" && prev.status != "Cloud Synced") ? prev.status : item.status,
                    expiryDate: hasIncomingExpiry ? item.expiryDate : prev.expiryDate,
                    expTimestamp: item.expTimestamp ?? prev.expTimestamp,
                    activeCons: item.activeCons ?? prev.activeCons,
                    maxCons: item.maxCons ?? prev.maxCons,
                    isTrial: item.isTrial || prev.isTrial,
                    channelsCount: item.channelsCount > 0 ? item.channelsCount : prev.channelsCount,
                    moviesCount: item.moviesCount > 0 ? item.moviesCount : prev.moviesCount,
                    seriesCount: item.seriesCount > 0 ? item.seriesCount : prev.seriesCount,
                    lastCheckedAt: (isCloudStub && prev.lastCheckedAt > 0) ? prev.lastCheckedAt : item.lastCheckedAt,
                    isWorking: isCloudStub ? prev.isWorking : item.isWorking,
                    serverTimezone: (!item.serverTimezone.isEmpty && item.serverTimezone != "UTC") ? item.serverTimezone : prev.serverTimezone,
                    cloudId: item.cloudId > 0 ? item.cloudId : prev.cloudId,
                    isProtected: item.isProtected || prev.isProtected,
                    isDemo: item.isDemo
                )
            } else {
                existing.insert(item, at: 0)
            }
        }
        writeJsonUnlocked(playlistsFile, value: existing)
        return existing
    }

    @discardableResult
    public func deletePlaylist(id: String) -> [SavedPlaylist] {
        lock.lock()
        defer { lock.unlock() }
        let updated = (readJsonUnlocked(playlistsFile, as: [SavedPlaylist].self) ?? []).filter { $0.id != id }
        writeJsonUnlocked(playlistsFile, value: updated)
        if loadActivePlaylistIdUnlocked() == id {
            saveActivePlaylistIdUnlocked(updated.first?.id ?? "")
        }
        return updated
    }

    public func loadActivePlaylistId() -> String {
        lock.lock()
        defer { lock.unlock() }
        return loadActivePlaylistIdUnlocked()
    }

    private func loadActivePlaylistIdUnlocked() -> String {
        (try? String(contentsOf: activeIdFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    public func saveActivePlaylistId(_ id: String) {
        lock.lock()
        defer { lock.unlock() }
        saveActivePlaylistIdUnlocked(id)
    }

    private func saveActivePlaylistIdUnlocked(_ id: String) {
        try? id.write(to: activeIdFile, atomically: true, encoding: .utf8)
    }

    public func saveCachedContent(playlistId: String, content: LoadedPlaylistContent) {
        let bundle = CachedPlaylistBundle(playlistId: playlistId, content: content)
        writeJson(cachedContentFile, value: bundle)
    }

    public func loadCachedContent(playlistId: String) -> LoadedPlaylistContent? {
        guard let bundle = readJson(cachedContentFile, as: CachedPlaylistBundle.self),
              bundle.playlistId == playlistId else {
            return nil
        }
        return bundle.content
    }

    public func loadFavorites() -> [FavoriteEntry] {
        readJson(favoritesFile, as: [FavoriteEntry].self) ?? []
    }

    public func saveFavorites(_ list: [FavoriteEntry]) {
        writeJson(favoritesFile, value: list)
    }

    public func loadResumeHistory() -> [ResumeEntry] {
        (readJson(resumeFile, as: [ResumeEntry].self) ?? [])
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    @discardableResult
    public func upsertResume(_ entry: ResumeEntry) -> [ResumeEntry] {
        lock.lock()
        defer { lock.unlock() }
        var current = (readJsonUnlocked(resumeFile, as: [ResumeEntry].self) ?? [])
            .sorted { $0.updatedAt > $1.updatedAt }
            .filter { $0.key != entry.key }
        current.insert(entry, at: 0)
        let trimmed = Array(current.prefix(120))
        writeJsonUnlocked(resumeFile, value: trimmed)
        return trimmed
    }

    public func clearResumeHistory(section: MediaSection? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let section = section {
            let remaining = (readJsonUnlocked(resumeFile, as: [ResumeEntry].self) ?? [])
                .filter { $0.section != section }
            writeJsonUnlocked(resumeFile, value: remaining)
        } else {
            writeJsonUnlocked(resumeFile, value: [ResumeEntry]())
        }
    }

    public func loadSettings() -> AppSettings {
        readJson(settingsFile, as: AppSettings.self) ?? AppSettings()
    }

    public func saveSettings(_ settings: AppSettings) {
        writeJson(settingsFile, value: settings)
    }

    public func loadCustomOrders(playlistId: String) -> CustomOrderData {
        guard !playlistId.isEmpty,
              let map = readJson(customOrdersFile, as: [String: CustomOrderData].self),
              let data = map[playlistId] else {
            return CustomOrderData()
        }
        return data
    }

    public func saveCustomOrders(playlistId: String, data: CustomOrderData) {
        guard !playlistId.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var current = readJsonUnlocked(customOrdersFile, as: [String: CustomOrderData].self) ?? [:]
        current[playlistId] = data
        writeJsonUnlocked(customOrdersFile, value: current)
    }

    public func saveDeviceLicense(_ license: DeviceLicenseInfo) {
        writeJson(deviceLicenseFile, value: license)
    }

    public func loadDeviceLicense() -> DeviceLicenseInfo? {
        readJson(deviceLicenseFile, as: DeviceLicenseInfo.self)
    }

    public func hasUserAddedRealPlaylist() -> Bool {
        let raw = (try? String(contentsOf: realPlaylistFlagFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw == "1"
    }

    public func setUserAddedRealPlaylist(_ added: Bool) {
        try? (added ? "1" : "0").write(to: realPlaylistFlagFile, atomically: true, encoding: .utf8)
    }

    public func exportAllPlaylistsText() -> String {
        var seen = Set<String>()
        var urls: [String] = []
        for pl in loadPlaylists() {
            let u = pl.effectiveExportUrl()
            if !u.isEmpty && seen.insert(u).inserted {
                urls.append(u)
            }
        }
        return urls.joined(separator: "\n")
    }

    private func readJson<T: Decodable>(_ url: URL, as type: T.Type) -> T? {
        lock.lock()
        defer { lock.unlock() }
        return readJsonUnlocked(url, as: type)
    }

    private func readJsonUnlocked<T: Decodable>(_ url: URL, as type: T.Type) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func writeJson<T: Encodable>(_ url: URL, value: T) {
        lock.lock()
        defer { lock.unlock() }
        writeJsonUnlocked(url, value: value)
    }

    private func writeJsonUnlocked<T: Encodable>(_ url: URL, value: T) {
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try encoder.encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            // Keep app resilient on disk write failures
        }
    }
}
