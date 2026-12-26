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

class VideoDownloadManager(context: Context) {
    private val appCtx = context.applicationContext
    private val dm = appCtx.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
    private val gson = Gson()
    private val indexFile = File(appCtx.filesDir, "downloads_index.json")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val _tasks = MutableStateFlow<Map<String, DownloadTaskInfo>>(emptyMap())
    val tasks: StateFlow<Map<String, DownloadTaskInfo>> = _tasks.asStateFlow()

    private var pollJob: Job? = null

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
        if (streamUrl.isBlank()) return false
        val existing = _tasks.value[key]
        if (existing != null && (existing.isActive || existing.isCompleted)) {
            return false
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
            val info = DownloadTaskInfo(
                key = key,
                dmId = dmId,
                title = title,
                subtitle = subtitle,
                streamUrl = streamUrl,
                fileName = fileName,
                status = DownloadManager.STATUS_PENDING
            )
            _tasks.value = _tasks.value + (key to info)
            persistTasksAsync()
            ensurePollingIfActive()
            true
        } catch (_: Exception) {
            false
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
                delay(1000L)
            }
        }
    }

    private suspend fun refreshProgressOnce() {
        val current = _tasks.value
        if (current.isEmpty()) return
        val ids = current.values.map { it.dmId }.toLongArray()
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
                        map[item.key] = item.copy(
                            status = status,
                            bytesDownloaded = dl,
                            bytesTotal = tot,
                            localUri = uri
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
