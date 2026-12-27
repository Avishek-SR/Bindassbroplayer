import Foundation

public struct PanelSyncResult: Sendable {
    public var ok: Bool
    public var license: DeviceLicenseInfo?
    public var cloudPlaylists: [SavedPlaylist]
    public var supportContact: SupportContactInfo?
    public var notifications: [AppNotificationItem]
    public var unreadNotifications: Int
    public var error: String

    public init(
        ok: Bool,
        license: DeviceLicenseInfo? = nil,
        cloudPlaylists: [SavedPlaylist] = [],
        supportContact: SupportContactInfo? = nil,
        notifications: [AppNotificationItem] = [],
        unreadNotifications: Int = 0,
        error: String = ""
    ) {
        self.ok = ok
        self.license = license
        self.cloudPlaylists = cloudPlaylists
        self.supportContact = supportContact
        self.notifications = notifications
        self.unreadNotifications = unreadNotifications
        self.error = error
    }
}

public enum PanelApiClient {
    private static let baseApi = AppConstants.apiBaseUrl

    public static func registerOrSyncDevice(identity: DeviceIdentity, appVersion: String) async -> PanelSyncResult {
        let body: [String: Any] = [
            "mac_address": identity.macAddress,
            "hardware_fingerprint": identity.hardwareFingerprint,
            "device_model": identity.deviceModel,
            "app_version": appVersion,
            "platform": "ios"
        ]
        do {
            let (code, text) = try await postJson(route: "device/register", body: body)
            guard (200...299).contains(code), !text.isEmpty,
                  let root = parseJsonObject(text) else {
                return PanelSyncResult(ok: false, error: "Server HTTP \(code)")
            }
            guard jsonBool(root["ok"]) else {
                return PanelSyncResult(ok: false, error: jsonString(root["error"]).nonEmptyOr("Registration failed"))
            }
            let license = parseLicense(root, fingerprint: identity.hardwareFingerprint)
            let playlists = parsePlaylists(root["playlists"] as? [[String: Any]])
            var contact: SupportContactInfo? = nil
            if let c = root["support_contact"] as? [String: Any] {
                contact = SupportContactInfo(
                    whatsappNumber: jsonString(c["whatsapp_number"]),
                    telegramHandle: jsonString(c["telegram_handle"]),
                    supportEmail: jsonString(c["support_email"])
                )
            }
            let notifs = parseNotifications(root["notifications"] as? [[String: Any]])
            let unread = jsonInt(root["unread_notifications"]) ?? notifs.filter { !$0.isRead }.count
            return PanelSyncResult(
                ok: true,
                license: license,
                cloudPlaylists: playlists,
                supportContact: contact,
                notifications: notifs,
                unreadNotifications: unread
            )
        } catch {
            return PanelSyncResult(ok: false, error: error.localizedDescription)
        }
    }

    public static func fetchCloudPlaylists(mac: String, deviceKey: String) async -> PanelSyncResult {
        let body: [String: Any] = [
            "mac_address": mac,
            "device_key": deviceKey
        ]
        do {
            let (code, text) = try await postJson(route: "device/playlists", body: body)
            guard (200...299).contains(code), !text.isEmpty,
                  let root = parseJsonObject(text) else {
                return PanelSyncResult(ok: false, error: "Server HTTP \(code)")
            }
            guard jsonBool(root["ok"]) else {
                return PanelSyncResult(ok: false, error: jsonString(root["error"]).nonEmptyOr("Sync failed"))
            }
            let playlists = parsePlaylists(root["playlists"] as? [[String: Any]])
            return PanelSyncResult(ok: true, cloudPlaylists: playlists)
        } catch {
            return PanelSyncResult(ok: false, error: error.localizedDescription)
        }
    }

    public static func savePlaylistToCloud(
        mac: String,
        deviceKey: String,
        playlist: SavedPlaylist,
        isProtected: Bool = false,
        pin: String = ""
    ) async -> Result<SavedPlaylist, Error> {
        if playlist.type == .localM3u {
            return .failure(NSError(domain: "Bindaas", code: 1, userInfo: [NSLocalizedDescriptionKey: "Local raw M3U text is stored locally only."]))
        }
        let isXc = playlist.type == .xtream && !playlist.serverUrl.isEmpty && !playlist.username.isEmpty
        var body: [String: Any] = [
            "mac_address": mac,
            "device_key": deviceKey,
            "name": playlist.name,
            "type": isXc ? "XC" : "URL",
            "url": playlist.effectiveExportUrl(),
            "is_protected": isProtected
        ]
        if playlist.cloudId > 0 {
            body["playlist_id"] = playlist.cloudId
        }
        if isXc {
            body["host"] = playlist.serverUrl
            body["username"] = playlist.username
            body["password"] = playlist.password
        }
        if isProtected && !pin.isEmpty {
            body["pin"] = pin
            body["confirm_pin"] = pin
        }

        do {
            let (code, text) = try await postJson(route: "device/playlists/save", body: body)
            guard (200...299).contains(code), !text.isEmpty,
                  let root = parseJsonObject(text) else {
                return .failure(NSError(domain: "Bindaas", code: code, userInfo: [NSLocalizedDescriptionKey: "Cloud save HTTP \(code)"]))
            }
            guard jsonBool(root["ok"]) else {
                return .failure(NSError(domain: "Bindaas", code: 2, userInfo: [NSLocalizedDescriptionKey: jsonString(root["error"]).nonEmptyOr("Cloud save error")]))
            }
            let plObj = root["playlist"] as? [String: Any]
            let newCloudId = jsonInt64(plObj?["id"]) ?? playlist.cloudId
            var updated = playlist
            updated.cloudId = newCloudId
            updated.isProtected = isProtected
            return .success(updated)
        } catch {
            return .failure(error)
        }
    }

