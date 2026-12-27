package com.bindaas.broplayer.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Sort
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.Tv
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import com.bindaas.broplayer.data.CastMember
import com.bindaas.broplayer.data.DownloadTaskInfo
import com.bindaas.broplayer.data.FavoriteEntry
import com.bindaas.broplayer.data.IstTimeHelper
import com.bindaas.broplayer.data.MediaSection
import com.bindaas.broplayer.data.SeriesEpisode
import com.bindaas.broplayer.data.SeriesItem
import com.bindaas.broplayer.data.VodMovie

private val EpisodeCodeRegex = Regex("^e0*(\\d+)$")

private fun matchesEpisodeQuery(ep: SeriesEpisode, query: String): Boolean {
    val q = query.trim().lowercase()
    if (q.isEmpty()) return true
    val epPad = "e" + ep.episodeNum.toString().padStart(2, '0')
    val epRaw = "e${ep.episodeNum}"
    val sePad = "s" + ep.seasonNum.toString().padStart(2, '0') + epPad
    val seRaw = "s${ep.seasonNum}e${ep.episodeNum}"
    val m = EpisodeCodeRegex.matchEntire(q)
    if (m != null) {
        val targetNum = m.groupValues[1].toIntOrNull()
        if (targetNum != null) {
            if (q.length >= 3 && q.startsWith("e0")) {
                return ep.episodeNum == targetNum
            }
            return ep.episodeNum == targetNum || epPad.contains(q) || epRaw.contains(q)
        }
    }
    return epPad.contains(q) ||
        epRaw.contains(q) ||
        sePad.contains(q) ||
        seRaw.contains(q) ||
        ep.episodeNum.toString().contains(q) ||
        ep.title.lowercase().contains(q)
}

private val YearRegex = Regex("""(19\d{2}|20\d{2})""")

private fun extractDisplayYear(releaseDate: String, title: String): String {
    YearRegex.find(releaseDate)?.value?.let { return it }
    YearRegex.find(title)?.value?.let { return it }
    return ""
}

private fun parseFallbackPeople(castText: String, directorText: String): List<CastMember> {
    val out = ArrayList<CastMember>()
    val seen = HashSet<String>()
    directorText.split(',', ';', '|').map { it.trim() }.filter { it.length > 1 }.take(3).forEach { name ->
        if (seen.add(name.lowercase())) out.add(CastMember(name = name, role = "Director"))
    }
    castText.split(',', ';', '|').map { it.trim() }.filter { it.length > 1 }.take(15).forEach { name ->
        if (seen.add(name.lowercase())) out.add(CastMember(name = name, role = "Cast"))
    }
    return out
}

