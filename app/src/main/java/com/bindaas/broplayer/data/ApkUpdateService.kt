package com.bindaas.broplayer.data

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.IBinder
import android.provider.MediaStore
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.bindaas.broplayer.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import okhttp3.Request
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicLong

object ApkDownloadRegistry {
    private const val PREFS_NAME = "apk_update_fast"

    private val _status = MutableStateFlow(ApkDownloadStatus())
    val status: StateFlow<ApkDownloadStatus> = _status.asStateFlow()

    fun updateStatus(next: ApkDownloadStatus) {
        _status.value = next
    }

    fun restoreFromPrefs(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val vc = prefs.getInt("version_code", 0)
        val vn = prefs.getString("version_name", "").orEmpty()
        val fn = prefs.getString("file_name", "").orEmpty()
        val uriStr = prefs.getString("local_uri", "").orEmpty()
        val savedDisplay = prefs.getString("saved_display", "").orEmpty()
        val total = prefs.getLong("bytes_total", 0L)
        if (vc <= 0 || uriStr.isBlank()) return
        val valid = runCatching {
            val u = Uri.parse(uriStr)
            context.contentResolver.openFileDescriptor(u, "r")?.use { it.statSize > 500_000L } ?: false
        }.getOrDefault(false)
        if (valid && !_status.value.isActive) {
            _status.value = ApkDownloadStatus(
                dmId = vc.toLong(),
                versionCode = vc,
                versionName = vn,
                fileName = fn,
                status = 8,
                bytesDownloaded = total,
                bytesTotal = total,
                localUri = uriStr,
                savedDisplayPath = savedDisplay
            )
        }
    }

    fun saveCompleted(
        context: Context,
        versionCode: Int,
        versionName: String,
        fileName: String,
        localUri: String,
        savedDisplay: String,
        totalBytes: Long
    ) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putInt("version_code", versionCode)
            .putString("version_name", versionName)
            .putString("file_name", fileName)
            .putString("local_uri", localUri)
            .putString("saved_display", savedDisplay)
            .putLong("bytes_total", totalBytes)
            .putBoolean("prompted_$versionCode", false)
            .apply()
    }

    fun shouldAutoPrompt(context: Context, versionCode: Int): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return !prefs.getBoolean("prompted_$versionCode", false)
    }

    fun markPrompted(context: Context, versionCode: Int) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putBoolean("prompted_$versionCode", true)
            .apply()
    }
}

class ApkUpdateService : Service() {

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var activeJob: Job? = null

