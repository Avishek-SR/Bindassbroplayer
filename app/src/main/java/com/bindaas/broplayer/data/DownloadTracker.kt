package com.bindaas.broplayer.data

import android.Manifest
import android.app.DownloadManager
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Environment
import androidx.core.content.ContextCompat
import com.google.gson.Gson
import com.google.gson.reflect.TypeToken
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

data class BatchDownloadRequest(
    val key: String,
    val title: String,
    val subtitle: String,
    val streamUrl: String,
    val subFolder: String,
    val extension: String
)

class VideoDownloadManager(context: Context) {
    private val appCtx = context.applicationContext
    private val dm = appCtx.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
    private val gson = Gson()
    private val indexFile = File(appCtx.filesDir, "downloads_index.json")
    private val apkPrefs = appCtx.getSharedPreferences("apk_update_dm", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val _tasks = MutableStateFlow<Map<String, DownloadTaskInfo>>(emptyMap())
    val tasks: StateFlow<Map<String, DownloadTaskInfo>> = _tasks.asStateFlow()

    private val _apkUpdateState = MutableStateFlow(ApkDownloadStatus())
    val apkUpdateState: StateFlow<ApkDownloadStatus> = _apkUpdateState.asStateFlow()

    private var pollJob: Job? = null
    private var apkPollJob: Job? = null

    private data class StoredDownloadRecord(
        val key: String,
        val dmId: Long,
        val title: String,
        val subtitle: String = "",
        val streamUrl: String = "",
        val fileName: String = "",
        val status: Int = 1,
        val bytesDownloaded: Long = 0L,
        val bytesTotal: Long = 0L,
        val localUri: String = ""
    )

    init {
        scope.launch {
            val saved = withContext(Dispatchers.IO) { readIndex() }
            if (saved.isNotEmpty()) {
                _tasks.value = saved.associate {
                    it.key to DownloadTaskInfo(
                        key = it.key,
                        dmId = it.dmId,
                        title = it.title,
                        subtitle = it.subtitle,
                        streamUrl = it.streamUrl,
                        fileName = it.fileName,
                        status = it.status,
                        bytesDownloaded = it.bytesDownloaded,
                        bytesTotal = it.bytesTotal,
                        localUri = it.localUri
                    )
                }
                refreshProgressOnce()
                ensurePollingIfActive()
            }
            refreshApkProgressOnce()
            ensureApkPollingIfActive()
        }
    }

    fun enqueueDownload(
        key: String,
        title: String,
        subtitle: String,
        streamUrl: String,
        subFolder: String,
        extension: String,
        settings: AppSettings
    ): Boolean {
        val created = buildAndEnqueueSingle(
            key = key,
            title = title,
            subtitle = subtitle,
            streamUrl = streamUrl,
            subFolder = subFolder,
            extension = extension,
            settings = settings,
            existingMap = _tasks.value
        ) ?: return false

        _tasks.value = _tasks.value + (key to created)
        persistTasksAsync()
        ensurePollingIfActive()
        return true
    }

    suspend fun enqueueBatchDownloads(
        items: List<BatchDownloadRequest>,
        settings: AppSettings
    ): Int {
        if (items.isEmpty()) return 0
        val currentMap = _tasks.value
        val addedMap = withContext(Dispatchers.IO) {
            val result = LinkedHashMap<String, DownloadTaskInfo>(items.size)
            val working = currentMap.toMutableMap()
            for (item in items) {
                val created = buildAndEnqueueSingle(
                    key = item.key,
                    title = item.title,
                    subtitle = item.subtitle,
                    streamUrl = item.streamUrl,
                    subFolder = item.subFolder,
                    extension = item.extension,
                    settings = settings,
                    existingMap = working
                )
                if (created != null) {
                    working[item.key] = created
                    result[item.key] = created
                }
            }
            result
        }
        if (addedMap.isNotEmpty()) {
            _tasks.value = _tasks.value + addedMap
            persistTasksAsync()
            ensurePollingIfActive()
        }
        return addedMap.size
    }

    private fun buildAndEnqueueSingle(
        key: String,
        title: String,
        subtitle: String,
        streamUrl: String,
        subFolder: String,
        extension: String,
        settings: AppSettings,
        existingMap: Map<String, DownloadTaskInfo>
    ): DownloadTaskInfo? {
        if (streamUrl.isBlank()) return null
        val existing = existingMap[key]
        if (existing != null && (existing.isActive || existing.isCompleted)) {
            return null
        }
        if (existing != null && existing.isFailed) {
            try {
                dm.remove(existing.dmId)
            } catch (_: Exception) {
            }
        }

        val cleanExt = extension.trim().trimStart('.').ifBlank { "mp4" }
        val safeTitle = title.replace(Regex("[^a-zA-Z0-9._\\- ]"), "_").trim().take(80).ifBlank { "video" }
        val fileName = if (safeTitle.endsWith(".$cleanExt", true)) safeTitle else "$safeTitle.$cleanExt"
        val cleanFolder = subFolder.replace(Regex("[^a-zA-Z0-9._\\- /]"), "_").trim('/')

        val req = DownloadManager.Request(Uri.parse(streamUrl)).apply {
            setTitle(title)
            setDescription(subtitle.ifBlank { "Bindaas Bro Player Download" })
            setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            setAllowedOverMetered(true)
            setAllowedOverRoaming(true)
            setMimeType(guessMimeType(cleanExt))
            val ua = if (settings.useOttHeaders || settings.userAgent.startsWith("OTTPlayer")) {
                "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)"
            } else {
                settings.userAgent.ifBlank { "VLC/3.0.20 LibVLC/3.0.20" }
            }
            addRequestHeader("User-Agent", ua)
            if (settings.useOttHeaders) {
                addRequestHeader("Referer", "https://ottplayer.tv/")
            }

            val subPath = if (cleanFolder.isNotBlank()) "BindaasBroPlayer/$cleanFolder/$fileName" else "BindaasBroPlayer/$fileName"
            val canWritePublic = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                ContextCompat.checkSelfPermission(appCtx, Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
            try {
                if (canWritePublic) {
                    setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, subPath)
                } else {
                    setDestinationInExternalFilesDir(appCtx, Environment.DIRECTORY_DOWNLOADS, subPath)
                }
            } catch (_: Exception) {
                setDestinationInExternalFilesDir(appCtx, Environment.DIRECTORY_DOWNLOADS, subPath)
            }
        }

        return try {
            val dmId = dm.enqueue(req)
            DownloadTaskInfo(
                key = key,
                dmId = dmId,
                title = title,
                subtitle = subtitle,
                streamUrl = streamUrl,
                fileName = fileName,
                status = DownloadManager.STATUS_PENDING,
                lastUpdatedAtMs = System.currentTimeMillis()
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun guessMimeType(ext: String): String = when (ext.lowercase()) {
        "mkv" -> "video/x-matroska"
        "ts", "m2ts" -> "video/mp2t"
        "webm" -> "video/webm"
        "avi" -> "video/x-msvideo"
        "mov" -> "video/quicktime"
        "apk" -> "application/vnd.android.package-archive"
        else -> "video/mp4"
    }

    // ==================== BACKGROUND OTA APK UPDATE VIA ANDROID DOWNLOADMANAGER ====================

    fun enqueueApkUpdate(info: AppUpdateInfo): ApkDownloadStatus {
        val safeVer = info.versionName.trim().ifBlank { info.versionCode.toString() }
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val fileName = "Bindaas-Bro-Player-v$safeVer.apk"
        val subPath = "BindaasBroPlayer/$fileName"
        val savedDisplay = "Downloads/$subPath"

        // Return immediately if same version is already active or completed on phone storage
        val cur = refreshApkStatusSync()
        if (cur.versionCode == info.versionCode && (cur.isActive || cur.isCompleted)) {
            return cur
        }
        if (cur.dmId > 0L && (cur.isFailed || cur.versionCode != info.versionCode)) {
            try {
                dm.remove(cur.dmId)
            } catch (_: Exception) {
            }
        }

        val req = DownloadManager.Request(Uri.parse(info.downloadUrl)).apply {
            setTitle("Bindaas Bro Player v$safeVer Update")
            setDescription("Saving APK to Phone Storage ($savedDisplay)")
            setMimeType("application/vnd.android.package-archive")
            setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            setAllowedOverMetered(true)
            setAllowedOverRoaming(true)
            val canWritePublic = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                ContextCompat.checkSelfPermission(appCtx, Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
            try {
                if (canWritePublic) {
                    setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, subPath)
                } else {
                    setDestinationInExternalFilesDir(appCtx, Environment.DIRECTORY_DOWNLOADS, subPath)
                }
            } catch (_: Exception) {
                setDestinationInExternalFilesDir(appCtx, Environment.DIRECTORY_DOWNLOADS, subPath)
            }
        }

        return try {
            val dmId = dm.enqueue(req)
            apkPrefs.edit()
                .putLong("dm_id", dmId)
                .putInt("version_code", info.versionCode)
                .putString("version_name", safeVer)
                .putString("file_name", fileName)
                .putString("saved_display", savedDisplay)
                .putBoolean("install_prompted", false)
                .apply()

            val next = ApkDownloadStatus(
                dmId = dmId,
                versionCode = info.versionCode,
                versionName = safeVer,
                fileName = fileName,
                status = DownloadManager.STATUS_PENDING,
                savedDisplayPath = savedDisplay
            )
            _apkUpdateState.value = next
            ensureApkPollingIfActive()
            next
        } catch (_: Exception) {
            ApkDownloadStatus(status = DownloadManager.STATUS_FAILED, fileName = fileName, savedDisplayPath = savedDisplay)
        }
    }

    fun markApkInstallPrompted(dmId: Long) {
        if (apkPrefs.getLong("dm_id", -1L) == dmId) {
            apkPrefs.edit().putBoolean("install_prompted", true).apply()
        }
    }

    fun shouldAutoPromptInstall(dmId: Long): Boolean {
        return apkPrefs.getLong("dm_id", -1L) == dmId && !apkPrefs.getBoolean("install_prompted", false)
    }

    fun onSystemDownloadComplete(completedId: Long) {
        if (completedId <= 0L) return
        val otaId = apkPrefs.getLong("dm_id", -1L)
        if (otaId == completedId) {
            scope.launch { refreshApkProgressOnce() }
        }
        if (_tasks.value.values.any { it.dmId == completedId }) {
            scope.launch { refreshProgressOnce() }
        }
    }

    private fun ensureApkPollingIfActive() {
        if (!_apkUpdateState.value.isActive || apkPollJob?.isActive == true) return
        apkPollJob = scope.launch {
            while (_apkUpdateState.value.isActive) {
                refreshApkProgressOnce()
                delay(450L)
            }
        }
    }

    private suspend fun refreshApkProgressOnce() {
        val next = withContext(Dispatchers.IO) { refreshApkStatusSync() }
        _apkUpdateState.value = next
        if (next.isActive) {
            ensureApkPollingIfActive()
        }
    }

    private fun refreshApkStatusSync(): ApkDownloadStatus {
        val dmId = apkPrefs.getLong("dm_id", -1L)
        if (dmId <= 0L) return ApkDownloadStatus()
        val vc = apkPrefs.getInt("version_code", 0)
        val vn = apkPrefs.getString("version_name", "").orEmpty()
        val fn = apkPrefs.getString("file_name", "").orEmpty()
        val savedDisplay = apkPrefs.getString("saved_display", "Downloads/BindaasBroPlayer/$fn").orEmpty()
        val prev = _apkUpdateState.value
        var cursor: Cursor? = null
        return try {
            cursor = dm.query(DownloadManager.Query().setFilterById(dmId))
            if (cursor != null && cursor.moveToFirst()) {
                val statusCol = cursor.getColumnIndex(DownloadManager.COLUMN_STATUS)
                val dlCol = cursor.getColumnIndex(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                val totCol = cursor.getColumnIndex(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
                val uriCol = cursor.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
                val st = if (statusCol >= 0) cursor.getInt(statusCol) else 0
                val dl = if (dlCol >= 0) cursor.getLong(dlCol).coerceAtLeast(0L) else 0L
                val tot = if (totCol >= 0) cursor.getLong(totCol).coerceAtLeast(0L) else 0L
                var uri = if (uriCol >= 0) cursor.getString(uriCol).orEmpty() else ""
                if (st == DownloadManager.STATUS_SUCCESSFUL) {
                    val contentUri = try { dm.getUriForDownloadedFile(dmId)?.toString().orEmpty() } catch (_: Exception) { "" }
                    if (contentUri.isNotBlank()) uri = contentUri
                }
                val speed = if (st == DownloadManager.STATUS_RUNNING && prev.dmId == dmId && dl > prev.bytesDownloaded) {
                    ((dl - prev.bytesDownloaded) * 2L).coerceAtLeast(0L)
                } else {
                    0L
                }
                ApkDownloadStatus(
                    dmId = dmId,
                    versionCode = vc,
                    versionName = vn,
                    fileName = fn,
                    status = st,
                    bytesDownloaded = dl,
                    bytesTotal = tot,
                    speedBytesPerSec = speed,
                    localUri = uri,
                    savedDisplayPath = savedDisplay
                )
            } else {
                ApkDownloadStatus()
            }
        } catch (_: Exception) {
            prev
        } finally {
            cursor?.close()
        }
    }

    fun removeDownload(key: String) {
        val existing = _tasks.value[key] ?: return
        try {
            dm.remove(existing.dmId)
        } catch (_: Exception) {
        }
        _tasks.value = _tasks.value - key
        persistTasksAsync()
    }

    fun clearFinished() {
        val current = _tasks.value
        val toRemove = current.values.filter { it.isCompleted || it.isFailed }
        toRemove.forEach {
            if (it.isFailed) {
                try {
                    dm.remove(it.dmId)
                } catch (_: Exception) {
                }
            }
        }
        _tasks.value = current.filterValues { it.isActive }
        persistTasksAsync()
    }

    private fun ensurePollingIfActive() {
        val hasActive = _tasks.value.values.any { it.isActive }
        if (!hasActive || pollJob?.isActive == true) return
        pollJob = scope.launch {
            while (_tasks.value.values.any { it.isActive }) {
                refreshProgressOnce()
                delay(450L)
            }
        }
    }

    private suspend fun refreshProgressOnce() {
        val current = _tasks.value
        if (current.isEmpty()) return
        val ids = current.values.map { it.dmId }.toLongArray()
        val nowMs = System.currentTimeMillis()
        val updated = withContext(Dispatchers.IO) {
            val map = current.toMutableMap()
            val byDmId = current.values.associateBy { it.dmId }
            var cursor: Cursor? = null
            try {
                cursor = dm.query(DownloadManager.Query().setFilterById(*ids))
                if (cursor != null) {
                    val idCol = cursor.getColumnIndex(DownloadManager.COLUMN_ID)
                    val statusCol = cursor.getColumnIndex(DownloadManager.COLUMN_STATUS)
                    val dlCol = cursor.getColumnIndex(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                    val totalCol = cursor.getColumnIndex(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
                    val uriCol = cursor.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
                    while (cursor.moveToNext()) {
                        val id = if (idCol >= 0) cursor.getLong(idCol) else -1L
                        val item = byDmId[id] ?: continue
                        val status = if (statusCol >= 0) cursor.getInt(statusCol) else item.status
                        val dl = if (dlCol >= 0) cursor.getLong(dlCol).coerceAtLeast(0L) else item.bytesDownloaded
                        val tot = if (totalCol >= 0) cursor.getLong(totalCol).coerceAtLeast(0L) else item.bytesTotal
                        var uri = if (uriCol >= 0) cursor.getString(uriCol).orEmpty() else item.localUri
                        if (status == DownloadManager.STATUS_SUCCESSFUL) {
                            val dmUri = try { dm.getUriForDownloadedFile(id)?.toString().orEmpty() } catch (_: Exception) { "" }
                            if (dmUri.isNotBlank()) uri = dmUri
                        }
                        val dtMs = (nowMs - item.lastUpdatedAtMs).coerceAtLeast(250L)
                        val speed = if (status == DownloadManager.STATUS_RUNNING && item.lastUpdatedAtMs > 0L && dl >= item.bytesDownloaded) {
                            ((dl - item.bytesDownloaded) * 1000L) / dtMs
                        } else {
                            0L
                        }
                        map[item.key] = item.copy(
                            status = status,
                            bytesDownloaded = dl,
                            bytesTotal = tot,
                            localUri = uri,
                            speedBytesPerSec = speed,
                            lastUpdatedAtMs = nowMs
                        )
                    }
                }
            } catch (_: Exception) {
            } finally {
                cursor?.close()
            }
            map.toMap()
        }
        _tasks.value = updated
        persistTasksAsync()
    }

    private fun persistTasksAsync() {
        val snapshot = _tasks.value.values.map {
            StoredDownloadRecord(
                key = it.key,
                dmId = it.dmId,
                title = it.title,
                subtitle = it.subtitle,
                streamUrl = it.streamUrl,
                fileName = it.fileName,
                status = it.status,
                bytesDownloaded = it.bytesDownloaded,
                bytesTotal = it.bytesTotal,
                localUri = it.localUri
            )
        }
        scope.launch(Dispatchers.IO) {
            try {
                indexFile.bufferedWriter().use { gson.toJson(snapshot, it) }
            } catch (_: Exception) {
            }
        }
    }

    private fun readIndex(): List<StoredDownloadRecord> {
        return try {
            if (!indexFile.exists()) return emptyList()
            indexFile.bufferedReader().use {
                gson.fromJson(it, object : TypeToken<List<StoredDownloadRecord>>() {}.type) ?: emptyList()
            }
        } catch (_: Exception) {
            emptyList()
        }
    }
}
