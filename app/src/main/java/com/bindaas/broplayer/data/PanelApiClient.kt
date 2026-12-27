package com.bindaas.broplayer.data

import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

data class PanelSyncResult(
    val ok: Boolean,
    val license: DeviceLicenseInfo? = null,
    val cloudPlaylists: List<SavedPlaylist> = emptyList(),
    val supportContact: SupportContactInfo? = null,
    val notifications: List<AppNotificationItem> = emptyList(),
    val unreadNotifications: Int = 0,
    val error: String = ""
)

object PanelApiClient {
    private const val BASE_API = "https://bindaas-panel.fun/broplayer/api.php?route="
    private val JSON_MEDIA = "application/json; charset=utf-8".toMediaType()

    suspend fun registerOrSyncDevice(
        identity: DeviceIdentity,
        appVersion: String
    ): PanelSyncResult = withContext(Dispatchers.IO) {
        try {
            val bodyJson = JsonObject().apply {
                addProperty("mac_address", identity.macAddress)
                addProperty("hardware_fingerprint", identity.hardwareFingerprint)
                addProperty("device_model", identity.deviceModel)
                addProperty("app_version", appVersion)
            }
            val (code, respText) = postJson("device/register", bodyJson)
            if (code !in 200..299 || respText.isBlank()) {
                return@withContext PanelSyncResult(ok = false, error = "Server HTTP $code")
            }
            val root = JsonParser.parseString(respText).asJsonObject
            if (root.get("ok")?.asBoolean != true) {
                return@withContext PanelSyncResult(
                    ok = false,
                    error = root.get("error")?.asString ?: "Registration failed"
                )
            }
            val license = parseLicenseFromJson(root, identity.hardwareFingerprint)
            val playlists = parsePlaylistsArray(root.getAsJsonArray("playlists"))
            val contactObj = root.getAsJsonObject("support_contact")
            val contact = if (contactObj != null) {
                SupportContactInfo(
                    whatsappNumber = contactObj.get("whatsapp_number")?.takeIf { !it.isJsonNull }?.asString.orEmpty(),
                    telegramHandle = contactObj.get("telegram_handle")?.takeIf { !it.isJsonNull }?.asString.orEmpty(),
                    supportEmail = contactObj.get("support_email")?.takeIf { !it.isJsonNull }?.asString.orEmpty()
                )
            } else null
            val notifs = parseNotificationsArray(root.getAsJsonArray("notifications"))
            val unread = root.get("unread_notifications")?.asInt ?: notifs.count { !it.isRead }
            PanelSyncResult(
                ok = true,
                license = license,
                cloudPlaylists = playlists,
                supportContact = contact,
                notifications = notifs,
                unreadNotifications = unread
            )
        } catch (e: Exception) {
            PanelSyncResult(ok = false, error = e.message ?: "Network error")
        }
    }

    suspend fun fetchCloudPlaylists(mac: String, deviceKey: String): PanelSyncResult =
        withContext(Dispatchers.IO) {
            try {
                val bodyJson = JsonObject().apply {
                    addProperty("mac_address", mac)
                    addProperty("device_key", deviceKey)
                }
                val (code, respText) = postJson("device/playlists", bodyJson)
                if (code !in 200..299 || respText.isBlank()) {
                    return@withContext PanelSyncResult(ok = false, error = "Server HTTP $code")
                }
                val root = JsonParser.parseString(respText).asJsonObject
                if (root.get("ok")?.asBoolean != true) {
                    return@withContext PanelSyncResult(
                        ok = false,
                        error = root.get("error")?.asString ?: "Sync failed"
                    )
                }
                val playlists = parsePlaylistsArray(root.getAsJsonArray("playlists"))
                PanelSyncResult(ok = true, cloudPlaylists = playlists)
            } catch (e: Exception) {
                PanelSyncResult(ok = false, error = e.message ?: "Network error")
            }
        }

