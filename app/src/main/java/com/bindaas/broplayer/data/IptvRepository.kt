package com.bindaas.broplayer.data

import android.util.Base64
import com.google.gson.JsonElement
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.google.gson.Strictness
import com.google.gson.stream.JsonReader
import com.google.gson.stream.JsonToken
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import okhttp3.ConnectionPool
import okhttp3.Dispatcher
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.Reader
import java.net.URLEncoder
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.text.SimpleDateFormat
import java.util.Date
import java.util.LinkedHashMap
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager
import kotlin.random.Random

object IptvHttpClients {
    val sharedClient: OkHttpClient by lazy { buildClient(allowInsecure = true) }

    // High-concurrency, fast-timeout client dedicated to Coil thumbnails & channel logos
    val fastImageClient: OkHttpClient by lazy {
        val disp = Dispatcher().apply {
            maxRequests = 64
            maxRequestsPerHost = 24
        }
        val builder = OkHttpClient.Builder()
            .dispatcher(disp)
            .connectionPool(ConnectionPool(32, 30, TimeUnit.SECONDS))
            .connectTimeout(5, TimeUnit.SECONDS)
            .readTimeout(8, TimeUnit.SECONDS)
            .callTimeout(10, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
        try {
            val trustAll = arrayOf<TrustManager>(
                object : X509TrustManager {
                    override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                    override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
                    override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
                }
            )
            val sslContext = SSLContext.getInstance("TLS")
            sslContext.init(null, trustAll, SecureRandom())
            builder.sslSocketFactory(sslContext.socketFactory, trustAll[0] as X509TrustManager)
            builder.hostnameVerifier { _, _ -> true }
        } catch (_: Exception) {
        }
        builder.build()
    }

    fun buildClient(allowInsecure: Boolean = true): OkHttpClient {
        val disp = Dispatcher().apply {
            maxRequests = 64
            maxRequestsPerHost = 16
        }
        val builder = OkHttpClient.Builder()
            .dispatcher(disp)
            .connectionPool(ConnectionPool(16, 45, TimeUnit.SECONDS))
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)

        if (allowInsecure) {
            try {
                val trustAll = arrayOf<TrustManager>(
                    object : X509TrustManager {
                        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
                        override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
                    }
                )
                val sslContext = SSLContext.getInstance("TLS")
                sslContext.init(null, trustAll, SecureRandom())
                builder.sslSocketFactory(sslContext.socketFactory, trustAll[0] as X509TrustManager)
                builder.hostnameVerifier { _, _ -> true }
            } catch (_: Exception) {
            }
        }
        return builder.build()
    }
}

class IptvRepository {

    private fun buildRequest(url: String, settings: AppSettings): Request {
        val builder = Request.Builder().url(url).get()
        if (settings.useOttHeaders || settings.userAgent.startsWith("OTTPlayer")) {
            val deviceId = buildString {
                repeat(10) { append(Random.nextInt(10)) }
            }
            builder.header("User-Agent", "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)")
            builder.header("X-Requested-With", "com.ottplayermobile")
            builder.header("Referer", "https://ottplayer.tv/")
            builder.header("X-OTT-Device-ID", deviceId)
            builder.header("X-OTT-Version", "4.0.2")
            builder.header("X-OTT-Platform", "android")
            builder.header("Pragma", "no-cache")
            builder.header("Cache-Control", "no-cache")
        } else {
            builder.header("User-Agent", settings.userAgent.ifBlank { "VLC/3.0.20 LibVLC/3.0.20" })
        }
        builder.header("Accept", "*/*")
        return builder.build()
    }

    private fun clientFor(settings: AppSettings): OkHttpClient {
        return if (settings.allowInsecureTls) IptvHttpClients.sharedClient
        else IptvHttpClients.buildClient(allowInsecure = false)
    }

    private suspend fun fetchString(url: String, settings: AppSettings, maxChars: Int = 32 * 1024 * 1024): Pair<Int, String> =
        withContext(Dispatchers.IO) {
            val req = buildRequest(url, settings)
            clientFor(settings).newCall(req).execute().use { resp ->
                val code = resp.code
                val body = resp.body
                if (body == null) return@withContext code to ""
                val reader = body.charStream()
                val sb = StringBuilder()
                val buf = CharArray(8192)
                var read: Int
                while (reader.read(buf).also { read = it } != -1) {
                    val remaining = maxChars - sb.length
                    if (remaining <= 0) break
                    sb.append(buf, 0, minOf(read, remaining))
                }
                code to sb.toString()
            }
        }

    private suspend fun probeM3uHead(url: String, settings: AppSettings): Pair<Int, String> =
        withContext(Dispatchers.IO) {
            val req = buildRequest(url, settings)
            clientFor(settings).newCall(req).execute().use { resp ->
                val code = resp.code
                val body = resp.body ?: return@withContext code to ""
                val reader = body.charStream()
                val buf = CharArray(4096)
                val n = reader.read(buf)
                val head = if (n > 0) String(buf, 0, n) else ""
                code to head
            }
        }