@Composable
fun VodHeroDetailOverlay(
    movie: VodMovie,
    state: BindaasUiState,
    controller: PlayerController
) {
    val rich = state.selectedVodRichDetail?.takeIf { it.movieId == movie.id }
    val backdropUrl = rich?.backdropUrl?.ifBlank { movie.backdropUrl }?.ifBlank { movie.posterUrl }
        ?: movie.backdropUrl.ifBlank { movie.posterUrl }
    val posterUrl = movie.posterUrl
    val plotText = rich?.plot?.ifBlank { movie.plot } ?: movie.plot
    val genreText = rich?.genre?.ifBlank { movie.genre }?.ifBlank { movie.categoryName }
        ?: movie.genre.ifBlank { movie.categoryName }
    val ratingText = rich?.rating?.ifBlank { movie.rating } ?: movie.rating
    val durationText = rich?.duration?.ifBlank { movie.duration } ?: movie.duration
    val releaseDate = rich?.releaseDate?.ifBlank { movie.releaseDate } ?: movie.releaseDate
    val directorText = rich?.director?.ifBlank { movie.director } ?: movie.director
    val castText = rich?.castText?.ifBlank { movie.cast } ?: movie.cast
    val addedEpoch = rich?.addedTimestamp?.takeIf { it > 0L } ?: movie.addedTimestamp
    val dateAddedStr = IstTimeHelper.formatDateAdded(addedEpoch)
    val yearStr = extractDisplayYear(releaseDate, movie.name)
    val castMembers = remember(rich, castText, directorText) {
        val loaded = rich?.castMembers.orEmpty()
        if (loaded.isNotEmpty()) loaded else parseFallbackPeople(castText, directorText)
    }

    val isFav = state.favorites.any { it.key == "movie_${movie.id}" }
    val movieDl = state.downloads["movie_${movie.id}"]
    val resumeMs = state.resumeHistory.firstOrNull { it.key == "movie_${movie.id}" }?.positionMs ?: 0L
    val primaryFocus = remember(movie.id) { FocusRequester() }
    LaunchedEffect(movie.id) {
        kotlinx.coroutines.delay(50L)
        runCatching { primaryFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianBg)
            .focusGroup()
    ) {
        if (posterUrl.isNotBlank() || backdropUrl.isNotBlank()) {
            AsyncImage(
                model = posterUrl.ifBlank { backdropUrl },
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .alpha(0.10f)
            )
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0x5508060B), Color(0xEE0B0810), Color(0xFA060408))
                    )
                )
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 28.dp)
        ) {
            CinemaHeroHeader(
                backdropUrl = backdropUrl,
                posterUrl = posterUrl,
                title = movie.name,
                yearText = yearStr,
                genreText = genreText,
                ratingText = ratingText,
                durationText = durationText,
                dateAddedText = dateAddedStr,
                directorText = directorText,
                isLoadingRich = rich?.isLoading == true,
                isFav = isFav,
                primaryLabel = if (movieDl?.isCompleted == true) "Play Offline" else "Watch Now",
                resumeMinutes = if (resumeMs > 10_000L) (resumeMs / 60_000L).toInt().coerceAtLeast(1) else 0,
                dlTask = movieDl,
                primaryFocusRequester = primaryFocus,
                onBack = { controller.dismissDetails() },
                onWatchNow = { controller.playMovie(movie, 0L) },
                onResume = { controller.playMovie(movie, resumeMs) },
                onToggleFav = {
                    controller.toggleFavorite(
                        FavoriteEntry(
                            key = "movie_${movie.id}",
                            section = MediaSection.MOVIES,
                            title = movie.name,
                            streamUrl = movie.streamUrl,
                            posterUrl = movie.posterUrl,
                            itemId = movie.id
                        )
                    )
                },
                onDownload = {
                    when {
                        movieDl?.isCompleted == true && movieDl.localUri.isNotBlank() ->
                            controller.playOfflineDownload(movieDl)
                        movieDl?.isActive == true ->
                            controller.setShowDownloads(true)
                        else ->
                            controller.downloadMovie(movie)
                    }
                },
                onDirectorClick = { dirName -> controller.openPersonContent(dirName) }
            )

            if (plotText.isNotBlank()) {
                Spacer(Modifier.height(10.dp))
                Text(
                    text = plotText,
                    color = GoldPalette.TextGoldLight.copy(alpha = 0.92f),
                    fontSize = 14.sp,
                    lineHeight = 20.sp,
                    modifier = Modifier.padding(horizontal = 28.dp)
                )
            }

            if (castMembers.isNotEmpty() || rich?.isLoading == true) {
                Spacer(Modifier.height(18.dp))
                CastCrewGallerySection(
                    castMembers = castMembers,
                    isLoading = rich?.isLoading == true,
                    onPersonClick = { person -> controller.openPersonContent(person.name) }
                )
            }
        }
    }
}