    suspend fun savePlaylistToCloud(
        mac: String,
        deviceKey: String,
        playlist: SavedPlaylist,
        isProtected: Boolean = false,
        pin: String = ""
    ): Result<SavedPlaylist> = withContext(Dispatchers.IO) {
        try {
            if (playlist.type == PlaylistType.LOCAL_M3U) {
                return@withContext Result.failure(IllegalArgumentException("Local raw M3U text is stored locally only."))
            }
            val isXc = playlist.type == PlaylistType.XTREAM && playlist.serverUrl.isNotBlank() && playlist.username.isNotBlank()
            val bodyJson = JsonObject().apply {
                addProperty("mac_address", mac)
                addProperty("device_key", deviceKey)
                if (playlist.cloudId > 0L) addProperty("playlist_id", playlist.cloudId)
                addProperty("name", playlist.name)
                addProperty("type", if (isXc) "XC" else "URL")
                addProperty("url", playlist.effectiveExportUrl())
                if (isXc) {
                    addProperty("host", playlist.serverUrl)
                    addProperty("username", playlist.username)
                    addProperty("password", playlist.password)
                }
                addProperty("is_protected", isProtected)
                if (isProtected && pin.isNotBlank()) {
                    addProperty("pin", pin)
                    addProperty("confirm_pin", pin)
                }
            }
            val (code, respText) = postJson("device/playlists/save", bodyJson)
            if (code !in 200..299 || respText.isBlank()) {
                return@withContext Result.failure(IllegalStateException("Cloud save HTTP $code"))
            }
            val root = JsonParser.parseString(respText).asJsonObject
            if (root.get("ok")?.asBoolean != true) {
                return@withContext Result.failure(IllegalStateException(root.get("error")?.asString ?: "Cloud save error"))
            }
            val plObj = root.getAsJsonObject("playlist")
            val newCloudId = plObj?.get("id")?.asLong ?: playlist.cloudId
            Result.success(playlist.copy(cloudId = newCloudId, isProtected = isProtected))
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    suspend fun deletePlaylistFromCloud(
        mac: String,
        deviceKey: String,
        playlist: SavedPlaylist
    ): Boolean = withContext(Dispatchers.IO) {
        try {
            val bodyJson = JsonObject().apply {
                addProperty("mac_address", mac)
                addProperty("device_key", deviceKey)
                if (playlist.cloudId > 0L) addProperty("playlist_id", playlist.cloudId)
                val u = playlist.effectiveExportUrl()
                if (u.isNotBlank()) addProperty("url", u)
            }
            val (code, respText) = postJson("device/playlists/delete", bodyJson)
            if (code !in 200..299 || respText.isBlank()) return@withContext false
            val root = JsonParser.parseString(respText).asJsonObject
            root.get("ok")?.asBoolean == true
        } catch (_: Exception) {
            false
        }
    }

    suspend fun markNotificationRead(mac: String, deviceKey: String, notificationId: Long = 0L): Pair<List<AppNotificationItem>, Int>? =
        withContext(Dispatchers.IO) {
            try {
                val bodyJson = JsonObject().apply {
                    addProperty("mac_address", mac)
                    addProperty("device_key", deviceKey)
                    addProperty("notification_id", notificationId)
                }
                val (code, respText) = postJson("device/notifications/read", bodyJson)
                if (code !in 200..299 || respText.isBlank()) return@withContext null
                val root = JsonParser.parseString(respText).asJsonObject
                if (root.get("ok")?.asBoolean != true) return@withContext null
                val list = parseNotificationsArray(root.getAsJsonArray("notifications"))
                val unread = root.get("unread_notifications")?.asInt ?: list.count { !it.isRead }
                list to unread
            } catch (_: Exception) {
                null
            }
        }

    private fun parseNotificationsArray(arr: JsonArray?): List<AppNotificationItem> {
        if (arr == null) return emptyList()
        val out = ArrayList<AppNotificationItem>(arr.size())
        for (el in arr) {
            if (!el.isJsonObject) continue
            val obj = el.asJsonObject
            out.add(
                AppNotificationItem(
                    id = obj.get("id")?.asLong ?: 0L,
                    title = obj.get("title")?.asString.orEmpty(),
                    message = obj.get("message")?.asString.orEmpty(),
                    audience = obj.get("audience")?.asString ?: "ALL",
                    senderName = obj.get("sender_name")?.asString ?: "Owner",
                    createdAt = obj.get("created_at")?.asString.orEmpty(),
                    isRead = obj.get("is_read")?.asBoolean ?: false
                )
            )
        }
        return out
    }

    suspend fun fetchLatestAppVersion(): AppUpdateInfo? = withContext(Dispatchers.IO) {
        try {
            val req = Request.Builder()
                .url(BASE_API + "app/version")
                .get()
                .header("Accept", "application/json")
                .build()
            IptvHttpClients.sharedClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext null
                val body = resp.body?.string().orEmpty()
                if (body.isBlank()) return@withContext null
                val root = JsonParser.parseString(body).asJsonObject
                if (root.get("ok")?.asBoolean != true) return@withContext null
                val vc = root.get("version_code")?.asInt ?: 0
                val vn = root.get("version_name")?.asString.orEmpty()
                val url = root.get("download_url")?.asString.orEmpty()
                if (vc <= 0 || url.isBlank()) return@withContext null
                AppUpdateInfo(
                    versionCode = vc,
                    versionName = vn.ifBlank { "$vc" },
                    downloadUrl = url,
                    releaseNotes = root.get("release_notes")?.asString.orEmpty(),
                    forceUpdate = root.get("force_update")?.asBoolean ?: false
                )
            }
        } catch (_: Exception) {
            null
        }
    }

    suspend fun downloadApkWithProgress(
        downloadUrl: String,
        destFile: File,
        onProgress: (Int) -> Unit
    ): Boolean = withContext(Dispatchers.IO) {
        try {
            destFile.parentFile?.mkdirs()
            if (destFile.exists()) destFile.delete()
            val req = Request.Builder().url(downloadUrl).get().build()
            IptvHttpClients.sharedClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext false
                val body = resp.body ?: return@withContext false
                val total = body.contentLength()
                body.byteStream().use { input ->
                    FileOutputStream(destFile).use { output ->
                        val buf = ByteArray(16 * 1024)
                        var downloaded = 0L
                        var lastPct = -1
                        while (true) {
                            val read = input.read(buf)
                            if (read == -1) break
                            output.write(buf, 0, read)
                            downloaded += read
                            if (total > 0L) {
                                val pct = ((downloaded * 100L) / total).toInt().coerceIn(0, 100)
                                if (pct != lastPct) {
                                    lastPct = pct
                                    onProgress(pct)
                                }
                            }
                        }
                        output.flush()
                    }
                }
            }
            destFile.exists() && destFile.length() > 100_000L
        } catch (_: Exception) {
            false
        }
    }

