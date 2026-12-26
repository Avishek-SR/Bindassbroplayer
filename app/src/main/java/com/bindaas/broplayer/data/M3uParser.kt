package com.bindaas.broplayer.data

import android.net.Uri
import java.net.URLDecoder
import java.util.LinkedHashMap

data class ExtractedXtream(
    val serverUrl: String,
    val username: String,
    val password: String
)

object M3uParser {

    fun extractXtreamFromUrl(rawUrl: String): ExtractedXtream? {
        val cleaned = rawUrl.trim()
        if (!cleaned.startsWith("http://", ignoreCase = true) && !cleaned.startsWith("https://", ignoreCase = true)) {
            return null
        }
        val uri = try {
            Uri.parse(cleaned)
        } catch (_: Exception) {
            return null
        }
        val scheme = uri.scheme?.lowercase() ?: return null
        val authority = uri.encodedAuthority ?: return null

        val userParam = queryParamIgnoreCase(uri, "username") ?: queryParamIgnoreCase(uri, "user")
        val passParam = queryParamIgnoreCase(uri, "password") ?: queryParamIgnoreCase(uri, "pass")
        if (!userParam.isNullOrBlank() && passParam != null) {
            val rawPath = uri.path ?: ""
            val basePath = rawPath
                .replace(Regex("/+(?:get|playlist|m3u|player_api|panel_api|xmltv)\\.php$", RegexOption.IGNORE_CASE), "")
                .replace(Regex("/+play/list$", RegexOption.IGNORE_CASE), "")
                .trimEnd('/')
            return ExtractedXtream(
                serverUrl = "$scheme://$authority$basePath",
                username = decodeSafe(userParam),
                password = decodeSafe(passParam)
            )
        }

        val path = uri.path ?: ""
        val pathRegex = Regex("^/(?:(?:live|movie|series)/)?([^/]+)/([^/]+)/([^/]+?)(?:\\.(?:m3u8|m3u|ts|mp4|mkv))?$", RegexOption.IGNORE_CASE)
        val match = pathRegex.matchEntire(path)
        if (match != null && (path.startsWith("/live/", true) || path.startsWith("/movie/", true) || path.startsWith("/series/", true))) {
            return ExtractedXtream(
                serverUrl = "$scheme://$authority",
                username = decodeSafe(match.groupValues[1]),
                password = decodeSafe(match.groupValues[2])
            )
        }
        return null
    }

    private fun queryParamIgnoreCase(uri: Uri, targetKey: String): String? {
        val q = uri.encodedQuery ?: return null
        for (pair in q.split('&')) {
            val eq = pair.indexOf('=')
            if (eq <= 0) continue
            val k = pair.substring(0, eq).lowercase()
            if (k == targetKey) {
                return pair.substring(eq + 1)
            }
        }
        return null
    }

    private fun decodeSafe(value: String): String {
        if (!value.contains('%')) return value
        return try {
            URLDecoder.decode(value, "UTF-8")
        } catch (_: Exception) {
            value
        }
    }

    fun extractUrlsFromMessyText(rawText: String): List<String> {
        val seen = LinkedHashSet<String>()
        val urlRegex = Regex("(?:https?://)?(?:[a-zA-Z0-9-]+\\.)+[a-zA-Z0-9-]{2,}(?::\\d{1,5})?/[^\\s\"'<>|\\]\\)\\\\]+", RegexOption.IGNORE_CASE)
        val directSchemeRegex = Regex("https?://[^\\s\"'<>|]+", RegexOption.IGNORE_CASE)

        for (rawLine in rawText.lines()) {
            var line = rawLine.replace(Regex("[\\u200B-\\u200F\\u202A-\\u202E\\uFEFF]"), "").trim()
            if (line.isBlank() || line.startsWith("#")) continue
            line = line.replace("&amp;", "&", ignoreCase = true)

            val schemeMatches = directSchemeRegex.findAll(line).toList()
            if (schemeMatches.isNotEmpty()) {
                for (m in schemeMatches) {
                    val u = cleanCandidateUrl(m.value)
                    if (isPlausibleStreamOrPlaylistUrl(u)) seen.add(u)
                }
            } else {
                val hostMatches = urlRegex.findAll(line).toList()
                for (m in hostMatches) {
                    var u = cleanCandidateUrl(m.value)
                    if (!u.startsWith("http://", true) && !u.startsWith("https://", true)) {
                        u = "http://$u"
                    }
                    if (isPlausibleStreamOrPlaylistUrl(u)) seen.add(u)
                }
            }
        }
        return seen.toList()
    }

    private fun cleanCandidateUrl(raw: String): String {
        return raw.trim().trimEnd(',', ';', '"', '\'', ')', ']')
    }

    private fun isPlausibleStreamOrPlaylistUrl(url: String): Boolean {
        val low = url.lowercase()
        return low.contains("get.php") ||
            low.contains("player_api.php") ||
            low.contains("panel_api.php") ||
            low.contains("playlist") ||
            low.contains(".m3u") ||
            low.contains("type=m3u") ||
            low.contains("/live/")
    }