    suspend fun verifyPlaylist(draft: SavedPlaylist, settings: AppSettings): SavedPlaylist {
        if (draft.type == PlaylistType.LOCAL_M3U && draft.rawM3uText.isNotBlank()) {
            val parsed = M3uParser.parseM3uContent(draft.rawM3uText)
            val total = parsed.liveChannels.size + parsed.vodMovies.size + parsed.seriesItems.size
            return draft.copy(
                status = if (total > 0) "Active" else "Empty M3U",
                expiryDate = "Unlimited",
                channelsCount = parsed.liveChannels.size,
                moviesCount = parsed.vodMovies.size,
                seriesCount = parsed.seriesItems.size,
                isWorking = total > 0,
                lastCheckedAt = System.currentTimeMillis()
            )
        }

        val xt = resolveXtream(draft)
        if (xt != null) {
            val encUser = URLEncoder.encode(xt.username, "UTF-8")
            val encPass = URLEncoder.encode(xt.password, "UTF-8")
            val endpoints = listOf(
                "${xt.serverUrl}/player_api.php?username=$encUser&password=$encPass",
                "${xt.serverUrl}/panel_api.php?username=$encUser&password=$encPass"
            )
            for (ep in endpoints) {
                try {
                    val (code, body) = fetchString(ep, settings, 2 * 1024 * 1024)
                    if (code in 200..299 && body.trimStart().startsWith("{")) {
                        val root = JsonParser.parseString(body).asJsonObject
                        val ui = root.getAsJsonObject("user_info")
                        if (ui != null) {
                            val rawStatus = ui.get("status")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty().ifBlank {
                                if (ui.get("auth")?.takeIf { !it.isJsonNull }?.asString == "1") "Active" else "Invalid"
                            }
                            val expStr = ui.get("exp_date")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty()
                            val expSec = expStr.toLongOrNull()?.takeIf { it > 0L }
                            val nowSec = System.currentTimeMillis() / 1000L
                            val isExpired = rawStatus.equals("expired", true) || (expSec != null && expSec < nowSec)
                            val isBanned = rawStatus.equals("banned", true) || rawStatus.equals("disabled", true)
                            val authVal = ui.get("auth")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty()
                            val isAuthZero = authVal == "0"
                            val working = !isExpired && !isBanned && !isAuthZero &&
                                (rawStatus.equals("active", true) || authVal == "1")
                            val expiryFormatted = if (expSec != null) {
                                SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(expSec * 1000L))
                            } else "Unlimited"
                            val activeCons = ui.get("active_cons")?.takeIf { !it.isJsonNull }?.asString?.toIntOrNull()
                            val maxCons = ui.get("max_connections")?.takeIf { !it.isJsonNull }?.asString?.toIntOrNull()
                            val trialStr = ui.get("is_trial")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty()
                            val isTrial = trialStr == "1" || trialStr.equals("true", true)
                            val si = root.getAsJsonObject("server_info")
                            val serverTz = si?.get("timezone")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty().ifBlank { "UTC" }

                            return draft.copy(
                                type = PlaylistType.XTREAM,
                                serverUrl = xt.serverUrl,
                                username = ui.get("username")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty().ifBlank { xt.username },
                                password = ui.get("password")?.takeIf { !it.isJsonNull }?.asString?.trim().orEmpty().ifBlank { xt.password },
                                m3uUrl = draft.m3uUrl.ifBlank {
                                    "${xt.serverUrl}/get.php?username=${xt.username}&password=${xt.password}&type=m3u_plus&output=${settings.xtreamLiveFormat}"
                                },
                                status = if (isExpired) "Expired" else rawStatus,
                                expiryDate = expiryFormatted,
                                expTimestamp = expSec,
                                activeCons = activeCons,
                                maxCons = maxCons,
                                isTrial = isTrial,
                                isWorking = working,
                                serverTimezone = serverTz,
                                lastCheckedAt = System.currentTimeMillis()
                            )
                        }
                    }
                } catch (_: Exception) {
                }
            }
        }