    companion object {
        private const val CH_PROGRESS = "apk_updates_fast"
        private const val CH_DONE = "apk_updates_ready"
        private const val NOTIF_PROGRESS_ID = 7001
        private const val NOTIF_READY_ID = 7002

        private const val EXTRA_URL = "extra_url"
        private const val EXTRA_VER_CODE = "extra_ver_code"
        private const val EXTRA_VER_NAME = "extra_ver_name"

        fun startDownload(context: Context, info: AppUpdateInfo) {
            val intent = Intent(context, ApkUpdateService::class.java).apply {
                putExtra(EXTRA_URL, info.downloadUrl)
                putExtra(EXTRA_VER_CODE, info.versionCode)
                putExtra(EXTRA_VER_NAME, info.versionName)
            }
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Exception) {
                try {
                    context.startService(intent)
                } catch (_: Exception) {
                }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val url = intent?.getStringExtra(EXTRA_URL).orEmpty()
        val versionCode = intent?.getIntExtra(EXTRA_VER_CODE, 0) ?: 0
        val rawVerName = intent?.getStringExtra(EXTRA_VER_NAME).orEmpty()
        if (url.isBlank() || versionCode <= 0) {
            stopSelf(startId)
            return START_NOT_STICKY
        }

        val safeVer = rawVerName.trim().ifBlank { versionCode.toString() }.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val fileName = "Bindaas-Bro-Player-v$safeVer.apk"
        val savedDisplay = "Downloads/BindaasBroPlayer/$fileName"

        ensureNotificationChannels()
        startForegroundCompat("Downloading Bindaas Bro Player v$safeVer...", 0, true)

        activeJob?.cancel()
        activeJob = serviceScope.launch {
            runFastUpdateDownload(url, versionCode, safeVer, fileName, savedDisplay)
            try {
                ServiceCompat.stopForeground(this@ApkUpdateService, ServiceCompat.STOP_FOREGROUND_REMOVE)
            } catch (_: Exception) {
            }
            stopSelf(startId)
        }
        return START_REDELIVER_INTENT
    }

    private fun startForegroundCompat(contentText: String, progress: Int, indeterminate: Boolean) {
        val notif = buildProgressNotification(contentText, progress, indeterminate)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(
                    this,
                    NOTIF_PROGRESS_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIF_PROGRESS_ID, notif)
            }
        } catch (_: Exception) {
        }
    }

    private suspend fun runFastUpdateDownload(
        downloadUrl: String,
        versionCode: Int,
        safeVer: String,
        fileName: String,
        savedDisplay: String
    ) {
        val dmKey = versionCode.toLong()
        ApkDownloadRegistry.updateStatus(
            ApkDownloadStatus(
                dmId = dmKey,
                versionCode = versionCode,
                versionName = safeVer,
                fileName = fileName,
                status = 2,
                savedDisplayPath = savedDisplay
            )
        )

        val updatesDir = File(cacheDir, "updates").apply { mkdirs() }
        val stagingFile = File(updatesDir, "staging_v$safeVer.apk")
        if (stagingFile.exists()) stagingFile.delete()

        val downloadedAtomic = AtomicLong(0L)
        var detectedTotal = 0L
        var supportsRanges = false

        try {
            val headReq = Request.Builder().url(downloadUrl).head().build()
            IptvHttpClients.sharedClient.newCall(headReq).execute().use { resp ->
                if (resp.isSuccessful) {
                    detectedTotal = resp.header("Content-Length")?.toLongOrNull() ?: 0L
                    supportsRanges = resp.header("Accept-Ranges")?.contains("bytes", ignoreCase = true) == true
                }
            }
        } catch (_: Exception) {
        }

        val progressTicker = serviceScope.launch {
            var lastBytes = 0L
            var lastTickMs = System.currentTimeMillis()
            while (isActive) {
                delay(280L)
                val now = System.currentTimeMillis()
                val cur = downloadedAtomic.get()
                val dt = (now - lastTickMs).coerceAtLeast(150L)
                val speed = if (cur >= lastBytes) ((cur - lastBytes) * 1000L) / dt else 0L
                lastBytes = cur
                lastTickMs = now
                val pct = if (detectedTotal > 0L) ((cur * 100L) / detectedTotal).toInt().coerceIn(0, 99) else 0
                val nextStatus = ApkDownloadStatus(
                    dmId = dmKey,
                    versionCode = versionCode,
                    versionName = safeVer,
                    fileName = fileName,
                    status = 2,
                    bytesDownloaded = cur,
                    bytesTotal = detectedTotal,
                    speedBytesPerSec = speed,
                    savedDisplayPath = savedDisplay
                )
                ApkDownloadRegistry.updateStatus(nextStatus)
                updateNotificationProgress(safeVer, pct, cur, detectedTotal, speed)
            }
        }

        var downloadSucceeded = false
        try {
            if (supportsRanges && detectedTotal > 2_000_000L) {
                downloadSucceeded = downloadParallelRanges(downloadUrl, stagingFile, detectedTotal, downloadedAtomic)
            }
            if (!downloadSucceeded) {
                downloadedAtomic.set(0L)
                if (stagingFile.exists()) stagingFile.delete()
                downloadSucceeded = downloadSingleStreamFast(downloadUrl, stagingFile, downloadedAtomic) { tot ->
                    if (tot > 0L) detectedTotal = tot
                }
            }
        } finally {
            progressTicker.cancel()
        }

        if (!downloadSucceeded || !stagingFile.exists() || stagingFile.length() < 500_000L) {
            stagingFile.delete()
            ApkDownloadRegistry.updateStatus(
                ApkDownloadStatus(
                    dmId = dmKey,
                    versionCode = versionCode,
                    versionName = safeVer,
                    fileName = fileName,
                    status = 16,
                    savedDisplayPath = savedDisplay
                )
            )
            return
        }

        val finalSize = stagingFile.length()
        val finalUri = saveApkToPhoneStorage(stagingFile, fileName)
        stagingFile.delete()

        if (finalUri == null) {
            ApkDownloadRegistry.updateStatus(
                ApkDownloadStatus(
                    dmId = dmKey,
                    versionCode = versionCode,
                    versionName = safeVer,
                    fileName = fileName,
                    status = 16,
                    savedDisplayPath = savedDisplay
                )
            )
            return
        }

        val uriStr = finalUri.toString()
        ApkDownloadRegistry.saveCompleted(
            context = applicationContext,
            versionCode = versionCode,
            versionName = safeVer,
            fileName = fileName,
            localUri = uriStr,
            savedDisplay = savedDisplay,
            totalBytes = finalSize
        )
        ApkDownloadRegistry.updateStatus(
            ApkDownloadStatus(
                dmId = dmKey,
                versionCode = versionCode,
                versionName = safeVer,
                fileName = fileName,
                status = 8,
                bytesDownloaded = finalSize,
                bytesTotal = finalSize,
                speedBytesPerSec = 0L,
                localUri = uriStr,
                savedDisplayPath = savedDisplay
            )
        )
        showReadyToInstallNotification(safeVer, savedDisplay, finalUri)
    }

    private suspend fun downloadParallelRanges(
        url: String,
        destFile: File,
        totalBytes: Long,
        downloadedAtomic: AtomicLong
    ): Boolean = try {
        val parts = 4
        val chunkSize = totalBytes / parts
        RandomAccessFile(destFile, "rw").use { raf ->
            raf.setLength(totalBytes)
            val channel = raf.channel
            coroutineScope {
                val jobs = (0 until parts).map { idx ->
                    val start = idx * chunkSize
                    val end = if (idx == parts - 1) totalBytes - 1L else ((idx + 1) * chunkSize - 1L)
                    async(Dispatchers.IO) {
                        val req = Request.Builder()
                            .url(url)
                            .header("Range", "bytes=$start-$end")
                            .get()
                            .build()
                        IptvHttpClients.sharedClient.newCall(req).execute().use { resp ->
                            if (!resp.isSuccessful) error("HTTP ${resp.code}")
                            val body = resp.body ?: error("Empty range body")
                            body.byteStream().use { input ->
                                val buf = ByteArray(64 * 1024)
                                var offset = start
                                while (true) {
                                    val n = input.read(buf)
                                    if (n == -1) break
                                    val bb = ByteBuffer.wrap(buf, 0, n)
                                    while (bb.hasRemaining()) {
                                        offset += channel.write(bb, offset).toLong()
                                    }
                                    downloadedAtomic.addAndGet(n.toLong())
                                }
                            }
                        }
                    }
                }
                jobs.awaitAll()
            }
        }
        destFile.length() == totalBytes
    } catch (_: Exception) {
        false
    }

    private fun downloadSingleStreamFast(
        url: String,
        destFile: File,
        downloadedAtomic: AtomicLong,
        onTotalKnown: (Long) -> Unit
    ): Boolean = try {
        val req = Request.Builder().url(url).get().build()
        IptvHttpClients.sharedClient.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) return false
            val body = resp.body ?: return false
            val tot = body.contentLength()
            if (tot > 0L) onTotalKnown(tot)
            body.byteStream().use { input ->
                FileOutputStream(destFile).use { out ->
                    val buf = ByteArray(128 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n == -1) break
                        out.write(buf, 0, n)
                        downloadedAtomic.addAndGet(n.toLong())
                    }
                    out.flush()
                }
            }
        }
        destFile.exists() && destFile.length() > 500_000L
    } catch (_: Exception) {
        false
    }

    private fun saveApkToPhoneStorage(sourceFile: File, fileName: String): Uri? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(MediaStore.Downloads.MIME_TYPE, "application/vnd.android.package-archive")
                    put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/BindaasBroPlayer")
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val resolver = contentResolver
                val itemUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (itemUri != null) {
                    resolver.openOutputStream(itemUri)?.use { out ->
                        FileInputStream(sourceFile).use { input ->
                            val buf = ByteArray(128 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n == -1) break
                                out.write(buf, 0, n)
                            }
                            out.flush()
                        }
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    resolver.update(itemUri, values, null, null)
                    return itemUri
                }
            } catch (_: Exception) {
            }
        }

        // Legacy Android 7-9 or fallback
        return try {
            val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                ?.let { File(it, "BindaasBroPlayer") }
                ?: File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "BindaasBroPlayer")
            dir.mkdirs()
            val outFile = File(dir, fileName)
            if (outFile.exists()) outFile.delete()
            FileInputStream(sourceFile).use { input ->
                FileOutputStream(outFile).use { out ->
                    val buf = ByteArray(128 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n == -1) break
                        out.write(buf, 0, n)
                    }
                    out.flush()
                }
            }
            FileProvider.getUriForFile(this, "${packageName}.fileprovider", outFile)
        } catch (_: Exception) {
            try {
                val fallbackDir = File(filesDir, "updates").apply { mkdirs() }
                val fallbackFile = File(fallbackDir, fileName)
                sourceFile.copyTo(fallbackFile, overwrite = true)
                FileProvider.getUriForFile(this, "${packageName}.fileprovider", fallbackFile)
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun ensureNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CH_PROGRESS) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(CH_PROGRESS, "App Update Downloads", NotificationManager.IMPORTANCE_LOW)
                )
            }
            if (nm.getNotificationChannel(CH_DONE) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(CH_DONE, "App Update Ready", NotificationManager.IMPORTANCE_DEFAULT)
                )
            }
        }
    }

    private fun buildProgressNotification(text: String, pct: Int, indeterminate: Boolean): Notification {
        return NotificationCompat.Builder(this, CH_PROGRESS)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Bindaas Bro Player Update")
            .setContentText(text)
            .setProgress(100, pct, indeterminate)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    private fun updateNotificationProgress(ver: String, pct: Int, dlBytes: Long, totBytes: Long, speed: Long) {
        val speedStr = when {
            speed >= 1024L * 1024L -> String.format(" • %.1f MB/s", speed / (1024.0 * 1024.0))
            speed >= 1024L -> String.format(" • %d KB/s", speed / 1024L)
            else -> ""
        }
        val msg = if (totBytes > 0L) {
            String.format("v%s: %d%% (%.1f / %.1f MB)%s", ver, pct, dlBytes / 1048576.0, totBytes / 1048576.0, speedStr)
        } else {
            String.format("v%s: %.1f MB%s", ver, dlBytes / 1048576.0, speedStr)
        }
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            nm.notify(NOTIF_PROGRESS_ID, buildProgressNotification(msg, pct, totBytes <= 0L))
        } catch (_: Exception) {
        }
    }

    private fun showReadyToInstallNotification(ver: String, savedDisplay: String, apkUri: Uri) {
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val pi = PendingIntent.getActivity(
            this,
            901,
            installIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(this, CH_DONE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Bindaas Bro Player v$ver Ready to Install")
            .setContentText("Saved to $savedDisplay — Tap to install")
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            nm.notify(NOTIF_READY_ID, notif)
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        serviceScope.cancel()
        super.onDestroy()
    }
}