    fun parseM3uContent(rawText: String): LoadedPlaylistContent {
        val liveList = ArrayList<LiveChannel>()
        val vodList = ArrayList<VodMovie>()
        val seriesList = ArrayList<SeriesItem>()

        val liveCatCounts = LinkedHashMap<String, Int>()
        val vodCatCounts = LinkedHashMap<String, Int>()
        val seriesCatCounts = LinkedHashMap<String, Int>()

        var pendingName = ""
        var pendingLogo = ""
        var pendingGroup = "Uncategorized"
        var pendingEpg = ""
        var pendingHasExtinf = false
        var liveIndex = 1
        var vodIndex = 1
        var seriesIndex = 1

        val seriesNamePattern = Regex("S\\d{1,2}\\s*E\\d{1,3}", RegexOption.IGNORE_CASE)

        for (rawLine in rawText.lineSequence()) {
            val line = rawLine.trim()
            if (line.isBlank()) continue

            if (line.startsWith("#EXTINF:", ignoreCase = true)) {
                pendingHasExtinf = true
                pendingLogo = extractAttr(line, "tvg-logo")
                pendingGroup = extractAttr(line, "group-title").ifBlank { "Uncategorized" }
                pendingEpg = extractAttr(line, "tvg-id")
                val tvgName = extractAttr(line, "tvg-name")
                val commaIdx = line.lastIndexOf(',')
                val displayName = if (commaIdx >= 0 && commaIdx + 1 < line.length) {
                    line.substring(commaIdx + 1).trim()
                } else ""
                pendingName = displayName.ifBlank { tvgName }.ifBlank { "Channel ${liveIndex}" }
                continue
            }

            if (line.startsWith("#EXTGRP:", ignoreCase = true)) {
                val grp = line.substringAfter(':').trim()
                if (grp.isNotBlank()) pendingGroup = grp
                continue
            }

            if (line.startsWith("#")) continue

            if (line.startsWith("http://", true) || line.startsWith("https://", true) || line.startsWith("rtsp://", true) || line.startsWith("rtmp://", true)) {
                val title = if (pendingHasExtinf && pendingName.isNotBlank()) pendingName else "Stream ${liveIndex}"
                val group = pendingGroup.ifBlank { "Uncategorized" }
                val catId = group.lowercase()
                val lowUrl = line.lowercase()
                val cleanLowUrl = lowUrl.substringBefore('?')

                val isSeries = lowUrl.contains("/series/") ||
                    seriesNamePattern.containsMatchIn(title) ||
                    group.contains("series", ignoreCase = true)
                val isMovie = !isSeries && (
                    lowUrl.contains("/movie/") ||
                        lowUrl.contains("/vod/") ||
                        cleanLowUrl.endsWith(".mp4") ||
                        cleanLowUrl.endsWith(".mkv") ||
                        cleanLowUrl.endsWith(".avi") ||
                        cleanLowUrl.endsWith(".mov") ||
                        cleanLowUrl.endsWith(".m4v") ||
                        group.contains("vod", ignoreCase = true) ||
                        group.contains("movie", ignoreCase = true) ||
                        group.contains("film", ignoreCase = true) ||
                        group.contains("cinema", ignoreCase = true)
                    )

                when {
                    isSeries -> {
                        seriesList.add(
                            SeriesItem(
                                id = "m3u_series_${seriesIndex}",
                                num = seriesIndex,
                                name = title,
                                coverUrl = pendingLogo,
                                categoryId = catId,
                                categoryName = group,
                                plot = line
                            )
                        )
                        seriesCatCounts[group] = (seriesCatCounts[group] ?: 0) + 1
                        seriesIndex++
                    }
                    isMovie -> {
                        val ext = lowUrl.substringAfterLast('.', "mp4").substringBefore('?').take(6)
                        vodList.add(
                            VodMovie(
                                id = "m3u_vod_${vodIndex}",
                                num = vodIndex,
                                name = title,
                                streamUrl = line,
                                posterUrl = pendingLogo,
                                categoryId = catId,
                                categoryName = group,
                                containerExt = ext.ifBlank { "mp4" }
                            )
                        )
                        vodCatCounts[group] = (vodCatCounts[group] ?: 0) + 1
                        vodIndex++
                    }
                    else -> {
                        liveList.add(
                            LiveChannel(
                                id = "m3u_live_${liveIndex}",
                                num = liveIndex,
                                name = title,
                                streamUrl = line,
                                logoUrl = pendingLogo,
                                categoryId = catId,
                                categoryName = group,
                                epgId = pendingEpg
                            )
                        )
                        liveCatCounts[group] = (liveCatCounts[group] ?: 0) + 1
                        liveIndex++
                    }
                }

                pendingName = ""
                pendingLogo = ""
                pendingGroup = "Uncategorized"
                pendingEpg = ""
                pendingHasExtinf = false
            }
        }

        return LoadedPlaylistContent(
            liveCategories = liveCatCounts.map { (name, count) -> MediaCategory(name.lowercase(), name, count) },
            liveChannels = liveList,
            vodCategories = vodCatCounts.map { (name, count) -> MediaCategory(name.lowercase(), name, count) },
            vodMovies = vodList,
            seriesCategories = seriesCatCounts.map { (name, count) -> MediaCategory(name.lowercase(), name, count) },
            seriesItems = seriesList,
            isXtreamBacked = false
        )
    }

    private fun extractAttr(extinfLine: String, attr: String): String {
        val regex = Regex("""$attr\s*=\s*"([^"]*)"""", RegexOption.IGNORE_CASE)
        return regex.find(extinfLine)?.groupValues?.getOrNull(1)?.trim() ?: ""
    }
}