        val targetUrl = draft.effectiveExportUrl()
        if (targetUrl.isBlank()) {
            return draft.copy(status = "Invalid URL", isWorking = false, lastCheckedAt = System.currentTimeMillis())
        }
        return try {
            val (code, head) = probeM3uHead(targetUrl, settings)
            val isM3u = code in 200..299 && (
                head.contains("#EXTM3U", ignoreCase = true) ||
                    head.contains("#EXTINF", ignoreCase = true) ||
                    head.contains("#EXT-X-", ignoreCase = true)
                )
            draft.copy(
                status = if (isM3u) "Working M3U" else "HTTP $code",
                expiryDate = draft.expiryDate.ifBlank { "Unlimited" },
                isWorking = isM3u,
                lastCheckedAt = System.currentTimeMillis()
            )
        } catch (e: Exception) {
            draft.copy(
                status = e.message?.take(36) ?: "Offline",
                isWorking = false,
                lastCheckedAt = System.currentTimeMillis()
            )
        }
    }

    suspend fun batchImportWorkingM3us(
        rawTextOrUrls: String,
        settings: AppSettings,
        verifyEach: Boolean,
        onProgress: (done: Int, total: Int, workingFound: Int) -> Unit
    ): List<SavedPlaylist> = coroutineScope {
        val urls = M3uParser.extractUrlsFromMessyText(rawTextOrUrls)
        if (urls.isEmpty()) return@coroutineScope emptyList()

        val sem = Semaphore(6)
        var doneCount = 0
        var workingCount = 0
        val lock = Any()

        val results = urls.mapIndexed { idx, url ->
            async(Dispatchers.IO) {
                sem.withPermit {
                    val xt = M3uParser.extractXtreamFromUrl(url)
                    val hostLabel = try {
                        android.net.Uri.parse(url).host ?: "Server ${idx + 1}"
                    } catch (_: Exception) {
                        "Playlist ${idx + 1}"
                    }
                    val label = if (xt != null && xt.username.isNotBlank()) {
                        "$hostLabel (${xt.username})"
                    } else {
                        hostLabel
                    }
                    val draft = SavedPlaylist(
                        name = label,
                        type = if (xt != null) PlaylistType.XTREAM else PlaylistType.M3U_URL,
                        m3uUrl = url,
                        serverUrl = xt?.serverUrl ?: "",
                        username = xt?.username ?: "",
                        password = xt?.password ?: ""
                    )
                    val verified = if (verifyEach) verifyPlaylist(draft, settings) else draft.copy(status = "Saved", isWorking = true)
                    synchronized(lock) {
                        doneCount++
                        if (verified.isWorking) workingCount++
                        onProgress(doneCount, urls.size, workingCount)
                    }
                    verified
                }
            }
        }.map { it.await() }

        results.filter { it.isWorking }
    }

    suspend fun loadFullContent(playlist: SavedPlaylist, settings: AppSettings): LoadedPlaylistContent {
        if (playlist.type == PlaylistType.LOCAL_M3U && playlist.rawM3uText.isNotBlank()) {
            return M3uParser.parseM3uContent(playlist.rawM3uText)
        }

        val xt = resolveXtream(playlist)
        if (xt != null) {
            try {
                val xtreamContent = loadXtreamContent(xt, settings)
                if (xtreamContent.liveChannels.isNotEmpty() || xtreamContent.vodMovies.isNotEmpty() || xtreamContent.seriesItems.isNotEmpty()) {
                    return xtreamContent
                }
            } catch (_: Exception) {
                // Fall back to direct M3U playlist download if panel blocks player_api actions
            }
        }

        val url = playlist.effectiveExportUrl()
        val (code, body) = fetchString(url, settings, 48 * 1024 * 1024)
        if (code !in 200..299 || body.isBlank()) {
            throw IllegalStateException("Failed to download playlist (HTTP $code)")
        }
        return M3uParser.parseM3uContent(body)
    }

    suspend fun loadVodSectionOnly(playlist: SavedPlaylist, settings: AppSettings): Pair<List<MediaCategory>, List<VodMovie>> {
        val xt = resolveXtream(playlist) ?: return emptyList<MediaCategory>() to emptyList()
        val u = URLEncoder.encode(xt.username, "UTF-8")
        val p = URLEncoder.encode(xt.password, "UTF-8")
        val apiBase = "${xt.serverUrl}/player_api.php?username=$u&password=$p"

        val rawCats = streamCategories("$apiBase&action=get_vod_categories", settings)
        val catMap = rawCats.associate { it.id to it.name }
        var movies = streamVodMovies("$apiBase&action=get_vod_streams", settings, xt, catMap)

        // Some customized panels reject unfiltered get_vod_streams and require category_id per query
        if (movies.isEmpty() && rawCats.isNotEmpty()) {
            movies = fetchVodMoviesByCategory(apiBase, rawCats, xt, settings)
        }
        return attachCounts(rawCats, movies.groupingBy { it.categoryId }.eachCount()) to movies
    }

    private suspend fun loadXtreamContent(xt: ExtractedXtream, settings: AppSettings): LoadedPlaylistContent =
        coroutineScope {
            val u = URLEncoder.encode(xt.username, "UTF-8")
            val p = URLEncoder.encode(xt.password, "UTF-8")
            val apiBase = "${xt.serverUrl}/player_api.php?username=$u&password=$p"
            val ext = settings.xtreamLiveFormat.ifBlank { "ts" }

            // Throttle to max 2 concurrent calls so IPTV panels don't rate-limit (429) get_vod_streams
            val sem = Semaphore(2)

            val liveCatsDeferred = async(Dispatchers.IO) { sem.withPermit { streamCategories("$apiBase&action=get_live_categories", settings) } }
            val vodCatsDeferred = async(Dispatchers.IO) { sem.withPermit { streamCategories("$apiBase&action=get_vod_categories", settings) } }
            val seriesCatsDeferred = async(Dispatchers.IO) { sem.withPermit { streamCategories("$apiBase&action=get_series_categories", settings) } }

            val rawLiveCats = liveCatsDeferred.await()
            val liveCatMap = rawLiveCats.associate { it.id to it.name }

            val rawVodCats = vodCatsDeferred.await()
            val vodCatMap = rawVodCats.associate { it.id to it.name }

            val rawSeriesCats = seriesCatsDeferred.await()
            val seriesCatMap = rawSeriesCats.associate { it.id to it.name }

            val liveDeferred = async(Dispatchers.IO) { sem.withPermit { streamLiveChannels("$apiBase&action=get_live_streams", settings, xt, ext, liveCatMap) } }
            val vodDeferred = async(Dispatchers.IO) { sem.withPermit { streamVodMovies("$apiBase&action=get_vod_streams", settings, xt, vodCatMap) } }
            val seriesDeferred = async(Dispatchers.IO) { sem.withPermit { streamSeriesItems("$apiBase&action=get_series", settings, seriesCatMap) } }

            val liveChannels = liveDeferred.await()
            var vodMovies = vodDeferred.await()
            val seriesItems = seriesDeferred.await()

            // Fallback per-category VOD fetch if panel blocked bulk get_vod_streams
            if (vodMovies.isEmpty() && rawVodCats.isNotEmpty()) {
                vodMovies = fetchVodMoviesByCategory(apiBase, rawVodCats, xt, settings)
            }

            LoadedPlaylistContent(
                liveCategories = attachCounts(rawLiveCats, liveChannels.groupingBy { it.categoryId }.eachCount()),
                liveChannels = liveChannels,
                vodCategories = attachCounts(rawVodCats, vodMovies.groupingBy { it.categoryId }.eachCount()),
                vodMovies = vodMovies,
                seriesCategories = attachCounts(rawSeriesCats, seriesItems.groupingBy { it.categoryId }.eachCount()),
                seriesItems = seriesItems,
                isXtreamBacked = true
            )
        }

    private suspend fun fetchVodMoviesByCategory(
        apiBase: String,
        vodCats: List<MediaCategory>,
        xt: ExtractedXtream,
        settings: AppSettings
    ): List<VodMovie> = coroutineScope {
        val sem = Semaphore(3)
        val catMap = vodCats.associate { it.id to it.name }
        val collected = ArrayList<VodMovie>()
        val perCat = vodCats.take(30).map { cat ->
            async(Dispatchers.IO) {
                sem.withPermit {
                    streamVodMovies(
                        "$apiBase&action=get_vod_streams&category_id=${URLEncoder.encode(cat.id, "UTF-8")}",
                        settings,
                        xt,
                        catMap
                    )
                }
            }
        }
        for (def in perCat) {
            collected.addAll(def.await())
        }
        collected.distinctBy { it.id }
    }

    suspend fun loadSeriesEpisodes(playlist: SavedPlaylist, seriesId: String, settings: AppSettings): List<SeriesSeasonGroup> {
        return loadSeriesDetail(
            playlist = playlist,
            series = SeriesItem(id = seriesId, num = 0, name = ""),
            settings = settings
        ).seasons
    }

    suspend fun loadVodDetail(playlist: SavedPlaylist, movie: VodMovie, settings: AppSettings): VodRichDetail = coroutineScope {
        val xt = resolveXtream(playlist)
        var plot = movie.plot
        var genre = movie.genre
        var cast = movie.cast
        var director = movie.director
        var release = movie.releaseDate
        var duration = movie.duration
        var rating = movie.rating
        var backdrop = movie.backdropUrl
        var addedTs = movie.addedTimestamp
        val structuredCast = ArrayList<CastMember>()

        if (xt != null) {
            try {
                val u = URLEncoder.encode(xt.username, "UTF-8")
                val p = URLEncoder.encode(xt.password, "UTF-8")
                val url = "${xt.serverUrl}/player_api.php?username=$u&password=$p&action=get_vod_info&vod_id=${URLEncoder.encode(movie.id, "UTF-8")}"
                val (code, body) = fetchString(url, settings, 2 * 1024 * 1024)
                if (code in 200..299 && body.trimStart().startsWith("{")) {
                    val root = JsonParser.parseString(body).takeIf { it.isJsonObject }?.asJsonObject
                    val info = root?.get("info")?.takeIf { it.isJsonObject }?.asJsonObject
                    val mvData = root?.get("movie_data")?.takeIf { it.isJsonObject }?.asJsonObject
                    if (info != null) {
                        plot = info.str("plot", "description", "overview").ifBlank { plot }
                        genre = info.str("genre", "genres").ifBlank { genre }
                        director = info.str("director").ifBlank { director }
                        release = info.str("releasedate", "releaseDate", "release_date").ifBlank { release }
                        duration = formatDurationText(info.str("duration"), info.str("duration_secs")).ifBlank { duration }
                        rating = info.str("rating", "rating_5based").takeIf { it.isNotBlank() && it != "0" } ?: rating
                        backdrop = extractBackdrop(info).ifBlank { backdrop }
                        val rawCastStr = info.str("cast", "actors")
                        if (rawCastStr.isNotBlank()) cast = rawCastStr
                        extractStructuredCast(info.get("cast"), "Cast", structuredCast)
                        extractStructuredCast(info.get("actors"), "Cast", structuredCast)
                        extractStructuredCast(info.get("credits"), "Cast", structuredCast)
                    }
                    if (mvData != null) {
                        val added = parseAddedTimestamp(mvData.str("added"))
                        if (added > 0L) addedTs = added
                    }
                }
            } catch (_: Exception) {
            }
        }

        val combinedMembers = buildCastMembersList(director, cast, structuredCast)
        val withPhotos = populateCastPhotos(combinedMembers, settings)
        VodRichDetail(
            movieId = movie.id,
            plot = plot,
            genre = genre,
            castText = cast,
            director = director,
            releaseDate = release,
            duration = duration,
            rating = rating,
            backdropUrl = backdrop.ifBlank { movie.posterUrl },
            addedTimestamp = addedTs,
            castMembers = withPhotos,
            isLoading = false
        )
    }

    suspend fun loadSeriesDetail(playlist: SavedPlaylist, series: SeriesItem, settings: AppSettings): SeriesRichDetail = coroutineScope {
        val xt = resolveXtream(playlist)
        var plot = series.plot
        var genre = series.genre
        var cast = series.cast
        var director = series.director
        var release = series.releaseDate
        var duration = series.episodeRunTime
        var rating = series.rating
        var backdrop = series.backdropUrl
        var addedTs = series.addedTimestamp
        val structuredCast = ArrayList<CastMember>()
        val groups = ArrayList<SeriesSeasonGroup>()

        if (xt != null) {
            try {
                val u = URLEncoder.encode(xt.username, "UTF-8")
                val p = URLEncoder.encode(xt.password, "UTF-8")
                val url = "${xt.serverUrl}/player_api.php?username=$u&password=$p&action=get_series_info&series_id=${URLEncoder.encode(series.id, "UTF-8")}"
                val (code, body) = fetchString(url, settings, 4 * 1024 * 1024)
                if (code in 200..299 && body.trimStart().startsWith("{")) {
                    val root = JsonParser.parseString(body).takeIf { it.isJsonObject }?.asJsonObject
                    val info = root?.get("info")?.takeIf { it.isJsonObject }?.asJsonObject
                    if (info != null) {
                        plot = info.str("plot", "description", "overview").ifBlank { plot }
                        genre = info.str("genre", "genres").ifBlank { genre }
                        director = info.str("director").ifBlank { director }
                        release = info.str("releaseDate", "releasedate", "release_date").ifBlank { release }
                        duration = formatDurationText(info.str("episode_run_time"), "").ifBlank { duration }
                        rating = info.str("rating", "rating_5based").takeIf { it.isNotBlank() && it != "0" } ?: rating
                        backdrop = extractBackdrop(info).ifBlank { backdrop }
                        val rawCastStr = info.str("cast", "actors")
                        if (rawCastStr.isNotBlank()) cast = rawCastStr
                        val lm = parseAddedTimestamp(info.str("last_modified", "added"))
                        if (lm > 0L) addedTs = lm
                        extractStructuredCast(info.get("cast"), "Cast", structuredCast)
                        extractStructuredCast(info.get("actors"), "Cast", structuredCast)
                    }
                    val episodesElem = root?.get("episodes")
                    if (episodesElem != null && episodesElem.isJsonObject) {
                        for ((seasonKey, elem) in episodesElem.asJsonObject.entrySet()) {
                            val seasonNum = seasonKey.toIntOrNull() ?: 1
                            if (!elem.isJsonArray) continue
                            val eps = parseEpisodeArray(elem.asJsonArray, seasonNum, xt)
                            if (eps.isNotEmpty()) groups.add(SeriesSeasonGroup(seasonNum, eps.sortedBy { it.episodeNum }))
                        }
                    } else if (episodesElem != null && episodesElem.isJsonArray) {
                        val eps = parseEpisodeArray(episodesElem.asJsonArray, 1, xt)
                        if (eps.isNotEmpty()) groups.add(SeriesSeasonGroup(1, eps.sortedBy { it.episodeNum }))
                    }
                }
            } catch (_: Exception) {
            }
        }

        val combinedMembers = buildCastMembersList(director, cast, structuredCast)
        val withPhotos = populateCastPhotos(combinedMembers, settings)
        SeriesRichDetail(
            seriesId = series.id,
            plot = plot,
            genre = genre,
            castText = cast,
            director = director,
            releaseDate = release,
            rating = rating,
            duration = duration,
            backdropUrl = backdrop.ifBlank { series.coverUrl },
            addedTimestamp = addedTs,
            castMembers = withPhotos,
            seasons = groups.sortedBy { it.seasonNum },
            isLoading = false
        )
    }

    private val castPhotoCache = ConcurrentHashMap<String, String>()

    private suspend fun populateCastPhotos(members: List<CastMember>, settings: AppSettings): List<CastMember> = coroutineScope {
        if (members.isEmpty()) return@coroutineScope emptyList()
        val limited = members.take(12)
        val sem = Semaphore(4)
        limited.map { m ->
            async(Dispatchers.IO) {
                if (m.photoUrl.isNotBlank()) return@async m
                val key = m.name.trim().lowercase()
                val cached = castPhotoCache[key]
                if (cached != null) return@async m.copy(photoUrl = cached)
                sem.withPermit {
                    val fetched = fetchWikipediaPortrait(m.name, settings)
                    castPhotoCache[key] = fetched
                    m.copy(photoUrl = fetched)
                }
            }
        }.map { it.await() }
    }

    private fun fetchWikipediaPortrait(personName: String, settings: AppSettings): String {
        val clean = personName.trim()
        if (clean.length < 3) return ""
        return try {
            val slug = URLEncoder.encode(clean.replace(' ', '_'), "UTF-8")
            val req = Request.Builder()
                .url("https://en.wikipedia.org/api/rest_v1/page/summary/$slug")
                .header("User-Agent", "BindaasBroPlayer/2.5")
                .header("Accept", "application/json")
                .get()
                .build()
            clientFor(settings).newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return ""
                val body = resp.body?.string().orEmpty()
                if (!body.startsWith("{")) return ""
                val root = JsonParser.parseString(body).takeIf { it.isJsonObject }?.asJsonObject ?: return ""
                val thumb = root.getAsJsonObject("thumbnail") ?: return ""
                thumb.str("source")
            }
        } catch (_: Exception) {
            ""
        }
    }

    private fun buildCastMembersList(
        director: String,
        castText: String,
        structured: List<CastMember>
    ): List<CastMember> {
        val out = LinkedHashMap<String, CastMember>()
        for (m in structured) {
            val clean = m.name.trim()
            if (clean.isNotBlank()) out.putIfAbsent(clean.lowercase(), m.copy(name = clean))
        }
        for (d in director.split(",", "/", "|")) {
            val clean = d.trim()
            if (clean.length >= 2 && !clean.equals("N/A", true)) {
                out.putIfAbsent(clean.lowercase(), CastMember(name = clean, role = "Director"))
            }
        }
        for (c in castText.split(",", "|")) {
            val clean = c.trim()
            if (clean.length >= 2 && !clean.equals("N/A", true)) {
                out.putIfAbsent(clean.lowercase(), CastMember(name = clean, role = "Actor"))
            }
        }
        return out.values.toList()
    }

    private fun extractStructuredCast(elem: JsonElement?, defaultRole: String, out: MutableList<CastMember>) {
        if (elem == null || !elem.isJsonArray) return
        for (item in elem.asJsonArray) {
            val obj = item.takeIf { it.isJsonObject }?.asJsonObject ?: continue
            val name = obj.str("name", "original_name").trim()
            if (name.isBlank()) continue
            val role = obj.str("character", "job").ifBlank { defaultRole }
            val rawProfile = obj.str("profile_path", "photo", "image")
            val photoUrl = when {
                rawProfile.startsWith("http", true) -> rawProfile
                rawProfile.startsWith("/") -> "https://image.tmdb.org/t/p/w185$rawProfile"
                else -> ""
            }
            out.add(CastMember(name = name, role = role, photoUrl = photoUrl))
        }
    }

    private fun extractBackdrop(info: JsonObject): String {
        val bp = info.get("backdrop_path")
        if (bp != null) {
            if (bp.isJsonArray) {
                for (el in bp.asJsonArray) {
                    val s = el.takeIf { it.isJsonPrimitive }?.asString?.trim().orEmpty()
                    if (s.startsWith("http", true)) return s
                    if (s.startsWith("/")) return "https://image.tmdb.org/t/p/w1280$s"
                }
            } else if (bp.isJsonPrimitive) {
                val s = bp.asString.trim()
                if (s.startsWith("http", true)) return s
                if (s.startsWith("/")) return "https://image.tmdb.org/t/p/w1280$s"
            }
        }
        return info.str("backdrop", "cover_big", "movie_image", "cover")
    }

    private fun formatDurationText(rawDur: String, rawSecs: String): String {
        val clean = rawDur.trim()
        if (clean.contains(":")) return clean
        val minsNum = clean.toIntOrNull()
        val secs = rawSecs.toLongOrNull() ?: minsNum?.toLong()?.times(60L) ?: return clean
        if (secs <= 0L) return clean
        val h = secs / 3600L
        val m = (secs % 3600L) / 60L
        val s = secs % 60L
        return String.format("%02d:%02d:%02d", h, m, s)
    }

    private fun JsonObject.str(vararg keys: String): String {
        for (k in keys) {
            val el = get(k) ?: continue
            if (el.isJsonPrimitive) {
                val v = el.asString.trim()
                if (v.isNotEmpty() && !v.equals("null", true)) return v
            }
        }
        return ""
    }

    private fun parseEpisodeArray(arr: com.google.gson.JsonArray, seasonNum: Int, xt: ExtractedXtream): List<SeriesEpisode> {
        val eps = ArrayList<SeriesEpisode>()
        for (item in arr) {
            val obj = item.takeIf { it.isJsonObject }?.asJsonObject ?: continue
            val id = obj.str("id").ifBlank { continue }
            val epNum = obj.str("episode_num").toIntOrNull() ?: (eps.size + 1)
            val ext = obj.str("container_extension").ifBlank { "mp4" }
            val title = obj.str("title").ifBlank { "Episode $epNum" }
            val infoObj = obj.get("info")?.takeIf { it.isJsonObject }?.asJsonObject
            val duration = infoObj?.str("duration").orEmpty()
            val streamUrl = "${xt.serverUrl}/series/${xt.username}/${xt.password}/$id.$ext"
            eps.add(SeriesEpisode(id = id, seasonNum = seasonNum, episodeNum = epNum, title = title, streamUrl = streamUrl, containerExt = ext, duration = duration))
        }
        return eps
    }

    suspend fun fetchShortEpg(playlist: SavedPlaylist, streamId: String, settings: AppSettings): List<EpgProgram> {
        val xt = resolveXtream(playlist) ?: return emptyList()
        if (streamId.isBlank()) return emptyList()
        val u = URLEncoder.encode(xt.username, "UTF-8")
        val p = URLEncoder.encode(xt.password, "UTF-8")
        val sid = URLEncoder.encode(streamId, "UTF-8")
        val tableUrl = "${xt.serverUrl}/player_api.php?username=$u&password=$p&action=get_simple_data_table&stream_id=$sid"
        val shortUrl = "${xt.serverUrl}/player_api.php?username=$u&password=$p&action=get_short_epg&stream_id=$sid&limit=24"

        val fromTable = parseEpgEndpoint(tableUrl, playlist.serverTimezone, settings)
        if (fromTable.isNotEmpty()) return fromTable
        return parseEpgEndpoint(shortUrl, playlist.serverTimezone, settings)
    }

    private suspend fun parseEpgEndpoint(
        url: String,
        serverTzName: String,
        settings: AppSettings
    ): List<EpgProgram> {
        return try {
            val (code, body) = fetchString(url, settings, 2 * 1024 * 1024)
            if (code !in 200..299 || !body.trimStart().startsWith("{")) return emptyList()
            val root = JsonParser.parseString(body).takeIf { it.isJsonObject }?.asJsonObject ?: return emptyList()
            val arr = root.get("epg_listings")?.takeIf { it.isJsonArray }?.asJsonArray ?: return emptyList()
            val tz = safeTimeZone(serverTzName)
            val out = ArrayList<EpgProgram>(arr.size())
            for (el in arr) {
                val obj = el.takeIf { it.isJsonObject }?.asJsonObject ?: continue
                val title = decodeMaybeBase64(obj.str("title"))
                if (title.isBlank()) continue
                val desc = decodeMaybeBase64(obj.str("description"))
                val start = obj.str("start")
                val stop = obj.str("end", "stop")

                val rawStartTs = obj.str("start_timestamp").toLongOrNull() ?: 0L
                val rawStopTs = obj.str("stop_timestamp").toLongOrNull() ?: 0L
                val startEpoch = normalizeEpochSec(rawStartTs).takeIf { it > 0L } ?: parseServerDateToEpochSec(start, tz)
                val stopEpoch = normalizeEpochSec(rawStopTs).takeIf { it > 0L } ?: parseServerDateToEpochSec(stop, tz)

                val archiveRaw = obj.str("has_archive")
                val hasArchive = archiveRaw == "1" || archiveRaw.equals("true", true)

                out.add(
                    EpgProgram(
                        title = title,
                        start = start,
                        end = stop,
                        description = desc,
                        startEpoch = startEpoch,
                        stopEpoch = stopEpoch,
                        hasArchive = hasArchive
                    )
                )
            }
            out.distinctBy { "${it.startEpoch}_${it.stopEpoch}_${it.title}" }.sortedBy { it.startEpoch }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun buildCatchupUrls(
        playlist: SavedPlaylist,
        channel: LiveChannel,
        program: EpgProgram,
        settings: AppSettings
    ): Pair<String, String> {
        val xt = resolveXtream(playlist) ?: return "" to ""
        val sid = channel.id
        if (sid.isBlank() || program.startEpoch <= 0L) return "" to ""
        val durMins = ((program.stopEpoch - program.startEpoch) / 60L).coerceIn(1L, 720L)
        val fmt = SimpleDateFormat("yyyy-MM-dd:HH-mm", Locale.US).apply {
            timeZone = safeTimeZone(playlist.serverTimezone)
        }
        val startParam = fmt.format(Date(program.startEpoch * 1000L))
        val ext = if (settings.xtreamLiveFormat == "m3u8") "m3u8" else "ts"
        val uEnc = URLEncoder.encode(xt.username, "UTF-8")
        val pEnc = URLEncoder.encode(xt.password, "UTF-8")
        val primary = "${xt.serverUrl}/timeshift/$uEnc/$pEnc/$durMins/$startParam/$sid.$ext"
        val fallback = "${xt.serverUrl}/streaming/timeshift.php?username=$uEnc&password=$pEnc&stream=$sid&start=$startParam&duration=$durMins"
        return primary to fallback
    }

    @Suppress("UNNECESSARY_SAFE_CALL", "USELESS_ELVIS")
    private fun safeTimeZone(tzId: String?): TimeZone {
        val clean = tzId?.trim().orEmpty()
        if (clean.isEmpty()) return TimeZone.getTimeZone("UTC")
        return TimeZone.getTimeZone(clean)
    }

    private fun normalizeEpochSec(ts: Long): Long {
        if (ts <= 0L) return 0L
        return if (ts > 10_000_000_000L) ts / 1000L else ts
    }

    private fun parseServerDateToEpochSec(raw: String, serverTz: TimeZone): Long {
        val clean = raw.trim()
        if (clean.length < 16) return 0L
        return try {
            val fmt = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).apply {
                timeZone = serverTz
            }
            (fmt.parse(clean.take(19))?.time ?: 0L) / 1000L
        } catch (_: Exception) {
            0L
        }
    }

    private fun decodeMaybeBase64(raw: String): String {
        if (raw.isBlank()) return ""
        return try {
            val looksB64 = raw.length >= 4 && raw.length % 4 == 0 && raw.matches(Regex("^[A-Za-z0-9+/=\\r\\n]+$"))
            if (!looksB64) return raw
            val decoded = String(Base64.decode(raw, Base64.DEFAULT), Charsets.UTF_8).trim()
            if (decoded.isNotBlank() && decoded.none { it.code < 9 }) decoded else raw
        } catch (_: Exception) {
            raw
        }
    }

    private suspend fun <T> executeStreamingJsonList(
        url: String,
        settings: AppSettings,
        mapper: (fields: Map<String, String>, index: Int) -> T?
    ): List<T> = withContext(Dispatchers.IO) {
        val out = ArrayList<T>()
        for (attempt in 0 until 2) {
            if (attempt > 0) delay(550L)
            try {
                val req = buildRequest(url, settings)
                clientFor(settings).newCall(req).execute().use { resp ->
                    if (resp.code == 429 || resp.code in 502..504) {
                        return@use // trigger retry on rate-limit / transient 5xx
                    }
                    if (resp.code !in 200..299) return@withContext emptyList()
                    val charStream = resp.body?.charStream() ?: return@withContext emptyList()
                    parseStreamedRecords(charStream, out, mapper)
                    return@withContext out
                }
            } catch (_: Exception) {
                if (out.isNotEmpty()) return@withContext out // return partial records if huge stream cut short
            }
        }
        out
    }

    private fun <T> parseStreamedRecords(
        charReader: Reader,
        out: MutableList<T>,
        mapper: (Map<String, String>, Int) -> T?
    ) {
        val jr = JsonReader(charReader)
        jr.strictness = Strictness.LENIENT
        val peek = jr.peek()
        var idx = 0
        val fields = HashMap<String, String>(16)

        fun readScalarObjectIntoFields(): Boolean {
            if (jr.peek() != JsonToken.BEGIN_OBJECT) {
                jr.skipValue()
                return false
            }
            fields.clear()
            jr.beginObject()
            while (jr.hasNext()) {
                val k = jr.nextName()
                when (jr.peek()) {
                    JsonToken.STRING -> fields[k] = jr.nextString()
                    JsonToken.NUMBER -> fields[k] = jr.nextString()
                    JsonToken.BOOLEAN -> fields[k] = jr.nextBoolean().toString()
                    JsonToken.NULL -> jr.nextNull()
                    else -> jr.skipValue()
                }
            }
            jr.endObject()
            return true
        }

        try {
            when (peek) {
                JsonToken.BEGIN_ARRAY -> {
                    jr.beginArray()
                    while (jr.hasNext()) {
                        if (readScalarObjectIntoFields()) {
                            idx++
                            mapper(fields, idx)?.let { out.add(it) }
                        }
                    }
                    jr.endArray()
                }
                JsonToken.BEGIN_OBJECT -> {
                    jr.beginObject()
                    while (jr.hasNext()) {
                        jr.nextName()
                        when (jr.peek()) {
                            JsonToken.BEGIN_OBJECT -> {
                                if (readScalarObjectIntoFields()) {
                                    idx++
                                    mapper(fields, idx)?.let { out.add(it) }
                                }
                            }
                            JsonToken.BEGIN_ARRAY -> {
                                jr.beginArray()
                                while (jr.hasNext()) {
                                    if (readScalarObjectIntoFields()) {
                                        idx++
                                        mapper(fields, idx)?.let { out.add(it) }
                                    }
                                }
                                jr.endArray()
                            }
                            else -> jr.skipValue()
                        }
                    }
                    jr.endObject()
                }
                else -> Unit
            }
        } catch (_: Exception) {
            // Preserve all already-parsed records if server terminates mid-stream
        }
    }

    private suspend fun streamCategories(url: String, settings: AppSettings): List<MediaCategory> =
        executeStreamingJsonList(url, settings) { f, _ ->
            val id = f["category_id"]?.trim().orEmpty()
            val name = f["category_name"]?.trim().orEmpty()
            if (id.isNotBlank() && name.isNotBlank()) MediaCategory(id = id, name = name) else null
        }

    private suspend fun streamLiveChannels(
        url: String,
        settings: AppSettings,
        xt: ExtractedXtream,
        liveExt: String,
        catMap: Map<String, String>
    ): List<LiveChannel> = executeStreamingJsonList(url, settings) { f, fallbackNum ->
        val streamId = (f["stream_id"] ?: f["id"])?.trim().orEmpty().ifBlank { return@executeStreamingJsonList null }
        val name = (f["name"] ?: f["title"])?.trim().orEmpty().ifBlank { "Channel $streamId" }
        val num = f["num"]?.trim()?.toIntOrNull() ?: fallbackNum
        val catId = f["category_id"]?.trim().orEmpty().ifBlank { "uncategorized" }
        val logo = f["stream_icon"]?.trim().orEmpty()
        val epgId = f["epg_channel_id"]?.trim().orEmpty()
        val tvArchiveRaw = f["tv_archive"]?.trim().orEmpty()
        val tvArchive = tvArchiveRaw == "1" || tvArchiveRaw.equals("true", true)
        val tvArchiveDur = f["tv_archive_duration"]?.trim()?.toIntOrNull() ?: 0
        val directSource = f["direct_source"]?.trim().orEmpty()
        val streamUrl = if (directSource.startsWith("http", true)) {
            directSource
        } else if (liveExt == "m3u8") {
            "${xt.serverUrl}/live/${xt.username}/${xt.password}/$streamId.m3u8"
        } else {
            "${xt.serverUrl}/live/${xt.username}/${xt.password}/$streamId.ts"
        }
        LiveChannel(
            id = streamId,
            num = num,
            name = name,
            streamUrl = streamUrl,
            logoUrl = logo,
            categoryId = catId,
            categoryName = catMap[catId] ?: "General",
            epgId = epgId,
            streamIdInt = streamId.toIntOrNull(),
            tvArchive = tvArchive,
            tvArchiveDurationDays = tvArchiveDur
        )
    }

    private suspend fun streamVodMovies(
        url: String,
        settings: AppSettings,
        xt: ExtractedXtream,
        catMap: Map<String, String>
    ): List<VodMovie> = executeStreamingJsonList(url, settings) { f, fallbackNum ->
        val streamId = (f["stream_id"] ?: f["id"] ?: f["movie_id"])?.trim().orEmpty().ifBlank { return@executeStreamingJsonList null }
        val name = (f["name"] ?: f["title"])?.trim().orEmpty().ifBlank { "Movie $streamId" }
        val num = f["num"]?.trim()?.toIntOrNull() ?: fallbackNum
        val ext = f["container_extension"]?.trim().orEmpty().ifBlank { "mp4" }
        val catId = f["category_id"]?.trim().orEmpty().ifBlank { "uncategorized" }
        val poster = (f["stream_icon"] ?: f["cover"] ?: f["movie_image"])?.trim().orEmpty()
        val rating = f["rating"]?.trim().orEmpty().takeIf { it != "0" } ?: ""
        val directSource = f["direct_source"]?.trim().orEmpty()
        val streamUrl = if (directSource.startsWith("http", true)) {
            directSource
        } else {
            "${xt.serverUrl}/movie/${xt.username}/${xt.password}/$streamId.$ext"
        }
        VodMovie(
            id = streamId,
            num = num,
            name = name,
            streamUrl = streamUrl,
            posterUrl = poster,
            categoryId = catId,
            categoryName = catMap[catId] ?: "Movies",
            containerExt = ext,
            rating = rating,
            plot = (f["plot"] ?: f["description"])?.trim().orEmpty(),
            addedTimestamp = parseAddedTimestamp(f["added"]),
            duration = f["duration"]?.trim().orEmpty(),
            genre = f["genre"]?.trim().orEmpty(),
            cast = (f["cast"] ?: f["actors"])?.trim().orEmpty(),
            director = f["director"]?.trim().orEmpty(),
            releaseDate = (f["releaseDate"] ?: f["releasedate"])?.trim().orEmpty(),
            backdropUrl = f["backdrop_path"]?.trim().orEmpty()
        )
    }

    private suspend fun streamSeriesItems(
        url: String,
        settings: AppSettings,
        catMap: Map<String, String>
    ): List<SeriesItem> = executeStreamingJsonList(url, settings) { f, fallbackNum ->
        val seriesId = (f["series_id"] ?: f["id"])?.trim().orEmpty().ifBlank { return@executeStreamingJsonList null }
        val name = (f["name"] ?: f["title"])?.trim().orEmpty().ifBlank { "Series $seriesId" }
        val num = f["num"]?.trim()?.toIntOrNull() ?: fallbackNum
        val catId = f["category_id"]?.trim().orEmpty().ifBlank { "uncategorized" }
        SeriesItem(
            id = seriesId,
            num = num,
            name = name,
            coverUrl = (f["cover"] ?: f["stream_icon"])?.trim().orEmpty(),
            categoryId = catId,
            categoryName = catMap[catId] ?: "Series",
            rating = f["rating"]?.trim().orEmpty().takeIf { it != "0" } ?: "",
            plot = f["plot"]?.trim().orEmpty(),
            genre = f["genre"]?.trim().orEmpty(),
            cast = (f["cast"] ?: f["actors"])?.trim().orEmpty(),
            releaseDate = (f["releaseDate"] ?: f["releasedate"])?.trim().orEmpty(),
            addedTimestamp = parseAddedTimestamp(f["last_modified"] ?: f["added"] ?: f["releaseDate"]),
            director = f["director"]?.trim().orEmpty(),
            backdropUrl = f["backdrop_path"]?.trim().orEmpty(),
            episodeRunTime = f["episode_run_time"]?.trim().orEmpty()
        )
    }

    private fun parseAddedTimestamp(raw: String?): Long {
        val clean = raw?.trim().orEmpty()
        if (clean.isBlank()) return 0L
        val num = clean.toLongOrNull()
        if (num != null && num > 0L) {
            return if (num > 10_000_000_000L) num / 1000L else num
        }
        val normalized = clean.replace('T', ' ').take(19)
        if (normalized.length >= 19) {
            try {
                SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).parse(normalized)?.let {
                    return it.time / 1000L
                }
            } catch (_: Exception) {
            }
        }
        return try {
            val datePrefix = clean.take(10)
            SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(datePrefix)?.time?.div(1000L) ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    private fun resolveXtream(playlist: SavedPlaylist): ExtractedXtream? {
        return if (playlist.type == PlaylistType.XTREAM && playlist.serverUrl.isNotBlank()) {
            ExtractedXtream(playlist.serverUrl.trim().trimEnd('/'), playlist.username.trim(), playlist.password.trim())
        } else {
            M3uParser.extractXtreamFromUrl(playlist.m3uUrl)
        }
    }

    private fun attachCounts(cats: List<MediaCategory>, counts: Map<String, Int>): List<MediaCategory> {
        val map = LinkedHashMap<String, MediaCategory>()
        for (c in cats) {
            map[c.id] = c.copy(count = counts[c.id] ?: 0)
        }
        for ((catId, cnt) in counts) {
            if (!map.containsKey(catId)) {
                map[catId] = MediaCategory(catId, if (catId == "uncategorized") "Other" else catId, cnt)
            }
        }
        return map.values.toList()
    }
}