    public static func deletePlaylistFromCloud(mac: String, deviceKey: String, playlist: SavedPlaylist) async -> Bool {
        var body: [String: Any] = [
            "mac_address": mac,
            "device_key": deviceKey
        ]
        if playlist.cloudId > 0 {
            body["playlist_id"] = playlist.cloudId
        }
        let u = playlist.effectiveExportUrl()
        if !u.isEmpty {
            body["url"] = u
        }
        do {
            let (code, text) = try await postJson(route: "device/playlists/delete", body: body)
            guard (200...299).contains(code), !text.isEmpty,
                  let root = parseJsonObject(text) else {
                return false
            }
            return jsonBool(root["ok"])
        } catch {
            return false
        }
    }

    public static func markNotificationRead(mac: String, deviceKey: String, notificationId: Int64 = 0) async -> ([AppNotificationItem], Int)? {
        let body: [String: Any] = [
            "mac_address": mac,
            "device_key": deviceKey,
            "notification_id": notificationId
        ]
        do {
            let (code, text) = try await postJson(route: "device/notifications/read", body: body)
            guard (200...299).contains(code), !text.isEmpty,
                  let root = parseJsonObject(text), jsonBool(root["ok"]) else {
                return nil
            }
            let list = parseNotifications(root["notifications"] as? [[String: Any]])
            let unread = jsonInt(root["unread_notifications"]) ?? list.filter { !$0.isRead }.count
            return (list, unread)
        } catch {
            return nil
        }
    }