    private fun postJson(route: String, body: JsonObject): Pair<Int, String> {
        val req = Request.Builder()
            .url(BASE_API + route)
            .post(body.toString().toRequestBody(JSON_MEDIA))
            .header("Accept", "application/json")
            .build()
        IptvHttpClients.sharedClient.newCall(req).execute().use { resp ->
            return resp.code to (resp.body?.string().orEmpty())
        }
    }

    private fun parseLicenseFromJson(root: JsonObject, fingerprint: String): DeviceLicenseInfo {
        val expiresStr = root.get("expires_at")?.takeIf { !it.isJsonNull }?.asString.orEmpty()
        val trialStr = root.get("trial_started_at")?.takeIf { !it.isJsonNull }?.asString.orEmpty()
        return DeviceLicenseInfo(
            macAddress = root.get("mac_address")?.asString.orEmpty(),
            deviceKey = root.get("device_key")?.asString.orEmpty(),
            hardwareFingerprint = fingerprint,
            status = root.get("status")?.asString ?: "trial",
            statusLabel = root.get("status_label")?.asString ?: "Trial",
            isAllowed = root.get("is_allowed")?.asBoolean ?: true,
            isTrial = root.get("is_trial")?.asBoolean ?: true,
            isLifetime = root.get("is_lifetime")?.asBoolean ?: false,
            daysRemaining = root.get("days_remaining")?.asInt ?: 7,
            hoursRemaining = root.get("hours_remaining")?.asInt ?: 168,
            trialStartedAtMs = parseUtcMillis(trialStr),
            expiresAtMs = parseUtcMillis(expiresStr),
            expiresDisplay = root.get("expires_display")?.asString.orEmpty(),
            portalUrl = root.get("portal_url")?.asString ?: "https://bindaas-panel.fun/broplayer/",
            qrLoginUrl = root.get("qr_login_url")?.asString.orEmpty(),
            lastSyncedAtMs = System.currentTimeMillis(),
            demoRemoved = root.get("demo_removed")?.asBoolean ?: false,
            demoPlaylistUrl = root.get("demo_playlist_url")?.asString ?: "https://bindaas-panel.fun/broplayer/demo.m3u"
        )
    }

    private fun parsePlaylistsArray(arr: JsonArray?): List<SavedPlaylist> {
        if (arr == null) return emptyList()
        val result = ArrayList<SavedPlaylist>(arr.size())
        for (el in arr) {
            if (!el.isJsonObject) continue
            val obj = el.asJsonObject
            val cloudId = obj.get("id")?.asLong ?: 0L
            val name = obj.get("name")?.asString?.trim().orEmpty().ifBlank { "Cloud Playlist" }
            val typeStr = obj.get("type")?.asString?.uppercase(Locale.US) ?: "URL"
            val url = obj.get("url")?.asString?.trim().orEmpty()
            val host = obj.get("host")?.asString?.trim().orEmpty()
            val user = obj.get("username")?.asString?.trim().orEmpty()
            val pass = obj.get("password")?.asString?.trim().orEmpty()
            val isProt = obj.get("is_protected")?.asBoolean ?: false

            val parsedXt = if (typeStr == "XC" && host.isNotBlank() && user.isNotBlank()) {
                null
            } else {
                M3uParser.extractXtreamFromUrl(url)
            }

            val finalType = if (typeStr == "XC" || parsedXt != null) PlaylistType.XTREAM else PlaylistType.M3U_URL
            val finalServer = host.ifBlank { parsedXt?.serverUrl.orEmpty() }
            val finalUser = user.ifBlank { parsedXt?.username.orEmpty() }
            val finalPass = pass.ifBlank { parsedXt?.password.orEmpty() }

            result.add(
                SavedPlaylist(
                    id = "cloud_$cloudId",
                    name = name,
                    type = finalType,
                    m3uUrl = url,
                    serverUrl = finalServer,
                    username = finalUser,
                    password = finalPass,
                    status = "Cloud Synced",
                    cloudId = cloudId,
                    isProtected = isProt
                )
            )
        }
        return result
    }

    private fun parseUtcMillis(utcDateTime: String): Long {
        if (utcDateTime.isBlank()) return 0L
        return try {
            val fmt = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            fmt.parse(utcDateTime)?.time ?: 0L
        } catch (_: Exception) {
            0L
        }
    }
}
