package com.bindaas.broplayer.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Sort
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.DragIndicator
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.zIndex
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import com.bindaas.broplayer.data.DownloadTaskInfo
import com.bindaas.broplayer.data.FavoriteEntry
import com.bindaas.broplayer.data.MediaCategory
import com.bindaas.broplayer.data.MediaSection
import com.bindaas.broplayer.data.ParentalHelper
import com.bindaas.broplayer.data.SeriesItem
import com.bindaas.broplayer.data.SortOrder
import com.bindaas.broplayer.data.VodMovie
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

private const val CAT_RESUME = "__resume__"
private const val CAT_ALL = "__all__"
private const val CAT_FAV = "__favorites__"

private data class GridCardModel(
    val favKey: String,
    val title: String,
    val subtitle: String,
    val imageUrl: String,
    val num: Int,
    val streamUrl: String,
    val badgeTopLeft: String = "",
    val itemId: String = "",
    val onOpen: () -> Unit,
    val onQuickDownload: (() -> Unit)? = null
)

@Composable
fun BrowserScreen(
    section: MediaSection,
    state: BindaasUiState,
    controller: PlayerController
) {
    val selectedCategory = state.selectedCategoryBySection[section] ?: CATEGORY_ALL
    val searchQuery = state.searchQueryBySection[section] ?: ""
    val defaultSort = if (section == MediaSection.LIVE) SortOrder.DEFAULT else SortOrder.ADDED
    val sortOrder = state.sortOrderBySection[section] ?: defaultSort
    val searchFocusRequester = remember { FocusRequester() }

    val rawCategories: List<MediaCategory> = when (section) {
        MediaSection.LIVE -> state.content.liveCategories
        MediaSection.MOVIES -> state.content.vodCategories
        MediaSection.SERIES -> state.content.seriesCategories
    }
    val customCatOrder = when (section) {
        MediaSection.LIVE -> state.customOrders.liveCategoryOrder
        MediaSection.MOVIES -> state.customOrders.vodCategoryOrder
        MediaSection.SERIES -> state.customOrders.seriesCategoryOrder
    }
    val pSettings = state.settings
    val pUnlocked = state.parentalUnlocked
    val activeUnlockedCatKey = state.unlockedAdultCategoryKey
    val lockedCatIds = remember(
        rawCategories,
        pSettings.parentalEnabled,
        pSettings.parentalLockAdultAuto,
        pSettings.parentalLockedCategoryIds,
        pUnlocked
    ) {
        ParentalHelper.computeLockedCategoryIds(rawCategories, pSettings, pUnlocked)
    }
    val unlockedSelectedCatId = remember(activeUnlockedCatKey, pUnlocked, section, selectedCategory) {
        if (pUnlocked || activeUnlockedCatKey == "${section.name}:$selectedCategory") selectedCategory else null
    }
    val hiddenManualIds = when (section) {
        MediaSection.LIVE -> pSettings.hiddenLiveCategoryIds
        MediaSection.MOVIES -> pSettings.hiddenVodCategoryIds
        MediaSection.SERIES -> pSettings.hiddenSeriesCategoryIds
    }
    val visibleCategories = remember(rawCategories, lockedCatIds, hiddenManualIds, pSettings.parentalHideAdultCategories, customCatOrder) {
        val filtered = rawCategories.filter { cat ->
            val hiddenManual = hiddenManualIds.contains(cat.id)
            val hiddenParental = pSettings.parentalHideAdultCategories && lockedCatIds.contains(cat.id)
            !hiddenManual && !hiddenParental
        }.distinctBy { it.id }
        applyCustomCategoryOrder(filtered, customCatOrder)
    }

    val sectionResume = remember(state.resumeHistory, section, pSettings.parentalEnabled, pSettings.parentalLockAdultAuto, pUnlocked) {
        state.resumeHistory.filter { r ->
            r.section == section &&
                !ParentalHelper.isItemLocked("", r.subtitle, r.title, pSettings, pUnlocked)
        }
    }
    val favKeys = remember(state.favorites) {
        state.favorites.map { it.key }.toHashSet()
    }
    val sectionFavCount = remember(state.favorites, section) {
        state.favorites.count { it.section == section }
    }

    val totalCount = remember(state.content, section, lockedCatIds, hiddenManualIds) {
        when (section) {
            MediaSection.LIVE -> if (lockedCatIds.isEmpty() && hiddenManualIds.isEmpty()) {
                state.content.liveChannels.size
            } else {
                state.content.liveChannels.count { !lockedCatIds.contains(it.categoryId) && !hiddenManualIds.contains(it.categoryId) }
            }
            MediaSection.MOVIES -> if (lockedCatIds.isEmpty() && hiddenManualIds.isEmpty()) {
                state.content.vodMovies.size
            } else {
                state.content.vodMovies.count { !lockedCatIds.contains(it.categoryId) && !hiddenManualIds.contains(it.categoryId) }
            }
            MediaSection.SERIES -> if (lockedCatIds.isEmpty() && hiddenManualIds.isEmpty()) {
                state.content.seriesItems.size
            } else {
                state.content.seriesItems.count { !lockedCatIds.contains(it.categoryId) && !hiddenManualIds.contains(it.categoryId) }
            }
        }
    }

    val allSectionItems by produceState(
        initialValue = emptyList<GridCardModel>(),
        section,
        selectedCategory,
        searchQuery,
        sortOrder,
        state.content,
        favKeys,
        sectionResume,
        lockedCatIds,
        unlockedSelectedCatId,
        hiddenManualIds
    ) {
        if (searchQuery.isNotEmpty()) delay(90L)
        value = withContext(Dispatchers.Default) {
            if (selectedCategory == CAT_RESUME && searchQuery.isBlank()) {
                return@withContext sectionResume.mapIndexed { i, r ->
                    GridCardModel(
                        favKey = r.key,
                        title = r.title,
                        subtitle = r.subtitle.ifBlank { "Resume" },
                        imageUrl = r.posterUrl,
                        num = i + 1,
                        streamUrl = r.streamUrl,
                        badgeTopLeft = "RESUME",
                        onOpen = { controller.openResumeItem(r) }
                    )
                }
            }

            val q = searchQuery.trim().lowercase()
            when (section) {
                MediaSection.LIVE -> {
                    val filteredQueue = state.content.liveChannels.filter { ch ->
                        if (lockedCatIds.contains(ch.categoryId) || hiddenManualIds.contains(ch.categoryId)) {
                            return@filter false
                        }
                        val matchesCat = when (selectedCategory) {
                            CAT_ALL -> true
                            CAT_FAV -> favKeys.contains("live_${ch.id}")
                            else -> ch.categoryId == selectedCategory
                        }
                        matchesCat && (q.isEmpty() || ch.name.lowercase().contains(q) || ch.categoryName.lowercase().contains(q))
                    }
                    val orderedQueue = when (sortOrder) {
                        SortOrder.ADDED -> filteredQueue.sortedByDescending { it.id.toLongOrNull() ?: 0L }
                        SortOrder.DEFAULT -> filteredQueue
                        SortOrder.NUMBER -> filteredQueue.sortedBy { it.num }
                        SortOrder.NAME_ASC -> filteredQueue.sortedBy { it.name.lowercase() }
                        SortOrder.NAME_DESC -> filteredQueue.sortedByDescending { it.name.lowercase() }
                        SortOrder.RATING -> filteredQueue
                    }
                    orderedQueue.map { ch ->
                        GridCardModel(
                            favKey = "live_${ch.id}",
                            title = ch.name,
                            subtitle = ch.categoryName,
                            imageUrl = ch.logoUrl,
                            num = ch.num,
                            streamUrl = ch.streamUrl,
                            badgeTopLeft = "#${ch.num}",
                            itemId = ch.id,
                            onOpen = { controller.openLiveChannel(ch, orderedQueue) }
                        )
                    }
                }
                MediaSection.MOVIES -> {
                    val filtered = state.content.vodMovies.filter { mv ->
                        val catLocked = lockedCatIds.contains(mv.categoryId) && mv.categoryId != unlockedSelectedCatId
                        if (catLocked || hiddenManualIds.contains(mv.categoryId)) {
                            return@filter false
                        }
                        val matchesCat = when (selectedCategory) {
                            CAT_ALL -> true
                            CAT_FAV -> favKeys.contains("movie_${mv.id}")
                            else -> mv.categoryId == selectedCategory
                        }
                        matchesCat && (q.isEmpty() || mv.name.lowercase().contains(q) || mv.categoryName.lowercase().contains(q))
                    }
                    val ordered = when (sortOrder) {
                        SortOrder.ADDED -> filtered.sortedWith(
                            compareByDescending<VodMovie> { it.addedTimestamp }
                                .thenByDescending { it.id.toLongOrNull() ?: 0L }
                        )
                        SortOrder.DEFAULT -> filtered
                        SortOrder.NUMBER -> filtered.sortedBy { it.num }
                        SortOrder.NAME_ASC -> filtered.sortedBy { it.name.lowercase() }
                        SortOrder.NAME_DESC -> filtered.sortedByDescending { it.name.lowercase() }
                        SortOrder.RATING -> filtered.sortedByDescending { it.rating.toDoubleOrNull() ?: 0.0 }
                    }
                    ordered.map { mv ->
                        GridCardModel(
                            favKey = "movie_${mv.id}",
                            title = mv.name,
                            subtitle = mv.categoryName,
                            imageUrl = mv.posterUrl,
                            num = mv.num,
                            streamUrl = mv.streamUrl,
                            badgeTopLeft = mv.rating.takeIf { it.isNotBlank() }?.let { "★ $it" } ?: "",
                            itemId = mv.id,
                            onOpen = { controller.openMovieDetail(mv) },
                            onQuickDownload = { controller.downloadMovie(mv) }
                        )
                    }
                }
                MediaSection.SERIES -> {
                    val filtered = state.content.seriesItems.filter { sr ->
                        val catLocked = lockedCatIds.contains(sr.categoryId) && sr.categoryId != unlockedSelectedCatId
                        if (catLocked || hiddenManualIds.contains(sr.categoryId)) {
                            return@filter false
                        }
                        val matchesCat = when (selectedCategory) {
                            CAT_ALL -> true
                            CAT_FAV -> favKeys.contains("series_${sr.id}")
                            else -> sr.categoryId == selectedCategory
                        }
                        matchesCat && (q.isEmpty() || sr.name.lowercase().contains(q) || sr.categoryName.lowercase().contains(q))
                    }
                    val ordered = when (sortOrder) {
                        SortOrder.ADDED -> filtered.sortedWith(
                            compareByDescending<SeriesItem> { it.addedTimestamp }
                                .thenByDescending { it.id.toLongOrNull() ?: 0L }
                        )
                        SortOrder.DEFAULT -> filtered
                        SortOrder.NUMBER -> filtered.sortedBy { it.num }
                        SortOrder.NAME_ASC -> filtered.sortedBy { it.name.lowercase() }
                        SortOrder.NAME_DESC -> filtered.sortedByDescending { it.name.lowercase() }
                        SortOrder.RATING -> filtered.sortedByDescending { it.rating.toDoubleOrNull() ?: 0.0 }
                    }
                    ordered.map { sr ->
                        GridCardModel(
                            favKey = "series_${sr.id}",
                            title = sr.name,
                            subtitle = sr.categoryName,
                            imageUrl = sr.coverUrl,
                            num = sr.num,
                            streamUrl = "",
                            badgeTopLeft = sr.rating.takeIf { it.isNotBlank() }?.let { "★ $it" } ?: "",
                            itemId = sr.id,
                            onOpen = { controller.openSeriesDetail(sr) },
                            onQuickDownload = {
                                if (sr.plot.startsWith("http", true)) {
                                    controller.downloadM3uSeries(sr)
                                } else {
                                    controller.openSeriesDetail(sr)
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    val selectedCatLabel = when (selectedCategory) {
        CAT_RESUME -> "Resume to watch (${allSectionItems.size})"
        CAT_ALL -> "All (${allSectionItems.size})"
        CAT_FAV -> "Favorites (${allSectionItems.size})"
        else -> {
            val catName = rawCategories.firstOrNull { it.id == selectedCategory }?.name ?: selectedCategory
            "$catName (${allSectionItems.size})"
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
    ) {
        val compactScreen = maxWidth < 740.dp
        val sidebarWidth = if (compactScreen) 204.dp else 248.dp

        Column(modifier = Modifier.fillMaxSize()) {
            // Responsive Top Nav Bar (never overlaps tabs, search, downloads or logo)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(54.dp)
                    .background(Color(0xFF0A0805))
                    .border(width = 1.dp, color = GoldPalette.GoldHairline)
                    .padding(horizontal = if (compactScreen) 10.dp else 18.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    TopNavTab(label = "Home", active = false) {
                        controller.navigateTo(AppScreen.Home)
                    }
                    TopTabDivider()
                    TopNavTab(label = "Live", active = section == MediaSection.LIVE) {
                        controller.navigateTo(AppScreen.Browser(MediaSection.LIVE))
                    }
                    TopTabDivider()
                    TopNavTab(label = "Movies", active = section == MediaSection.MOVIES) {
                        controller.navigateTo(AppScreen.Browser(MediaSection.MOVIES))
                    }
                    TopTabDivider()
                    TopNavTab(label = "Series", active = section == MediaSection.SERIES) {
                        controller.navigateTo(AppScreen.Browser(MediaSection.SERIES))
                    }
                }

                // Responsive Golden Search Pill
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .widthIn(min = 90.dp, max = 250.dp)
                        .height(36.dp)
                        .background(Color(0xFF141008), RoundedCornerShape(18.dp))
                        .border(1.2.dp, GoldPalette.GoldPrimary.copy(alpha = 0.65f), RoundedCornerShape(18.dp))
                        .padding(horizontal = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Search,
                        contentDescription = "Search",
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(17.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                        if (searchQuery.isEmpty()) {
                            Text("Search...", color = GoldPalette.TextMuted, fontSize = 12.sp, maxLines = 1)
                        }
                        BasicTextField(
                            value = searchQuery,
                            onValueChange = { controller.setSectionSearch(section, it) },
                            singleLine = true,
                            textStyle = TextStyle(color = GoldPalette.TextGoldLight, fontSize = 12.sp),
                            cursorBrush = SolidColor(GoldPalette.GoldBright),
                            modifier = Modifier
                                .fillMaxWidth()
                                .focusRequester(searchFocusRequester)
                        )
                    }
                    if (searchQuery.isNotEmpty()) {
                        IconButton(
                            onClick = { controller.setSectionSearch(section, "") },
                            modifier = Modifier.size(20.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = "Clear",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.size(15.dp)
                            )
                        }
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    val activeDlCount = state.downloads.values.count { it.isActive }
                    val totalDlCount = state.downloads.size
                    GoldFocusableSurface(
                        onClick = { controller.setShowDownloads(true) },
                        shape = RoundedCornerShape(16.dp),
                        backgroundBrush = if (activeDlCount > 0) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                    ) { focused ->
                        Row(
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Download,
                                contentDescription = "Downloads",
                                tint = if (activeDlCount > 0) GoldPalette.TextOnGold else if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = when {
                                    activeDlCount > 0 -> "DL ($activeDlCount)"
                                    compactScreen -> if (totalDlCount > 0) "DL ($totalDlCount)" else "DL"
                                    totalDlCount > 0 -> "Downloads ($totalDlCount)"
                                    else -> "Downloads"
                                },
                                color = if (activeDlCount > 0) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1
                            )
                        }
                    }
                    if (!compactScreen) {
                        BindaasBrandLogo(compact = true)
                    }
                }
            }

            // Main Split Body: Left Gold Sidebar + Right Card Grid
            Row(modifier = Modifier.fillMaxSize()) {
                // Left Sidebar
                Column(
                    modifier = Modifier
                        .width(sidebarWidth)
                        .fillMaxHeight()
                        .background(GoldPalette.ObsidianSidebar)
                        .border(1.dp, GoldPalette.GoldHairline)
                        .padding(10.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 8.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        when (section) {
                            MediaSection.LIVE -> GoldLiveTvIcon(size = 58.dp)
                            MediaSection.MOVIES -> GoldMoviesIcon(size = 58.dp)
                            MediaSection.SERIES -> GoldSeriesIcon(size = 58.dp)
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        GoldFocusableSurface(
                            onClick = { controller.navigateTo(AppScreen.Home) },
                            modifier = Modifier.weight(1f).height(34.dp),
                            shape = RoundedCornerShape(6.dp),
                            normalBorderWidth = 0.dp
                        ) { focused ->
                            Row(
                                modifier = Modifier.fillMaxSize().padding(horizontal = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.Center
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                                    contentDescription = "Back",
                                    tint = if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(modifier = Modifier.width(5.dp))
                                Text(
                                    text = "Back",
                                    color = GoldPalette.TextGoldLight,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium
                                )
                            }
                        }

                        Spacer(modifier = Modifier.width(6.dp))

                        GoldFocusableSurface(
                            onClick = {
                                try {
                                    searchFocusRequester.requestFocus()
                                } catch (_: Exception) {
                                }
                            },
                            modifier = Modifier.weight(1f).height(34.dp),
                            shape = RoundedCornerShape(6.dp),
                            normalBorderWidth = 0.dp
                        ) { focused ->
                            Row(
                                modifier = Modifier.fillMaxSize().padding(horizontal = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Search,
                                    contentDescription = "Search",
                                    tint = if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(modifier = Modifier.width(5.dp))
                                Text(
                                    text = "Search",
                                    color = GoldPalette.TextGoldLight,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium
                                )
                            }
                        }
                    }

                    Spacer(modifier = Modifier.height(10.dp))

                    val catListState = rememberLazyListState()
                    val catDragState = rememberDragReorderState<MediaCategory>()
                    var remoteMoveMode by remember { mutableStateOf(false) }
                    var grabbedCatId by remember { mutableStateOf<String?>(null) }
                    var grabbedCats by remember { mutableStateOf<List<MediaCategory>?>(null) }
                    val displayedCategories = grabbedCats ?: catDragState.activeList ?: catDragState.pendingReleaseList ?: visibleCategories

                    fun commitGrabbedCategory() {
                        val list = grabbedCats
                        grabbedCatId = null
                        grabbedCats = null
                        if (!list.isNullOrEmpty()) {
                            controller.saveCustomCategoryOrder(section, list.map { it.id })
                        }
                    }

                    LaunchedEffect(grabbedCats, grabbedCatId) {
                        val id = grabbedCatId ?: return@LaunchedEffect
                        val list = grabbedCats ?: return@LaunchedEffect
                        val idx = list.indexOfFirst { it.id == id }
                        if (idx >= 0) {
                            catListState.animateScrollToItem((idx + 3 - 2).coerceAtLeast(0))
                        }
                    }

                    BackHandler(enabled = grabbedCatId != null || remoteMoveMode) {
                        if (grabbedCatId != null) commitGrabbedCategory() else remoteMoveMode = false
                    }

                    if (state.isTvDevice || remoteMoveMode || grabbedCatId != null) {
                        GoldFocusableSurface(
                            onClick = {
                                if (grabbedCatId != null) commitGrabbedCategory() else remoteMoveMode = !remoteMoveMode
                            },
                            modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp).height(32.dp),
                            shape = RoundedCornerShape(7.dp),
                            backgroundBrush = if (grabbedCatId != null || remoteMoveMode) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                        ) {
                            Row(
                                modifier = Modifier.fillMaxSize().padding(horizontal = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.SwapVert,
                                    contentDescription = "Reorder Categories",
                                    tint = if (grabbedCatId != null || remoteMoveMode) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                    modifier = Modifier.size(15.dp)
                                )
                                Spacer(Modifier.width(5.dp))
                                Text(
                                    text = when {
                                        grabbedCatId != null -> "▲▼ Move • OK Save"
                                        remoteMoveMode -> "Done Reordering"
                                        else -> "Move Categories"
                                    },
                                    color = if (grabbedCatId != null || remoteMoveMode) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }

                    LazyColumn(
                        state = catListState,
                        userScrollEnabled = !catDragState.isDragging(),
                        modifier = Modifier
                            .fillMaxSize()
                            .lazyDragReorderContainer(
                                listState = catListState,
                                dragState = catDragState,
                                items = visibleCategories,
                                itemKey = { "cat_${it.id}" },
                                isDraggableKey = { key -> key is String && key.startsWith("cat_") },
                                onCommitOrder = { reordered ->
                                    controller.saveCustomCategoryOrder(section, reordered.map { it.id })
                                }
                            ),
                        verticalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        item(key = CAT_RESUME) {
                            SidebarCategoryButton(
                                label = "Resume to watch",
                                count = sectionResume.size,
                                selected = selectedCategory == CAT_RESUME
                            ) { controller.setSectionCategory(section, CAT_RESUME) }
                        }
                        item(key = CAT_ALL) {
                            SidebarCategoryButton(
                                label = "All",
                                count = totalCount,
                                selected = selectedCategory == CAT_ALL
                            ) { controller.setSectionCategory(section, CAT_ALL) }
                        }
                        item(key = CAT_FAV) {
                            SidebarCategoryButton(
                                label = "Favorites",
                                count = sectionFavCount,
                                selected = selectedCategory == CAT_FAV
                            ) { controller.setSectionCategory(section, CAT_FAV) }
                        }
                        items(displayedCategories, key = { "cat_${it.id}" }) { cat ->
                            val rowKey = "cat_${cat.id}"
                            val isGrabbed = grabbedCatId == cat.id
                            val dragging = catDragState.draggingKey == rowKey || isGrabbed
                            val itemMod = if (catDragState.draggingKey == rowKey) {
                                Modifier
                                    .zIndex(2f)
                                    .graphicsLayer {
                                        translationY = catDragState.translationYFor(rowKey, catListState)
                                        scaleX = 1.03f
                                        scaleY = 1.03f
                                    }
                            } else {
                                Modifier
                                    .animateItem(fadeInSpec = null, fadeOutSpec = null)
                                    .onPreviewKeyEvent { ev ->
                                        if (isGrabbed) {
                                            if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp) {
                                                val list = grabbedCats?.toMutableList() ?: return@onPreviewKeyEvent true
                                                val idx = list.indexOfFirst { it.id == cat.id }
                                                if (idx > 0) {
                                                    val moved = list.removeAt(idx)
                                                    list.add(idx - 1, moved)
                                                    grabbedCats = list
                                                }
                                                return@onPreviewKeyEvent true
                                            }
                                            if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionDown) {
                                                val list = grabbedCats?.toMutableList() ?: return@onPreviewKeyEvent true
                                                val idx = list.indexOfFirst { it.id == cat.id }
                                                if (idx in 0 until list.lastIndex) {
                                                    val moved = list.removeAt(idx)
                                                    list.add(idx + 1, moved)
                                                    grabbedCats = list
                                                }
                                                return@onPreviewKeyEvent true
                                            }
                                            if (ev.type == KeyEventType.KeyUp &&
                                                (ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter)
                                            ) {
                                                commitGrabbedCategory()
                                                return@onPreviewKeyEvent true
                                            }
                                        } else {
                                            val isOk = ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter
                                            if (isOk && ev.type == KeyEventType.KeyDown && ev.nativeKeyEvent.repeatCount >= 4) {
                                                grabbedCatId = cat.id
                                                grabbedCats = displayedCategories.toList()
                                                remoteMoveMode = true
                                                return@onPreviewKeyEvent true
                                            }
                                        }
                                        false
                                    }
                            }
                            SidebarCategoryButton(
                                label = cat.name,
                                count = cat.count,
                                selected = selectedCategory == cat.id,
                                isDragging = dragging,
                                modifier = itemMod
                            ) {
                                if (isGrabbed) {
                                    commitGrabbedCategory()
                                } else if (remoteMoveMode) {
                                    grabbedCatId = cat.id
                                    grabbedCats = displayedCategories.toList()
                                } else {
                                    controller.selectCategoryCheckingLock(section, cat.id, cat.name)
                                }
                            }
                        }
                    }
                }

                // Right Content Grid
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .padding(horizontal = 16.dp, vertical = 12.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        GoldFocusableSurface(
                            onClick = {
                                val orders = SortOrder.entries
                                controller.setSectionSortOrder(section, orders[(orders.indexOf(sortOrder) + 1) % orders.size])
                            },
                            modifier = Modifier.height(34.dp),
                            shape = RoundedCornerShape(6.dp),
                            backgroundBrush = Brush.linearGradient(listOf(Color(0xFF281F0C), Color(0xFF1A1408)))
                        ) { focused ->
                            Row(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Text(
                                    text = sortOrder.label,
                                    color = if (focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium
                                )
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.Sort,
                                    contentDescription = "Sort",
                                    tint = GoldPalette.GoldBright,
                                    modifier = Modifier.size(17.dp)
                                )
                            }
                        }

                        Text(
                            text = selectedCatLabel,
                            color = GoldPalette.GoldBright,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.End,
                            modifier = Modifier
                                .weight(1f)
                                .padding(start = 10.dp)
                        )
                    }

                    Spacer(modifier = Modifier.height(12.dp))

                    val gridMode = when {
                        state.isLoadingContent && totalCount == 0 -> "loading"
                        state.activePlaylist == null || totalCount == 0 -> "no_playlist"
                        allSectionItems.isEmpty() -> "empty"
                        else -> "grid"
                    }
                    Crossfade(
                        targetState = gridMode,
                        animationSpec = tween(210),
                        modifier = Modifier.fillMaxSize(),
                        label = "browserGridTransition"
                    ) { mode ->
                        when (mode) {
                            "loading" -> {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                        CircularProgressIndicator(color = GoldPalette.GoldBright)
                                        Spacer(modifier = Modifier.height(10.dp))
                                        Text(
                                            text = state.loadingStatus.ifBlank { "Loading channels..." },
                                            color = GoldPalette.TextGoldLight
                                        )
                                    }
                                }
                            }
                            "no_playlist" -> {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Column(
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(12.dp)
                                    ) {
                                        Text(
                                            text = if (state.activePlaylist == null) "No Playlist Active" else "No items in ${section.name.lowercase()}",
                                            color = GoldPalette.GoldBright,
                                            fontSize = 18.sp,
                                            fontWeight = FontWeight.Bold
                                        )
                                        Text(
                                            text = "Add or pick one of your saved M3U / Xtream playlists",
                                            color = GoldPalette.TextMuted,
                                            fontSize = 13.sp
                                        )
                                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                            if (state.activePlaylist != null && section == MediaSection.MOVIES) {
                                                GoldFocusableSurface(
                                                    onClick = { controller.retryLoadMovies() },
                                                    shape = RoundedCornerShape(8.dp),
                                                    backgroundBrush = GoldPalette.GoldHeroTileBrush
                                                ) {
                                                    Text(
                                                        text = "Retry Load Movies",
                                                        color = GoldPalette.GoldBright,
                                                        fontWeight = FontWeight.Bold,
                                                        fontSize = 14.sp,
                                                        modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp)
                                                    )
                                                }
                                            }
                                            GoldFocusableSurface(
                                                onClick = { controller.navigateTo(AppScreen.Playlists) },
                                                shape = RoundedCornerShape(8.dp),
                                                backgroundBrush = GoldPalette.GoldSelectedPillBrush
                                            ) {
                                                Text(
                                                    text = "Open Saved Playlists",
                                                    color = GoldPalette.TextOnGold,
                                                    fontWeight = FontWeight.Bold,
                                                    fontSize = 14.sp,
                                                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            "empty" -> {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Text(
                                        text = "No matching items found",
                                        color = GoldPalette.TextMuted,
                                        fontSize = 15.sp
                                    )
                                }
                            }
                            else -> {
                                val minCellWidth = when (pSettings.layoutMode) {
                                    1 -> 124.dp
                                    2 -> 180.dp
                                    else -> 148.dp
                                }
                                val cardHeight = when (pSettings.layoutMode) {
                                    1 -> 182.dp
                                    2 -> 252.dp
                                    else -> 216.dp
                                }
                                LazyVerticalGrid(
                                    columns = GridCells.Adaptive(minSize = minCellWidth),
                                    modifier = Modifier.fillMaxSize(),
                                    contentPadding = PaddingValues(bottom = 18.dp),
                                    verticalArrangement = Arrangement.spacedBy(12.dp),
                                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                                ) {
                                    items(
                                        items = allSectionItems,
                                        key = { it.favKey },
                                        contentType = { "media_card" }
                                    ) { item ->
                                        val isFav = favKeys.contains(item.favKey)
                                        MediaPosterGridCard(
                                            item = item,
                                            isFav = isFav,
                                            cardHeight = cardHeight,
                                            dlTask = null,
                                            onDownloadAction = null,
                                            onToggleFav = {
                                                controller.toggleFavorite(
                                                    FavoriteEntry(
                                                        key = item.favKey,
                                                        section = section,
                                                        title = item.title,
                                                        streamUrl = item.streamUrl,
                                                        posterUrl = item.imageUrl,
                                                        itemId = item.itemId
                                                    )
                                                )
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
private fun TopNavTab(label: String, active: Boolean, onClick: () -> Unit) {
    GoldFocusableSurface(
        onClick = onClick,
        shape = RoundedCornerShape(6.dp),
        backgroundBrush = Brush.linearGradient(listOf(Color.Transparent, Color.Transparent)),
        focusedBackgroundBrush = GoldPalette.GoldHeroTileBrush,
        normalBorderWidth = 0.dp
    ) { focused ->
        Column(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 5.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = label,
                color = when {
                    active -> GoldPalette.GoldBright
                    focused -> GoldPalette.GoldBright
                    else -> GoldPalette.TextGoldLight
                },
                fontSize = 15.sp,
                fontWeight = if (active) FontWeight.Bold else FontWeight.Medium
            )
            if (active) {
                Box(
                    modifier = Modifier
                        .padding(top = 2.dp)
                        .width(26.dp)
                        .height(2.dp)
                        .background(GoldPalette.GoldBright, RoundedCornerShape(1.dp))
                )
            }
        }
    }
}

@Composable
private fun TopTabDivider() {
    Box(
        modifier = Modifier
            .width(1.dp)
            .height(18.dp)
            .background(GoldPalette.GoldHairline)
    )
}

@Composable
private fun SidebarCategoryButton(
    label: String,
    count: Int,
    selected: Boolean,
    isDragging: Boolean = false,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        modifier = modifier
            .fillMaxWidth()
            .height(40.dp),
        shape = RoundedCornerShape(8.dp),
        backgroundBrush = when {
            isDragging -> GoldPalette.GoldHeroTileBrush
            selected -> GoldPalette.GoldSelectedPillBrush
            else -> GoldPalette.GoldTileBrush
        },
        focusedBackgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldHeroTileBrush,
        normalBorderWidth = if (isDragging) 1.5.dp else if (selected) 0.dp else 0.8.dp
    ) {
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            if (isDragging) {
                Icon(
                    imageVector = Icons.Rounded.DragIndicator,
                    contentDescription = "Moving",
                    tint = GoldPalette.GoldBright,
                    modifier = Modifier.padding(end = 5.dp).size(14.dp)
                )
            }
            Text(
                text = label,
                color = if (selected && !isDragging) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                fontSize = 13.sp,
                fontWeight = if (selected || isDragging) FontWeight.Bold else FontWeight.Normal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            if (count > 0 || label == "All" || label == "Favorites") {
                Text(
                    text = count.toString(),
                    color = if (selected) GoldPalette.TextOnGold.copy(alpha = 0.85f) else GoldPalette.GoldPrimary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

private val CardArtBgIdle = Brush.verticalGradient(listOf(Color(0xFF0A0805), Color(0xFF1A1409)))
private val CardArtBgFocused = Brush.verticalGradient(listOf(Color(0xFF1A1408), Color(0xFF34250C)))
private val CardTitleBarIdle = Brush.horizontalGradient(listOf(Color(0xFF1A140A), Color(0xFF140F07)))

@Composable
private fun MediaPosterGridCard(
    item: GridCardModel,
    isFav: Boolean,
    cardHeight: androidx.compose.ui.unit.Dp = 216.dp,
    dlTask: DownloadTaskInfo? = null,
    onDownloadAction: (() -> Unit)? = null,
    onToggleFav: () -> Unit
) {
    val context = LocalContext.current
    val imageRequest = remember(item.imageUrl) {
        if (item.imageUrl.isBlank()) null
        else ImageRequest.Builder(context)
            .data(item.imageUrl)
            .size(240, 340)
            .crossfade(false)
            .build()
    }

    GoldFocusableSurface(
        onClick = item.onOpen,
        modifier = Modifier
            .fillMaxWidth()
            .height(cardHeight),
        shape = RoundedCornerShape(12.dp),
        backgroundBrush = CardArtBgIdle,
        focusedBackgroundBrush = CardArtBgFocused
    ) { isFocused ->
        Box(modifier = Modifier.fillMaxSize()) {
            // Cinematic full-bleed Poster or Luxury Fallback Emblem
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xFF070508)),
                contentAlignment = Alignment.Center
            ) {
                if (imageRequest == null) {
                    GoldCardEmblem()
                } else {
                    AsyncImage(
                        model = imageRequest,
                        contentDescription = item.title,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize()
                    )
                }
            }

            // Bottom gradient scrim + Sleek Title Overlay
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(74.dp)
                    .background(GoldPalette.CardScrimBottom)
            )
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .background(if (isFocused) GoldPalette.GoldSelectedPillBrush else SolidColor(Color(0xD8120D06)))
                    .padding(horizontal = 9.dp, vertical = 7.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = item.title,
                    color = if (isFocused) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            // Top Rating / Index Pill
            if (item.badgeTopLeft.isNotBlank()) {
                Text(
                    text = item.badgeTopLeft,
                    color = GoldPalette.GoldBright,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(7.dp)
                        .background(Color(0xC8090704), RoundedCornerShape(6.dp))
                        .border(0.8.dp, GoldPalette.GoldPrimary.copy(alpha = 0.65f), RoundedCornerShape(6.dp))
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                )
            }

            // Top-Right Frosted Quick Actions (Download + Favorite)
            Row(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                if (onDownloadAction != null) {
                    IconButton(
                        onClick = onDownloadAction,
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .background(Color(0xC8090704))
                            .focusProperties { canFocus = false }
                    ) {
                        when {
                            dlTask?.isCompleted == true -> {
                                Icon(
                                    imageVector = Icons.Rounded.CheckCircle,
                                    contentDescription = "Downloaded",
                                    tint = GoldPalette.LiveGreen,
                                    modifier = Modifier.size(16.dp)
                                )
                            }
                            dlTask?.isActive == true -> {
                                Text(
                                    text = "${dlTask.progressPercent}%",
                                    color = GoldPalette.GoldBright,
                                    fontSize = 9.sp,
                                    fontWeight = FontWeight.ExtraBold
                                )
                            }
                            else -> {
                                Icon(
                                    imageVector = Icons.Rounded.Download,
                                    contentDescription = "Download",
                                    tint = GoldPalette.GoldBright,
                                    modifier = Modifier.size(16.dp)
                                )
                            }
                        }
                    }
                }
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .focusProperties { canFocus = false }
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            onClick = onToggleFav
                        ),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = if (isFav) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                        contentDescription = "Favorite",
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(19.dp)
                    )
                }
            }
        }
    }
}