    /// Checks app/version while safely filtering out Android-only `.apk` updates on iOS.
    public static func fetchLatestIosUpdate() async -> AppUpdateInfo? {
        guard let url = URL(string: baseApi + "app/version") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await NetworkClient.strictSession.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8),
                  let root = parseJsonObject(text),
                  jsonBool(root["ok"]) else {
                return nil
            }
            // Prefer explicit iOS fields if backend defines them
            if let iosVc = jsonInt(root["ios_version_code"]), iosVc > 0 {
                let iosUrl = jsonString(root["ios_download_url"]).nonEmptyOr(jsonString(root["ios_app_store_url"]))
                guard !iosUrl.isEmpty else { return nil }
                return AppUpdateInfo(
                    versionCode: iosVc,
                    versionName: jsonString(root["ios_version_name"]).nonEmptyOr("\(iosVc)"),
                    downloadUrl: iosUrl,
                    releaseNotes: jsonString(root["ios_release_notes"]).nonEmptyOr(jsonString(root["release_notes"])),
                    forceUpdate: jsonBool(root["ios_force_update"]),
                    isIosSpecific: true
                )
            }
            // Never prompt an Android APK download on iOS devices
            let genericUrl = jsonString(root["download_url"])
            if genericUrl.lowercased().contains(".apk") || genericUrl.isEmpty {
                return nil
            }
            guard let vc = jsonInt(root["version_code"]), vc > 0 else { return nil }
            return AppUpdateInfo(
                versionCode: vc,
                versionName: jsonString(root["version_name"]).nonEmptyOr("\(vc)"),
                downloadUrl: genericUrl,
                releaseNotes: jsonString(root["release_notes"]),
                forceUpdate: jsonBool(root["force_update"]),
                isIosSpecific: false
            )
        } catch {
            return nil
        }
    }

    private static func postJson(route: String, body: [String: Any]) async throws -> (Int, String) {
        guard let url = URL(string: baseApi + route) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await NetworkClient.strictSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return (code, String(data: data, encoding: .utf8) ?? "")
    }

    private static func parseLicense(_ root: [String: Any], fingerprint: String) -> DeviceLicenseInfo {
        let expiresStr = jsonString(root["expires_at"])
        let trialStr = jsonString(root["trial_started_at"])
        return DeviceLicenseInfo(
            macAddress: jsonString(root["mac_address"]),
            deviceKey: jsonString(root["device_key"]),
            hardwareFingerprint: fingerprint,
            status: jsonString(root["status"]).nonEmptyOr("trial"),
            statusLabel: jsonString(root["status_label"]).nonEmptyOr("Trial"),
            isAllowed: root["is_allowed"] == nil ? true : jsonBool(root["is_allowed"]),
            isTrial: root["is_trial"] == nil ? true : jsonBool(root["is_trial"]),
            isLifetime: jsonBool(root["is_lifetime"]),
            daysRemaining: jsonInt(root["days_remaining"]) ?? 7,
            hoursRemaining: jsonInt(root["hours_remaining"]) ?? 168,
            trialStartedAtMs: parseUtcMillis(trialStr),
            expiresAtMs: parseUtcMillis(expiresStr),
            expiresDisplay: jsonString(root["expires_display"]),
            portalUrl: jsonString(root["portal_url"]).nonEmptyOr(AppConstants.portalBaseUrl),
            qrLoginUrl: jsonString(root["qr_login_url"]),
            lastSyncedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            demoRemoved: jsonBool(root["demo_removed"]),
            demoPlaylistUrl: jsonString(root["demo_playlist_url"]).nonEmptyOr(AppConstants.demoPlaylistUrl)
        )
    }

    public static func parsePlaylists(_ arr: [[String: Any]]?) -> [SavedPlaylist] {
        guard let arr = arr else { return [] }
        return arr.map { obj in
            let cloudId = jsonInt64(obj["id"]) ?? 0
            let name = jsonString(obj["name"]).trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyOr("Cloud Playlist")
            let typeStr = jsonString(obj["type"]).uppercased()
            let url = jsonString(obj["url"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let host = jsonString(obj["host"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let user = jsonString(obj["username"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let pass = jsonString(obj["password"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let isProt = jsonBool(obj["is_protected"])

            let parsedXt: ExtractedXtream? = (typeStr == "XC" && !host.isEmpty && !user.isEmpty)
                ? nil
                : M3uParser.extractXtreamFromUrl(url)

            let finalType: PlaylistType = (typeStr == "XC" || parsedXt != nil) ? .xtream : .m3uUrl
            return SavedPlaylist(
                id: "cloud_\(cloudId)",
                name: name,
                type: finalType,
                m3uUrl: url,
                serverUrl: host.nonEmptyOr(parsedXt?.serverUrl ?? ""),
                username: user.nonEmptyOr(parsedXt?.username ?? ""),
                password: pass.nonEmptyOr(parsedXt?.password ?? ""),
                status: "Cloud Synced",
                cloudId: cloudId,
                isProtected: isProt
            )
        }
    }

    public static func parseNotifications(_ arr: [[String: Any]]?) -> [AppNotificationItem] {
        guard let arr = arr else { return [] }
        return arr.map { obj in
            AppNotificationItem(
                id: jsonInt64(obj["id"]) ?? 0,
                title: jsonString(obj["title"]),
                message: jsonString(obj["message"]),
                audience: jsonString(obj["audience"]).nonEmptyOr("ALL"),
                senderName: jsonString(obj["sender_name"]).nonEmptyOr("Owner"),
                createdAt: jsonString(obj["created_at"]),
                isRead: jsonBool(obj["is_read"])
            )
        }
    }

    static func parseUtcMillis(_ utcDateTime: String) -> Int64 {
        let trimmed = utcDateTime.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = fmt.date(from: trimmed) else { return 0 }
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    static func parseJsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }
}

// Lenient JSON scalar helpers matching Android Gson behavior
func jsonString(_ value: Any?) -> String {
    guard let value = value, !(value is NSNull) else { return "" }
    if let s = value as? String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.caseInsensitiveCompare("null") == .orderedSame ? "" : t
    }
    if let b = value as? Bool { return b ? "true" : "false" }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}

func jsonInt(_ value: Any?) -> Int? {
    guard let value = value, !(value is NSNull) else { return nil }
    if let i = value as? Int { return i }
    if let n = value as? NSNumber { return n.intValue }
    if let s = value as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return nil
}

func jsonInt64(_ value: Any?) -> Int64? {
    guard let value = value, !(value is NSNull) else { return nil }
    if let i = value as? Int64 { return i }
    if let i = value as? Int { return Int64(i) }
    if let n = value as? NSNumber { return n.int64Value }
    if let s = value as? String { return Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return nil
}

func jsonBool(_ value: Any?) -> Bool {
    guard let value = value, !(value is NSNull) else { return false }
    if let b = value as? Bool { return b }
    if let n = value as? NSNumber { return n.intValue != 0 }
    if let s = value as? String {
        let low = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return low == "true" || low == "1" || low == "yes"
    }
    return false
}