@Composable
fun SeriesHeroDetailOverlay(
    series: SeriesItem,
    state: BindaasUiState,
    controller: PlayerController
) {
    val rich = state.selectedSeriesRichDetail?.takeIf { it.seriesId == series.id }
    val backdropUrl = rich?.backdropUrl?.ifBlank { series.backdropUrl }?.ifBlank { series.coverUrl }
        ?: series.backdropUrl.ifBlank { series.coverUrl }
    val posterUrl = series.coverUrl
    val plotText = rich?.plot?.ifBlank { series.plot } ?: series.plot
    val genreText = rich?.genre?.ifBlank { series.genre }?.ifBlank { series.categoryName }
        ?: series.genre.ifBlank { series.categoryName }
    val ratingText = rich?.rating?.ifBlank { series.rating } ?: series.rating
    val durationText = rich?.duration?.ifBlank { series.episodeRunTime } ?: series.episodeRunTime
    val releaseDate = rich?.releaseDate?.ifBlank { series.releaseDate } ?: series.releaseDate
    val directorText = rich?.director?.ifBlank { series.director } ?: series.director
    val castText = rich?.castText?.ifBlank { series.cast } ?: series.cast
    val addedEpoch = rich?.addedTimestamp?.takeIf { it > 0L } ?: series.addedTimestamp
    val dateAddedStr = IstTimeHelper.formatDateAdded(addedEpoch)
    val yearStr = extractDisplayYear(releaseDate, series.name)
    val castMembers = remember(rich, castText, directorText) {
        val loaded = rich?.castMembers.orEmpty()
        if (loaded.isNotEmpty()) loaded else parseFallbackPeople(castText, directorText)
    }

    val isFav = state.favorites.any { it.key == "series_${series.id}" }
    val seasons = state.selectedSeriesSeasons
    var activeSeasonIdx by remember(series.id, seasons) { mutableIntStateOf(0) }
    var episodeSearchQuery by remember(series.id) { mutableStateOf("") }
    var reverseEpisodeOrder by remember(series.id) { mutableStateOf(false) }
    val safeSeasonIdx = activeSeasonIdx.coerceIn(0, (seasons.size - 1).coerceAtLeast(0))
    val activeSeason = seasons.getOrNull(safeSeasonIdx)
    val currentEpisodes = activeSeason?.episodes.orEmpty()
    val displayedEpisodes = remember(seasons, activeSeason, episodeSearchQuery, reverseEpisodeOrder) {
        val baseList = if (episodeSearchQuery.isNotBlank()) {
            seasons.flatMap { it.episodes }.filter { matchesEpisodeQuery(it, episodeSearchQuery) }
        } else {
            currentEpisodes
        }
        if (reverseEpisodeOrder) baseList.reversed() else baseList
    }
    val firstEpisode = seasons.firstOrNull()?.episodes?.firstOrNull()
    val totalEpisodes = seasons.sumOf { it.episodes.size }
    val primaryFocus = remember(series.id) { FocusRequester() }
    LaunchedEffect(series.id) {
        kotlinx.coroutines.delay(50L)
        runCatching { primaryFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianBg)
            .focusGroup()
    ) {
        if (posterUrl.isNotBlank() || backdropUrl.isNotBlank()) {
            AsyncImage(
                model = posterUrl.ifBlank { backdropUrl },
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .alpha(0.10f)
            )
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0x5508060B), Color(0xEE0B0810), Color(0xFA060408))
                    )
                )
        )

        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item(key = "series_hero") {
                CinemaHeroHeader(
                    backdropUrl = backdropUrl,
                    posterUrl = posterUrl,
                    title = series.name,
                    yearText = yearStr,
                    genreText = genreText,
                    ratingText = ratingText,
                    durationText = durationText,
                    dateAddedText = dateAddedStr,
                    directorText = directorText,
                    isLoadingRich = state.isLoadingSeriesDetail,
                    isFav = isFav,
                    primaryLabel = if (firstEpisode != null) "Watch S${seasons.firstOrNull()?.seasonNum ?: 1} E${firstEpisode.episodeNum}" else "Episodes Below",
                    resumeMinutes = 0,
                    dlTask = null,
                    secondaryDownloadAllCount = totalEpisodes,
                    primaryFocusRequester = primaryFocus,
                    onBack = { controller.dismissDetails() },
                    onWatchNow = {
                        firstEpisode?.let { controller.playEpisode(series, it) }
                    },
                    onResume = {},
                    onToggleFav = {
                        controller.toggleFavorite(
                            FavoriteEntry(
                                key = "series_${series.id}",
                                section = MediaSection.SERIES,
                                title = series.name,
                                posterUrl = series.coverUrl,
                                itemId = series.id
                            )
                        )
                    },
                    onDownload = {
                        if (seasons.isNotEmpty()) {
                            controller.downloadAllSeriesEpisodes(series, seasons)
                        }
                    },
                    onDirectorClick = { dirName -> controller.openPersonContent(dirName) }
                )
            }

            if (plotText.isNotBlank()) {
                item(key = "series_plot") {
                    Text(
                        text = plotText,
                        color = GoldPalette.TextGoldLight.copy(alpha = 0.92f),
                        fontSize = 14.sp,
                        lineHeight = 20.sp,
                        modifier = Modifier.padding(horizontal = 28.dp)
                    )
                }
            }

            if (castMembers.isNotEmpty() || rich?.isLoading == true) {
                item(key = "series_cast") {
                    CastCrewGallerySection(
                        castMembers = castMembers,
                        isLoading = rich?.isLoading == true,
                        onPersonClick = { person -> controller.openPersonContent(person.name) }
                    )
                }
            }

            item(key = "series_seasons_bar") {
                Spacer(Modifier.height(4.dp))
                when {
                    state.isLoadingSeriesDetail -> {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 28.dp, vertical = 14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            CircularProgressIndicator(
                                color = GoldPalette.GoldBright,
                                strokeWidth = 2.dp,
                                modifier = Modifier.size(20.dp)
                            )
                            Text("Loading seasons & episodes...", color = GoldPalette.GoldBright, fontSize = 14.sp)
                        }
                    }
                    seasons.isEmpty() -> {
                        Text(
                            text = "No episodes returned for this series",
                            color = GoldPalette.TextMuted,
                            fontSize = 14.sp,
                            modifier = Modifier.padding(horizontal = 28.dp, vertical = 12.dp)
                        )
                    }
                    else -> {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 28.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                seasons.forEachIndexed { idx, sGroup ->
                                    val selected = idx == safeSeasonIdx
                                    GoldFocusableSurface(
                                        onClick = { activeSeasonIdx = idx },
                                        shape = RoundedCornerShape(8.dp),
                                        backgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                                    ) {
                                        Text(
                                            text = "Season ${sGroup.seasonNum} (${sGroup.episodes.size})",
                                            color = if (selected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                            fontWeight = FontWeight.Bold,
                                            fontSize = 13.sp,
                                            modifier = Modifier.padding(horizontal = 13.dp, vertical = 8.dp)
                                        )
                                    }
                                }
                            }
                            if (activeSeason != null && currentEpisodes.isNotEmpty() && seasons.size > 1) {
                                Spacer(Modifier.width(10.dp))
                                GoldFocusableSurface(
                                    onClick = {
                                        controller.downloadSeasonEpisodes(series, activeSeason.seasonNum, currentEpisodes)
                                    },
                                    shape = RoundedCornerShape(8.dp),
                                    backgroundBrush = GoldPalette.GoldHeroTileBrush
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        Icon(
                                            Icons.Rounded.Download,
                                            contentDescription = "Download Season",
                                            tint = GoldPalette.GoldBright,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Text(
                                            text = "Download S${activeSeason.seasonNum}",
                                            color = GoldPalette.GoldBright,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.SemiBold
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if (seasons.isNotEmpty() && !state.isLoadingSeriesDetail) {
                item(key = "series_episode_search_bar") {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 28.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            modifier = Modifier
                                .weight(1f)
                                .background(Color(0xFF151109), RoundedCornerShape(9.dp))
                                .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(9.dp))
                                .padding(horizontal = 12.dp, vertical = 9.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Search,
                                contentDescription = "Search Episodes",
                                tint = GoldPalette.GoldPrimary,
                                modifier = Modifier.size(18.dp)
                            )
                            Box(modifier = Modifier.weight(1f)) {
                                if (episodeSearchQuery.isEmpty()) {
                                    Text(
                                        text = "Search episodes (e.g. E01, E02, E100, or title)...",
                                        color = GoldPalette.TextMuted,
                                        fontSize = 13.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                                BasicTextField(
                                    value = episodeSearchQuery,
                                    onValueChange = { episodeSearchQuery = it },
                                    singleLine = true,
                                    cursorBrush = SolidColor(GoldPalette.GoldBright),
                                    textStyle = TextStyle(
                                        color = GoldPalette.GoldBright,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium
                                    ),
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                            if (episodeSearchQuery.isNotEmpty()) {
                                GoldFocusableSurface(
                                    onClick = { episodeSearchQuery = "" },
                                    shape = CircleShape,
                                    backgroundBrush = GoldPalette.GoldTileBrush
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Close,
                                        contentDescription = "Clear Episode Search",
                                        tint = GoldPalette.GoldBright,
                                        modifier = Modifier.padding(4.dp).size(14.dp)
                                    )
                                }
                            }
                        }

                        GoldFocusableSurface(
                            onClick = { reverseEpisodeOrder = !reverseEpisodeOrder },
                            shape = RoundedCornerShape(9.dp),
                            backgroundBrush = GoldPalette.GoldTileBrush
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.Sort,
                                    contentDescription = "Sort Episodes",
                                    tint = GoldPalette.GoldBright,
                                    modifier = Modifier.size(16.dp)
                                )
                                Text(
                                    text = if (reverseEpisodeOrder) "Latest First" else "E01 → Latest",
                                    color = GoldPalette.GoldBright,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        }
                    }
                }
            }

            if (episodeSearchQuery.isNotBlank() && displayedEpisodes.isEmpty() && seasons.isNotEmpty()) {
                item(key = "series_episode_no_match") {
                    Text(
                        text = "No episodes matching \"${episodeSearchQuery.trim()}\"",
                        color = GoldPalette.TextMuted,
                        fontSize = 13.5.sp,
                        modifier = Modifier.padding(horizontal = 28.dp, vertical = 10.dp)
                    )
                }
            }

            items(displayedEpisodes, key = { "ep_${it.id}" }) { ep ->
                val epDl = state.downloads["ep_${ep.id}"]
                val epPad = ep.episodeNum.toString().padStart(2, '0')
                val seasonPrefix = if (seasons.size > 1 && episodeSearchQuery.isNotBlank()) {
                    "S${ep.seasonNum.toString().padStart(2, '0')} • "
                } else {
                    ""
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 28.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    GoldFocusableSurface(
                        onClick = { controller.playEpisode(series, ep) },
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(9.dp),
                        backgroundBrush = GoldPalette.GoldTileBrush
                    ) { focused ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 14.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Row(
                                modifier = Modifier.weight(1f),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(
                                    Icons.Rounded.PlayArrow,
                                    contentDescription = "Play Episode",
                                    tint = if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary
                                )
                                Spacer(Modifier.width(10.dp))
                                Text(
                                    text = "${seasonPrefix}E$epPad • ${ep.title}",
                                    color = GoldPalette.TextGoldLight,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Medium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            if (ep.duration.isNotBlank()) {
                                Spacer(Modifier.width(10.dp))
                                Text(ep.duration, color = GoldPalette.TextMuted, fontSize = 12.sp)
                            }
                        }
                    }

                    GoldFocusableSurface(
                        onClick = {
                            when {
                                epDl?.isCompleted == true && epDl.localUri.isNotBlank() ->
                                    controller.playOfflineDownload(epDl)
                                epDl?.isActive == true ->
                                    controller.setShowDownloads(true)
                                else ->
                                    controller.downloadEpisode(series, ep)
                            }
                        },
                        shape = RoundedCornerShape(9.dp),
                        backgroundBrush = if (epDl?.isCompleted == true) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Icon(
                                imageVector = if (epDl?.isCompleted == true) Icons.Rounded.CheckCircle else Icons.Rounded.Download,
                                contentDescription = "Download Episode",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = when {
                                    epDl?.isCompleted == true -> "Offline ✓"
                                    epDl?.isActive == true -> "${epDl.progressPercent}%"
                                    epDl?.isFailed == true -> "Retry"
                                    else -> "Download"
                                },
                                color = GoldPalette.GoldBright,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CinemaHeroHeader(
    backdropUrl: String,
    posterUrl: String,
    title: String,
    yearText: String,
    genreText: String,
    ratingText: String,
    durationText: String,
    dateAddedText: String,
    directorText: String,
    isLoadingRich: Boolean,
    isFav: Boolean,
    primaryLabel: String,
    resumeMinutes: Int,
    dlTask: DownloadTaskInfo?,
    secondaryDownloadAllCount: Int = 0,
    primaryFocusRequester: FocusRequester? = null,
    onBack: () -> Unit,
    onWatchNow: () -> Unit,
    onResume: () -> Unit,
    onToggleFav: () -> Unit,
    onDownload: () -> Unit,
    onDirectorClick: (String) -> Unit
) {
    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
        val compactHero = maxWidth < 600.dp
        val posterWidth = if (compactHero) 106.dp else 132.dp
        val posterHeight = if (compactHero) 160.dp else 198.dp
        val posterStart = if (compactHero) 66.dp else 74.dp
        val rightColStart = posterStart + posterWidth + if (compactHero) 14.dp else 18.dp
        val backdropHeight = if (compactHero) 170.dp else 188.dp

        Column(modifier = Modifier.fillMaxWidth()) {
            // Flexible non-overlapping Backdrop + Clear Back Button + Floating Poster + Right Action/Meta Column
            Box(modifier = Modifier.fillMaxWidth()) {
                // Top Cinematic Backdrop Banner
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(backdropHeight)
                        .background(Color(0xFF130E16))
                ) {
                    if (backdropUrl.isNotBlank()) {
                        AsyncImage(
                            model = backdropUrl,
                            contentDescription = title,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(
                                Brush.verticalGradient(
                                    listOf(
                                        Color(0x55000000),
                                        Color(0x22000000),
                                        Color(0xEE110D14)
                                    )
                                )
                            )
                    )
                }

                // Top-left Back Arrow completely clear of Thumbnail (x=14..58dp)
                GoldFocusableSurface(
                    onClick = onBack,
                    shape = CircleShape,
                    backgroundBrush = Brush.linearGradient(listOf(Color(0xD81B1408), Color(0xD80D0A05))),
                    modifier = Modifier
                        .padding(start = 14.dp, top = 14.dp)
                        .align(Alignment.TopStart)
                        .zIndex(4f)
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "Back",
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.padding(10.dp).size(22.dp)
                    )
                }

                // Floating Vertical Poster Card cleanly to the right of Back Arrow (start = 74dp)
                Box(
                    modifier = Modifier
                        .padding(start = posterStart, top = 36.dp)
                        .width(posterWidth)
                        .height(posterHeight)
                        .align(Alignment.TopStart)
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color(0xFF0B080D))
                        .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(12.dp)),
                    contentAlignment = Alignment.Center
                ) {
                    GoldCardEmblem()
                    if (posterUrl.isNotBlank()) {
                        AsyncImage(
                            model = posterUrl,
                            contentDescription = title,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                }

                // Right Action Buttons + Metadata Column cleanly below Backdrop & clear of Poster
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = rightColStart, top = backdropHeight + 8.dp, end = if (compactHero) 16.dp else 26.dp),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        GoldFocusableSurface(
                            onClick = onWatchNow,
                            focusRequester = primaryFocusRequester,
                            shape = RoundedCornerShape(22.dp),
                            backgroundBrush = GoldPalette.GoldSelectedPillBrush
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 18.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(
                                    Icons.Rounded.PlayArrow,
                                    contentDescription = primaryLabel,
                                    tint = GoldPalette.TextOnGold,
                                    modifier = Modifier.size(19.dp)
                                )
                                Text(
                                    text = primaryLabel,
                                    color = GoldPalette.TextOnGold,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 13.sp,
                                    maxLines = 1
                                )
                            }
                        }

                        if (resumeMinutes > 0) {
                            GoldFocusableSurface(
                                onClick = onResume,
                                shape = RoundedCornerShape(22.dp),
                                backgroundBrush = GoldPalette.GoldHeroTileBrush
                            ) {
                                Text(
                                    text = "Resume (${resumeMinutes}m)",
                                    color = GoldPalette.GoldBright,
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = 13.sp,
                                    maxLines = 1,
                                    modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp)
                                )
                            }
                        }

                        // Sleek Favorite Toggle Pill
                        GoldFocusableSurface(
                            onClick = onToggleFav,
                            shape = RoundedCornerShape(22.dp),
                            backgroundBrush = if (isFav) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 13.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Icon(
                                    imageVector = if (isFav) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                                    contentDescription = "Favorite",
                                    tint = GoldPalette.GoldBright,
                                    modifier = Modifier.size(18.dp)
                                )
                                Text(
                                    text = if (isFav) "Favorited" else "Favorite",
                                    color = GoldPalette.GoldBright,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1
                                )
                            }
                        }

                        // Download Pill (Only shown on Info Page!)
                        if (secondaryDownloadAllCount > 0 || dlTask != null || primaryLabel != "Episodes Below") {
                            GoldFocusableSurface(
                                onClick = onDownload,
                                shape = RoundedCornerShape(22.dp),
                                backgroundBrush = if (dlTask?.isCompleted == true) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 15.dp, vertical = 9.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Icon(
                                        imageVector = if (dlTask?.isCompleted == true) Icons.Rounded.CheckCircle else Icons.Rounded.Download,
                                        contentDescription = "Download",
                                        tint = if (dlTask?.isCompleted == true) GoldPalette.LiveGreen else GoldPalette.GoldBright,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Text(
                                        text = when {
                                            secondaryDownloadAllCount > 0 -> "Download All ($secondaryDownloadAllCount)"
                                            dlTask?.isCompleted == true -> "Downloaded ✓"
                                            dlTask?.isActive == true -> "DL ${dlTask.progressPercent}%"
                                            dlTask?.isFailed == true -> "Retry Download"
                                            else -> "Download"
                                        },
                                        color = if (dlTask?.isCompleted == true) GoldPalette.LiveGreen else GoldPalette.GoldBright,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 1
                                    )
                                }
                            }
                        }

                        if (isLoadingRich) {
                            CircularProgressIndicator(
                                color = GoldPalette.GoldBright,
                                strokeWidth = 2.dp,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }

                    // Title & Metadata cleanly below Action Row
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = title,
                            color = GoldPalette.TextPrimary,
                            fontSize = if (compactHero) 18.sp else 22.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )

                        val metaParts = listOfNotNull(
                            yearText.takeIf { it.isNotBlank() },
                            genreText.takeIf { it.isNotBlank() }
                        )
                        if (metaParts.isNotEmpty()) {
                            Text(
                                text = metaParts.joinToString("   "),
                                color = GoldPalette.TextGoldLight.copy(alpha = 0.84f),
                                fontSize = 13.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }

                        val numericScore = ratingText.toDoubleOrNull() ?: 0.0
                        val displayScore = if (ratingText.isBlank()) "0.0" else ratingText
                        val starsOutOf5 = if (numericScore > 5.0) (numericScore / 2.0) else numericScore
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            for (starIdx in 1..5) {
                                val isLit = starsOutOf5 >= (starIdx - 0.35)
                                Icon(
                                    imageVector = Icons.Rounded.Star,
                                    contentDescription = null,
                                    tint = if (isLit) GoldPalette.GoldHighlight else Color(0xFF5A5463),
                                    modifier = Modifier.size(17.dp)
                                )
                            }
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = displayScore,
                                color = GoldPalette.TextGoldLight,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium
                            )
                            if (durationText.isNotBlank()) {
                                Spacer(Modifier.width(10.dp))
                                Text(
                                    text = durationText,
                                    color = GoldPalette.TextGoldLight,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium
                                )
                            }
                        }

                        Text(
                            text = if (dateAddedText.isNotBlank()) "Date Added: $dateAddedText" else "Date Added: Unknown",
                            color = GoldPalette.GoldBright,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold
                        )

                        if (directorText.isNotBlank()) {
                            Row(
                                modifier = Modifier.padding(top = 2.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(
                                    text = "Director:",
                                    color = GoldPalette.TextMuted,
                                    fontSize = 12.sp
                                )
                                val firstDirector = directorText.split(',', ';').firstOrNull()?.trim().orEmpty()
                                if (firstDirector.isNotBlank()) {
                                    GoldFocusableSurface(
                                        onClick = { onDirectorClick(firstDirector) },
                                        shape = RoundedCornerShape(14.dp),
                                        backgroundBrush = GoldPalette.GoldTileBrush
                                    ) {
                                        Text(
                                            text = "$directorText  ▸",
                                            color = GoldPalette.GoldBright,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CastCrewGallerySection(
    castMembers: List<CastMember>,
    isLoading: Boolean,
    onPersonClick: (CastMember) -> Unit
) {
    val context = LocalContext.current
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 28.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                text = "Cast & Crew",
                color = GoldPalette.GoldBright,
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = "Tap any photo for all their Movies & Series on this server",
                color = GoldPalette.TextMuted,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (isLoading) {
                CircularProgressIndicator(
                    color = GoldPalette.GoldBright,
                    strokeWidth = 1.8.dp,
                    modifier = Modifier.size(14.dp)
                )
            }
        }

        LazyRow(
            contentPadding = PaddingValues(horizontal = 28.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            items(castMembers, key = { "${it.role}_${it.name}" }) { member ->
                val initials = remember(member.name) {
                    member.name.trim()
                        .split(Regex("""\s+"""))
                        .filter { it.isNotBlank() }
                        .take(2)
                        .joinToString("") { it.first().uppercase() }
                        .ifBlank { "?" }
                }
                val photoReq = remember(member.photoUrl) {
                    if (member.photoUrl.isBlank()) null
                    else ImageRequest.Builder(context)
                        .data(member.photoUrl)
                        .size(180, 220)
                        .crossfade(true)
                        .build()
                }

                GoldFocusableSurface(
                    onClick = { onPersonClick(member) },
                    modifier = Modifier.width(102.dp),
                    shape = RoundedCornerShape(10.dp),
                    backgroundBrush = GoldPalette.GoldTileBrush
                ) { isFocused ->
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(76.dp)
                                .clip(CircleShape)
                                .background(
                                    Brush.radialGradient(
                                        listOf(Color(0xFF31240C), Color(0xFF140F06))
                                    )
                                )
                                .border(
                                    width = if (isFocused) 2.dp else 1.2.dp,
                                    color = if (isFocused) GoldPalette.GoldBright else GoldPalette.GoldPrimary.copy(alpha = 0.7f),
                                    shape = CircleShape
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = initials,
                                color = GoldPalette.GoldBright,
                                fontSize = 20.sp,
                                fontWeight = FontWeight.ExtraBold
                            )
                            if (photoReq != null) {
                                AsyncImage(
                                    model = photoReq,
                                    contentDescription = member.name,
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier.fillMaxSize().clip(CircleShape)
                                )
                            }
                        }

                        Text(
                            text = member.name,
                            color = if (isFocused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 2,
                            lineHeight = 14.sp,
                            textAlign = TextAlign.Center,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = member.role,
                            color = GoldPalette.GoldPrimary.copy(alpha = 0.85f),
                            fontSize = 10.sp,
                            maxLines = 1,
                            textAlign = TextAlign.Center
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun PersonRelatedContentOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val personName = state.selectedPersonName ?: return
    val movies = state.personRelatedMovies
    val seriesList = state.personRelatedSeries
    val totalMatches = movies.size + seriesList.size
    val backFocus = remember(personName) { FocusRequester() }
    LaunchedEffect(personName) {
        kotlinx.coroutines.delay(50L)
        runCatching { backFocus.requestFocus() }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
            .focusGroup()
            .padding(horizontal = 24.dp, vertical = 18.dp)
    ) {
        // Header Row
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                GoldFocusableSurface(
                    onClick = { controller.closePersonContent() },
                    focusRequester = backFocus,
                    shape = RoundedCornerShape(8.dp)
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Icon(
                            Icons.AutoMirrored.Rounded.ArrowBack,
                            contentDescription = "Back",
                            tint = GoldPalette.GoldBright,
                            modifier = Modifier.size(18.dp)
                        )
                        Text("Back", color = GoldPalette.GoldBright, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                    }
                }

                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .clip(CircleShape)
                        .background(Color(0xFF281D0A))
                        .border(1.4.dp, GoldPalette.GoldBright, CircleShape),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Rounded.Person,
                        contentDescription = null,
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(22.dp)
                    )
                }

                Column {
                    Text(
                        text = personName,
                        color = GoldPalette.GoldBright,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = if (state.isSearchingPerson) {
                            "Searching active server catalog..."
                        } else {
                            "${movies.size} Movies • ${seriesList.size} Series found on active server"
                        },
                        color = GoldPalette.TextMuted,
                        fontSize = 12.sp
                    )
                }
            }

            BindaasBrandLogo(compact = true)
        }

        Spacer(Modifier.height(14.dp))
        Box(modifier = Modifier.fillMaxWidth().height(1.dp).background(GoldPalette.GoldHairline))
        Spacer(Modifier.height(14.dp))

        when {
            state.isSearchingPerson -> {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        CircularProgressIndicator(color = GoldPalette.GoldBright)
                        Text("Searching server library for $personName...", color = GoldPalette.TextGoldLight, fontSize = 14.sp)
                    }
                }
            }
            totalMatches == 0 -> {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = "No matching Movies or Series found for \"$personName\" on this server",
                            color = GoldPalette.GoldBright,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold,
                            textAlign = TextAlign.Center
                        )
                        Text(
                            text = "Tip: Some playlists only populate cast metadata when titles have been opened.",
                            color = GoldPalette.TextMuted,
                            fontSize = 13.sp,
                            textAlign = TextAlign.Center
                        )
                    }
                }
            }
            else -> {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.spacedBy(18.dp),
                    contentPadding = PaddingValues(bottom = 20.dp)
                ) {
                    if (movies.isNotEmpty()) {
                        item(key = "person_movies_sec") {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(Icons.Rounded.Movie, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(18.dp))
                                    Text(
                                        text = "Movies (${movies.size})",
                                        color = GoldPalette.GoldBright,
                                        fontSize = 16.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                                LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    items(movies, key = { "pm_${it.id}" }) { m ->
                                        PersonResultPosterCard(
                                            title = m.name,
                                            subtitle = IstTimeHelper.formatDateAdded(m.addedTimestamp).ifBlank { m.categoryName },
                                            posterUrl = m.posterUrl,
                                            rating = m.rating,
                                            onClick = {
                                                controller.closePersonContent()
                                                controller.openMovieDetail(m)
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }

                    if (seriesList.isNotEmpty()) {
                        item(key = "person_series_sec") {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(Icons.Rounded.Tv, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(18.dp))
                                    Text(
                                        text = "Series (${seriesList.size})",
                                        color = GoldPalette.GoldBright,
                                        fontSize = 16.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                                LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    items(seriesList, key = { "ps_${it.id}" }) { s ->
                                        PersonResultPosterCard(
                                            title = s.name,
                                            subtitle = IstTimeHelper.formatDateAdded(s.addedTimestamp).ifBlank { s.categoryName },
                                            posterUrl = s.coverUrl,
                                            rating = s.rating,
                                            onClick = {
                                                controller.closePersonContent()
                                                controller.openSeriesDetail(s)
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PersonResultPosterCard(
    title: String,
    subtitle: String,
    posterUrl: String,
    rating: String,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        modifier = Modifier
            .width(146.dp)
            .height(216.dp),
        shape = RoundedCornerShape(11.dp),
        backgroundBrush = GoldPalette.GoldTileBrush
    ) { isFocused ->
        Box(modifier = Modifier.fillMaxSize()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xFF070508)),
                contentAlignment = Alignment.Center
            ) {
                GoldCardEmblem()
                if (posterUrl.isNotBlank()) {
                    AsyncImage(
                        model = posterUrl,
                        contentDescription = title,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize()
                    )
                }
            }

            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(78.dp)
                    .background(GoldPalette.CardScrimBottom)
            )
            Column(
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .fillMaxWidth()
                    .padding(horizontal = 9.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = title,
                    color = if (isFocused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    lineHeight = 14.sp
                )
                val meta = listOfNotNull(
                    subtitle.takeIf { it.isNotBlank() },
                    rating.takeIf { it.isNotBlank() && it != "0" && it != "0.0" }?.let { "★ $it" }
                ).joinToString(" • ")
                if (meta.isNotBlank()) {
                    Text(
                        text = meta,
                        color = GoldPalette.GoldPrimary,
                        fontSize = 10.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}
