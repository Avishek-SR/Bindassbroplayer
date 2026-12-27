package com.bindaas.broplayer.ui

import android.app.Activity
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.view.ViewGroup
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DragIndicator
import androidx.compose.material.icons.rounded.Fullscreen
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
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
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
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
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import coil3.size.Precision
import com.bindaas.broplayer.data.FavoriteEntry
import com.bindaas.broplayer.data.IstTimeHelper
import com.bindaas.broplayer.data.LiveChannel
import com.bindaas.broplayer.data.MediaCategory
import com.bindaas.broplayer.data.MediaSection
import com.bindaas.broplayer.data.ParentalHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

private val LiveScreenBg = Brush.horizontalGradient(
    colors = listOf(Color(0xFF0A0908), Color(0xFF14110B), Color(0xFF1A150D))
)
private val SelectedRowBrush = Brush.horizontalGradient(
    colors = listOf(Color(0xFF3A2B0C), Color(0xFF211807))
)

@OptIn(UnstableApi::class)
@Composable
fun LiveScreen(
    state: BindaasUiState,
    controller: PlayerController,
    isInPip: Boolean = false,
    onEnterPip: () -> Unit = {},
    onPlaybackMetaChanged: (isPlaying: Boolean, isLive: Boolean) -> Unit = { _, _ -> }
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val canPip = remember(context) {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }
    val selectedCategory = state.selectedCategoryBySection[MediaSection.LIVE] ?: CATEGORY_ALL
    val searchQuery = state.searchQueryBySection[MediaSection.LIVE] ?: ""
    var showSearchBar by remember { mutableStateOf(searchQuery.isNotEmpty()) }
    val searchFocusRequester = remember { FocusRequester() }
    val isFullscreen = state.isLiveFullscreen || isInPip

    val favKeys = remember(state.favorites) { state.favorites.map { it.key }.toHashSet() }
    val resumeKeys = remember(state.resumeHistory) {
        state.resumeHistory.filter { it.section == MediaSection.LIVE }.map { it.key }.toHashSet()
    }
    val allChannels = state.content.liveChannels
    val rawCategories = state.content.liveCategories
    val pSettings = state.settings
    val pUnlockedGlobal = state.parentalUnlocked
    val activeUnlockedCatKey = state.unlockedAdultCategoryKey
    val customCatOrder = state.customOrders.liveCategoryOrder
    val customChannelOrderMap = state.customOrders.liveChannelOrders

    val allLockedCatIds = remember(
        rawCategories,
        pSettings.parentalEnabled,
        pSettings.parentalLockAdultAuto,
        pSettings.parentalLockedCategoryIds,
        pUnlockedGlobal
    ) {
        ParentalHelper.computeLockedCategoryIds(rawCategories, pSettings, pUnlockedGlobal)
    }

    val unlockedSelectedCatId = remember(activeUnlockedCatKey, pUnlockedGlobal, selectedCategory) {
        if (pUnlockedGlobal || activeUnlockedCatKey == "${MediaSection.LIVE.name}:$selectedCategory") {
            selectedCategory
        } else null
    }

    val filteredCategories = remember(
        rawCategories,
        searchQuery,
        allLockedCatIds,
        pSettings.hiddenLiveCategoryIds,
        pSettings.parentalHideAdultCategories,
        customCatOrder
    ) {
        val q = searchQuery.trim().lowercase()
        val filtered = rawCategories.filter { cat ->
            val hiddenManual = pSettings.hiddenLiveCategoryIds.contains(cat.id)
            val hiddenParental = pSettings.parentalHideAdultCategories && allLockedCatIds.contains(cat.id)
            !hiddenManual && !hiddenParental && (q.isEmpty() || cat.name.lowercase().contains(q))
        }.distinctBy { it.id }
        applyCustomCategoryOrder(filtered, customCatOrder)
    }

    val visibleChannels by produceState(
        initialValue = emptyList<LiveChannel>(),
        allChannels,
        selectedCategory,
        searchQuery,
        favKeys,
        resumeKeys,
        allLockedCatIds,
        unlockedSelectedCatId,
        pSettings.hiddenLiveCategoryIds,
        pSettings.liveChannelSort,
        customChannelOrderMap
    ) {
        if (searchQuery.isNotEmpty()) delay(80L)
        value = withContext(Dispatchers.Default) {
            val q = searchQuery.trim().lowercase()
            val hiddenCats = pSettings.hiddenLiveCategoryIds
            val filtered = allChannels.filter { ch ->
                val isCatLocked = allLockedCatIds.contains(ch.categoryId) && ch.categoryId != unlockedSelectedCatId
                if (isCatLocked || hiddenCats.contains(ch.categoryId)) {
                    return@filter false
                }
                val catOk = when (selectedCategory) {
                    CATEGORY_ALL -> true
                    CATEGORY_FAVORITES -> favKeys.contains("live_${ch.id}")
                    CATEGORY_RESUME -> resumeKeys.contains("live_${ch.id}")
                    else -> ch.categoryId == selectedCategory
                }
                catOk && (q.isEmpty() || ch.name.lowercase().contains(q) || ch.num.toString().contains(q))
            }.distinctBy { it.id }

            when (pSettings.liveChannelSort) {
                1 -> filtered.sortedBy { it.num }
                2 -> filtered.sortedBy { it.name.lowercase() }
                3 -> filtered.sortedByDescending { it.name.lowercase() }
                else -> {
                    val savedIds = customChannelOrderMap[selectedCategory].orEmpty()
                    applyCustomChannelOrder(filtered, savedIds)
                }
            }
        }
    }

    val safeAllCount = remember(allChannels, allLockedCatIds, pSettings.hiddenLiveCategoryIds) {
        if (allLockedCatIds.isEmpty() && pSettings.hiddenLiveCategoryIds.isEmpty()) allChannels.size
        else allChannels.count { ch ->
            !allLockedCatIds.contains(ch.categoryId) && !pSettings.hiddenLiveCategoryIds.contains(ch.categoryId)
        }
    }

    val activeChannel: LiveChannel? = remember(
        visibleChannels,
        allChannels,
        state.selectedLiveChannelId,
        allLockedCatIds,
        unlockedSelectedCatId
    ) {
        val currentId = state.selectedLiveChannelId
        val keepPlaying = if (!currentId.isNullOrBlank()) {
            allChannels.firstOrNull { ch ->
                ch.id == currentId &&
                    (!allLockedCatIds.contains(ch.categoryId) || ch.categoryId == unlockedSelectedCatId)
            }
        } else null
        keepPlaying ?: visibleChannels.firstOrNull()
    }

    val activeFullscreenQueue = remember(
        activeChannel?.id,
        visibleChannels,
        allChannels,
        allLockedCatIds,
        unlockedSelectedCatId
    ) {
        val ch = activeChannel
        if (ch == null) emptyList()
        else if (visibleChannels.any { it.id == ch.id }) visibleChannels
        else allChannels.filter { item ->
            item.categoryId == ch.categoryId &&
                (!allLockedCatIds.contains(item.categoryId) || item.categoryId == unlockedSelectedCatId)
        }.ifEmpty { visibleChannels }
    }

    var previewUrl by remember { mutableStateOf(activeChannel?.streamUrl ?: "") }
    var previewBuffering by remember { mutableStateOf(false) }
    var previewPlaying by remember { mutableStateOf(false) }
    var previewError by remember { mutableStateOf("") }
    var triedFallbackUrl by remember { mutableStateOf(false) }
    var aspectMode by remember { mutableIntStateOf(state.settings.aspectMode.coerceIn(0, 2)) }
    var attachedPreviewView by remember { mutableStateOf<PlayerView?>(null) }

    var outerWindowPos by remember { mutableStateOf(Offset.Zero) }
    var slotWindowPos by remember { mutableStateOf(Offset.Zero) }
    var slotSizePx by remember { mutableStateOf(IntSize.Zero) }

    // Live India Time (IST) ticker every 25s
    var nowEpochSec by remember { mutableLongStateOf(IstTimeHelper.nowEpochSec()) }
    LaunchedEffect(Unit) {
        while (true) {
            nowEpochSec = IstTimeHelper.nowEpochSec()
            delay(25_000L)
        }
    }

    // Permanent controller-owned Live ExoPlayer + single PlayerView means ZERO reload when toggling Fullscreen
    val previewPlayer = remember(controller) { controller.acquireLivePlayer(state.settings) }

    fun alternateFormatUrl(url: String): String = when {
        url.endsWith(".ts", true) -> url.dropLast(3) + ".m3u8"
        url.endsWith(".m3u8", true) -> url.dropLast(5) + ".ts"
        else -> ""
    }

    LaunchedEffect(activeChannel?.id) {
        val ch = activeChannel ?: return@LaunchedEffect
        val currentlyLoadedUrl = previewPlayer.currentMediaItem?.localConfiguration?.uri?.toString().orEmpty()
        val altLoaded = alternateFormatUrl(ch.streamUrl)
        if (currentlyLoadedUrl == ch.streamUrl || (altLoaded.isNotBlank() && currentlyLoadedUrl == altLoaded)) {
            if (previewUrl != currentlyLoadedUrl) {
                previewUrl = currentlyLoadedUrl
            }
        } else {
            delay(200L)
            previewUrl = ch.streamUrl
            triedFallbackUrl = false
        }
        controller.loadChannelEpg(ch)
    }

    LaunchedEffect(previewUrl) {
        if (previewUrl.isNotBlank()) {
            val currentlyLoaded = previewPlayer.currentMediaItem?.localConfiguration?.uri?.toString().orEmpty()
            val alreadyPlayingSame = currentlyLoaded == previewUrl &&
                previewPlayer.playbackState != Player.STATE_IDLE &&
                previewPlayer.playbackState != Player.STATE_ENDED
            if (alreadyPlayingSame) {
                previewError = ""
                previewBuffering = previewPlayer.playbackState == Player.STATE_BUFFERING
                previewPlaying = previewPlayer.isPlaying || previewPlayer.playWhenReady
                previewPlayer.playWhenReady = true
            } else {
                previewError = ""
                previewBuffering = true
                controller.setSharedLiveUrl(previewUrl)
                previewPlayer.setMediaItem(MediaItem.Builder().setUri(Uri.parse(previewUrl)).build())
                previewPlayer.prepare()
                previewPlayer.playWhenReady = true
            }
        } else {
            previewPlayer.stop()
            controller.setSharedLiveUrl("")
            previewBuffering = false
            previewPlaying = false
        }
    }

    fun zapLiveChannel(delta: Int) {
        val q = activeFullscreenQueue
        if (q.isEmpty()) return
        val curIdx = q.indexOfFirst { it.id == activeChannel?.id }.coerceAtLeast(0)
        val nextIdx = ((curIdx + delta) % q.size + q.size) % q.size
        val nextCh = q[nextIdx]
        previewUrl = nextCh.streamUrl
        triedFallbackUrl = false
        controller.loadChannelEpg(nextCh)
    }

    LaunchedEffect(previewPlaying) {
        onPlaybackMetaChanged(previewPlaying, true)
    }

    LaunchedEffect(controller, previewPlayer) {
        controller.pipCommands.collect { cmd ->
            when (cmd) {
                PipCommand.TogglePlayPause -> {
                    if (previewPlayer.isPlaying) previewPlayer.pause() else previewPlayer.play()
                }
                PipCommand.PrevChannel -> zapLiveChannel(-1)
                PipCommand.NextChannel -> zapLiveChannel(1)
                else -> {}
            }
        }
    }

    val activity = context as? Activity
    val lifecycleOwner = activity as? LifecycleOwner
    DisposableEffect(lifecycleOwner, previewPlayer) {
        val owner = lifecycleOwner
        if (owner == null) {
            onDispose { }
        } else {
            val observer = LifecycleEventObserver { _, event ->
                if (event == Lifecycle.Event.ON_STOP) {
                    val inPipNow = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                        (activity?.isInPictureInPictureMode == true)
                    if (!inPipNow) {
                        previewPlayer.pause()
                    }
                } else if (event == Lifecycle.Event.ON_START) {
                    if (previewUrl.isNotBlank()) {
                        previewPlayer.playWhenReady = true
                    }
                }
            }
            owner.lifecycle.addObserver(observer)
            onDispose { owner.lifecycle.removeObserver(observer) }
        }
    }

    DisposableEffect(previewPlayer) {
        previewBuffering = previewPlayer.playbackState == Player.STATE_BUFFERING
        previewPlaying = previewPlayer.isPlaying || previewPlayer.playWhenReady
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                previewBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) {
                    previewError = ""
                } else if (playbackState == Player.STATE_ENDED && previewUrl.isNotBlank()) {
                    previewError = "Stream offline or ended by server"
                }
            }

            override fun onIsPlayingChanged(playing: Boolean) {
                previewPlaying = playing
            }

            override fun onPlayerError(error: PlaybackException) {
                val alt = if (!triedFallbackUrl) alternateFormatUrl(previewUrl) else ""
                if (alt.isNotBlank()) {
                    triedFallbackUrl = true
                    previewUrl = alt
                } else {
                    previewBuffering = false
                    previewError = "Stream unavailable (${error.errorCodeName})"
                }
            }
        }
        previewPlayer.addListener(listener)
        onDispose {
            previewPlayer.removeListener(listener)
            attachedPreviewView?.let { pv ->
                if (pv.player === previewPlayer) pv.player = null
            }
        }
    }

    val activeCatTitle = when (selectedCategory) {
        CATEGORY_ALL -> "ALL CHANNELS"
        CATEGORY_FAVORITES -> "FAVORITES"
        CATEGORY_RESUME -> "RECENTLY WATCHED"
        else -> rawCategories.firstOrNull { it.id == selectedCategory }?.name?.uppercase() ?: "LIVE TV"
    }
    val activeCatPos = when (selectedCategory) {
        CATEGORY_ALL, CATEGORY_FAVORITES, CATEGORY_RESUME -> 0
        else -> (filteredCategories.indexOfFirst { it.id == selectedCategory } + 1).coerceAtLeast(0)
    }

    val previewIsFav = activeChannel != null && favKeys.contains("live_${activeChannel.id}")

    // India Time EPG (Upcoming & Live)
    val upcomingEpg = remember(state.epgPrograms, nowEpochSec) {
        state.epgPrograms.filter { IstTimeHelper.isUpcomingOrLive(it, nowEpochSec) }
    }

    // Drag + TV Remote Reorder States for Categories & Channels
    val catListState = rememberLazyListState()
    val catDragState = rememberDragReorderState<MediaCategory>()
    var remoteMoveMode by remember { mutableStateOf(false) }
    var grabbedCatId by remember { mutableStateOf<String?>(null) }
    var grabbedCats by remember { mutableStateOf<List<MediaCategory>?>(null) }
    val displayedCategories = grabbedCats ?: catDragState.activeList ?: catDragState.pendingReleaseList ?: filteredCategories

    val chanListState = rememberLazyListState()
    val chanDragState = rememberDragReorderState<LiveChannel>()
    var grabbedChannelId by remember { mutableStateOf<String?>(null) }
    var grabbedChannels by remember { mutableStateOf<List<LiveChannel>?>(null) }
    val displayedChannels = grabbedChannels ?: chanDragState.activeList ?: chanDragState.pendingReleaseList ?: visibleChannels

    fun commitGrabbedCategory() {
        val list = grabbedCats
        grabbedCatId = null
        grabbedCats = null
        if (!list.isNullOrEmpty()) {
            controller.saveCustomCategoryOrder(MediaSection.LIVE, list.map { it.id })
        }
    }

    fun commitGrabbedChannel() {
        val list = grabbedChannels
        grabbedChannelId = null
        grabbedChannels = null
        if (!list.isNullOrEmpty()) {
            controller.saveCustomChannelOrder(selectedCategory, list.map { it.id })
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

    LaunchedEffect(grabbedChannels, grabbedChannelId) {
        val id = grabbedChannelId ?: return@LaunchedEffect
        val list = grabbedChannels ?: return@LaunchedEffect
        val idx = list.indexOfFirst { it.id == id }
        if (idx >= 0) {
            chanListState.animateScrollToItem((idx - 2).coerceAtLeast(0))
        }
    }

    BackHandler(enabled = !isFullscreen && (grabbedCatId != null || grabbedChannelId != null || remoteMoveMode)) {
        when {
            grabbedCatId != null -> commitGrabbedCategory()
            grabbedChannelId != null -> commitGrabbedChannel()
            else -> remoteMoveMode = false
        }
    }

    // Restore scroll position to the currently playing channel & selected category on LiveScreen entry
    // (e.g., when closing fullscreen PlayerScreen, stay centered on the playing channel instead of jumping to top)
    var didRestoreCatScroll by remember { mutableStateOf(false) }
    var didRestoreChannelScroll by remember { mutableStateOf(false) }
    LaunchedEffect(displayedCategories, selectedCategory) {
        if (!didRestoreCatScroll && displayedCategories.isNotEmpty()) {
            val catListIdx = when (selectedCategory) {
                CATEGORY_ALL -> 0
                CATEGORY_FAVORITES -> 1
                CATEGORY_RESUME -> 2
                else -> {
                    val found = displayedCategories.indexOfFirst { it.id == selectedCategory }
                    if (found >= 0) found + 3 else 0
                }
            }
            catListState.scrollToItem((catListIdx - 2).coerceAtLeast(0))
            didRestoreCatScroll = true
        }
    }
    LaunchedEffect(displayedChannels, state.selectedLiveChannelId) {
        if (!didRestoreChannelScroll && displayedChannels.isNotEmpty()) {
            val targetId = state.selectedLiveChannelId.orEmpty()
            if (targetId.isNotBlank()) {
                val found = displayedChannels.indexOfFirst { it.id == targetId }
                if (found >= 0) {
                    chanListState.scrollToItem((found - 2).coerceAtLeast(0))
                }
            }
            didRestoreChannelScroll = true
        }
    }

    LaunchedEffect(state.selectedLiveChannelId, isFullscreen) {
        if (!isFullscreen && displayedChannels.isNotEmpty()) {
            val targetId = state.selectedLiveChannelId.orEmpty()
            if (targetId.isNotBlank()) {
                val found = displayedChannels.indexOfFirst { it.id == targetId }
                if (found >= 0) {
                    val vis = chanListState.layoutInfo.visibleItemsInfo
                    val alreadyVisible = vis.any { it.index == found }
                    if (!alreadyVisible) {
                        chanListState.scrollToItem((found - 2).coerceAtLeast(0))
                    }
                }
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(LiveScreenBg)
            .onGloballyPositioned { coords -> outerWindowPos = coords.positionInWindow() }
            .onPreviewKeyEvent { ev ->
                if (isFullscreen && !isInPip && ev.type == KeyEventType.KeyDown) {
                    if (ev.key == Key.DirectionUp) {
                        zapLiveChannel(-1)
                        return@onPreviewKeyEvent true
                    }
                    if (ev.key == Key.DirectionDown) {
                        zapLiveChannel(1)
                        return@onPreviewKeyEvent true
                    }
                }
                false
            }
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .focusProperties { canFocus = !isFullscreen }
        ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
        ) {
            // LEFT HALF: Top category status strip + Categories Column + Channels Column
            Column(
                modifier = Modifier
                    .weight(1.04f)
                    .fillMaxHeight()
            ) {
                // Header Strip
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(46.dp)
                        .background(Color(0xFF070608))
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        GoldFocusableSurface(
                            onClick = { controller.navigateTo(AppScreen.Home) },
                            shape = RoundedCornerShape(8.dp),
                            normalBorderWidth = 0.8.dp
                        ) {
                            Icon(
                                Icons.AutoMirrored.Rounded.ArrowBack,
                                contentDescription = "Home",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.padding(6.dp).size(16.dp)
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(7.dp)
                                .clip(CircleShape)
                                .background(GoldPalette.LiveGreen)
                        )
                        Text(
                            text = if (activeCatPos > 0) {
                                "$activeCatTitle (${visibleChannels.size} / $activeCatPos)"
                            } else {
                                "$activeCatTitle (${visibleChannels.size} / ${filteredCategories.size})"
                            },
                            color = GoldPalette.GoldBright,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Spacer(Modifier.width(8.dp))
                    if (state.isTvDevice || remoteMoveMode || grabbedCatId != null || grabbedChannelId != null) {
                        val isMovingAny = grabbedCatId != null || grabbedChannelId != null
                        GoldFocusableSurface(
                            onClick = {
                                when {
                                    grabbedCatId != null -> commitGrabbedCategory()
                                    grabbedChannelId != null -> commitGrabbedChannel()
                                    else -> remoteMoveMode = !remoteMoveMode
                                }
                            },
                            shape = RoundedCornerShape(8.dp),
                            backgroundBrush = if (isMovingAny || remoteMoveMode) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush,
                            normalBorderWidth = 0.8.dp
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.SwapVert,
                                    contentDescription = "Reorder",
                                    tint = if (isMovingAny || remoteMoveMode) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                    modifier = Modifier.size(14.dp)
                                )
                                Text(
                                    text = when {
                                        isMovingAny -> "▲▼ OK Save"
                                        remoteMoveMode -> "Done"
                                        else -> "Move"
                                    },
                                    color = if (isMovingAny || remoteMoveMode) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                        Spacer(Modifier.width(6.dp))
                    }
                    BindaasBrandLogo(compact = true)
                }

                // Inline Search Bar
                if (showSearchBar) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0xFF120E07))
                            .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.5f))
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(Icons.Rounded.Search, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(8.dp))
                        Box(modifier = Modifier.weight(1f)) {
                            if (searchQuery.isEmpty()) {
                                Text("Search categories or channels...", color = GoldPalette.TextMuted, fontSize = 13.sp)
                            }
                            BasicTextField(
                                value = searchQuery,
                                onValueChange = { controller.setSectionSearch(MediaSection.LIVE, it) },
                                singleLine = true,
                                textStyle = TextStyle(color = GoldPalette.TextGoldLight, fontSize = 13.sp),
                                cursorBrush = SolidColor(GoldPalette.GoldBright),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .focusRequester(searchFocusRequester)
                            )
                        }
                        IconButton(
                            onClick = {
                                controller.setSectionSearch(MediaSection.LIVE, "")
                                showSearchBar = false
                            },
                            modifier = Modifier.size(22.dp)
                        ) {
                            Icon(Icons.Rounded.Close, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                        }
                    }
                }

                Box(modifier = Modifier.fillMaxWidth().height(1.dp).background(GoldPalette.GoldHairline))

                // Dual Side-by-Side Columns: Draggable Categories Left + Draggable Channels Beside
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                ) {
                    // Column 1: Categories (Long-Hold & Drag Up/Down to Reorder!)
                    LazyColumn(
                        state = catListState,
                        userScrollEnabled = !catDragState.isDragging(),
                        modifier = Modifier
                            .weight(0.43f)
                            .fillMaxHeight()
                            .background(Color(0xFF0C0A08))
                            .lazyDragReorderContainer(
                                listState = catListState,
                                dragState = catDragState,
                                items = filteredCategories,
                                itemKey = { "cat_${it.id}" },
                                isDraggableKey = { key -> key is String && key.startsWith("cat_") },
                                onCommitOrder = { reordered ->
                                    controller.saveCustomCategoryOrder(MediaSection.LIVE, reordered.map { it.id })
                                }
                            )
                    ) {
                        item(key = CATEGORY_ALL) {
                            LiveCategoryRow(
                                label = "ALL",
                                count = safeAllCount,
                                selected = selectedCategory == CATEGORY_ALL,
                                isDragging = false
                            ) { controller.selectCategoryCheckingLock(MediaSection.LIVE, CATEGORY_ALL, "ALL") }
                        }
                        item(key = CATEGORY_FAVORITES) {
                            LiveCategoryRow(
                                label = "FAVORITES",
                                count = state.favorites.count { it.section == MediaSection.LIVE },
                                selected = selectedCategory == CATEGORY_FAVORITES,
                                isDragging = false
                            ) { controller.selectCategoryCheckingLock(MediaSection.LIVE, CATEGORY_FAVORITES, "FAVORITES") }
                        }
                        item(key = CATEGORY_RESUME) {
                            LiveCategoryRow(
                                label = "RECENT",
                                count = resumeKeys.size,
                                selected = selectedCategory == CATEGORY_RESUME,
                                isDragging = false
                            ) { controller.selectCategoryCheckingLock(MediaSection.LIVE, CATEGORY_RESUME, "RECENT") }
                        }
                        items(
                            items = displayedCategories,
                            key = { "cat_${it.id}" },
                            contentType = { "live_cat" }
                        ) { cat ->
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
                                                grabbedChannelId = null
                                                grabbedChannels = null
                                                grabbedCatId = cat.id
                                                grabbedCats = displayedCategories.toList()
                                                remoteMoveMode = true
                                                return@onPreviewKeyEvent true
                                            }
                                        }
                                        false
                                    }
                            }
                            LiveCategoryRow(
                                label = cat.name.uppercase(),
                                count = cat.count,
                                selected = selectedCategory == cat.id,
                                isDragging = dragging,
                                modifier = itemMod
                            ) {
                                if (isGrabbed) {
                                    commitGrabbedCategory()
                                } else if (remoteMoveMode) {
                                    grabbedChannelId = null
                                    grabbedChannels = null
                                    grabbedCatId = cat.id
                                    grabbedCats = displayedCategories.toList()
                                } else {
                                    controller.selectCategoryCheckingLock(MediaSection.LIVE, cat.id, cat.name)
                                }
                            }
                        }
                    }

                    // Crisp Vertical Divider between Categories & Channels
                    Box(modifier = Modifier.width(1.dp).fillMaxHeight().background(GoldPalette.GoldHairline))

                    // Column 2: Channels beside Categories (Long-Hold & Drag Up/Down to Reorder!)
                    if (displayedChannels.isEmpty()) {
                        Box(
                            modifier = Modifier.weight(0.57f).fillMaxHeight(),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = if (state.activePlaylist == null) "Load playlist first" else "No channels",
                                color = GoldPalette.TextMuted,
                                fontSize = 13.sp
                            )
                        }
                    } else {
                        LazyColumn(
                            state = chanListState,
                            userScrollEnabled = !chanDragState.isDragging(),
                            modifier = Modifier
                                .weight(0.57f)
                                .fillMaxHeight()
                                .background(Color(0xFF110E09))
                                .lazyDragReorderContainer(
                                    listState = chanListState,
                                    dragState = chanDragState,
                                    items = visibleChannels,
                                    itemKey = { "ch_${it.id}" },
                                    isDraggableKey = { key -> key is String && key.startsWith("ch_") },
                                    onCommitOrder = { reordered ->
                                        controller.saveCustomChannelOrder(selectedCategory, reordered.map { it.id })
                                    }
                                )
                        ) {
                            items(
                                items = displayedChannels,
                                key = { "ch_${it.id}" },
                                contentType = { "live_channel" }
                            ) { ch ->
                                val rowKey = "ch_${ch.id}"
                                val isGrabbed = grabbedChannelId == ch.id
                                val dragging = chanDragState.draggingKey == rowKey || isGrabbed
                                val isPlayingThis = activeChannel?.id == ch.id
                                val isFav = favKeys.contains("live_${ch.id}")
                                val itemMod = if (chanDragState.draggingKey == rowKey) {
                                    Modifier
                                        .zIndex(2f)
                                        .graphicsLayer {
                                            translationY = chanDragState.translationYFor(rowKey, chanListState)
                                            scaleX = 1.03f
                                            scaleY = 1.03f
                                        }
                                } else {
                                    Modifier
                                        .animateItem(fadeInSpec = null, fadeOutSpec = null)
                                        .onPreviewKeyEvent { ev ->
                                            if (isGrabbed) {
                                                if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp) {
                                                    val list = grabbedChannels?.toMutableList() ?: return@onPreviewKeyEvent true
                                                    val idx = list.indexOfFirst { it.id == ch.id }
                                                    if (idx > 0) {
                                                        val moved = list.removeAt(idx)
                                                        list.add(idx - 1, moved)
                                                        grabbedChannels = list
                                                    }
                                                    return@onPreviewKeyEvent true
                                                }
                                                if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionDown) {
                                                    val list = grabbedChannels?.toMutableList() ?: return@onPreviewKeyEvent true
                                                    val idx = list.indexOfFirst { it.id == ch.id }
                                                    if (idx in 0 until list.lastIndex) {
                                                        val moved = list.removeAt(idx)
                                                        list.add(idx + 1, moved)
                                                        grabbedChannels = list
                                                    }
                                                    return@onPreviewKeyEvent true
                                                }
                                                if (ev.type == KeyEventType.KeyUp &&
                                                    (ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter)
                                                ) {
                                                    commitGrabbedChannel()
                                                    return@onPreviewKeyEvent true
                                                }
                                            }
                                            false
                                        }
                                }
                                LiveChannelRow(
                                    channel = ch,
                                    isActive = isPlayingThis,
                                    isFav = isFav,
                                    isDragging = dragging,
                                    modifier = itemMod,
                                    onClick = {
                                        if (isGrabbed) {
                                            commitGrabbedChannel()
                                        } else if (remoteMoveMode) {
                                            grabbedCatId = null
                                            grabbedCats = null
                                            grabbedChannelId = ch.id
                                            grabbedChannels = displayedChannels.toList()
                                        } else if (isPlayingThis) {
                                            controller.openLiveChannel(ch, visibleChannels)
                                        } else {
                                            controller.loadChannelEpg(ch)
                                        }
                                    },
                                    onToggleFavorite = {
                                        controller.toggleFavorite(
                                            FavoriteEntry(
                                                key = "live_${ch.id}",
                                                section = MediaSection.LIVE,
                                                title = ch.name,
                                                streamUrl = ch.streamUrl,
                                                posterUrl = ch.logoUrl,
                                                itemId = ch.id
                                            )
                                        )
                                    }
                                )
                            }
                        }
                    }
                }
            }

            // Vertical hairline separating Left List Area and Right Video Area
            Box(modifier = Modifier.width(1.dp).fillMaxHeight().background(GoldPalette.GoldHairline))

            // RIGHT HALF: Top 16:9 Player + Downside India-Time EPG & Catchup Panel
            Column(
                modifier = Modifier
                    .weight(0.96f)
                    .fillMaxHeight()
                    .background(Color(0xFF100D08))
            ) {
                // Top-Right Measured 16:9 Slot (Video overlay sits cleanly above this exact rectangle & expands inline to fullscreen!)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 8.dp, vertical = 6.dp)
                        .aspectRatio(16f / 9f)
                        .onGloballyPositioned { coords ->
                            slotWindowPos = coords.positionInWindow()
                            slotSizePx = coords.size
                        }
                )

                // Crisp Metallic Divider
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 10.dp, vertical = 4.dp)
                        .height(1.5.dp)
                        .background(GoldPalette.GoldMetallicBrush)
                )

                // DOWNSIDE OF PLAYER: Active Channel Info + IST Clock + India-Time EPG Guide
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .padding(horizontal = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    if (activeChannel != null) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = "${activeChannel.num}. ${activeChannel.name}",
                                color = GoldPalette.GoldBright,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Bold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = IstTimeHelper.formatCurrentIstClock(pSettings.use24HourTime),
                                color = GoldPalette.GoldPrimary,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier
                                    .background(Color(0xFF1A1408), RoundedCornerShape(6.dp))
                                    .border(0.7.dp, GoldPalette.GoldHairline, RoundedCornerShape(6.dp))
                                    .padding(horizontal = 7.dp, vertical = 2.dp)
                            )
                        }

                        val epgListToShow = upcomingEpg.ifEmpty { state.epgPrograms }
                        Text(
                            text = "INDIA TIME EPG GUIDE (${epgListToShow.size})",
                            color = GoldPalette.GoldPrimary,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = 0.8.sp
                        )

                        if (state.isLoadingEpg) {
                            Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.CenterStart) {
                                Text("Loading India-Time EPG...", color = GoldPalette.GoldPrimary, fontSize = 12.sp)
                            }
                        } else if (epgListToShow.isEmpty()) {
                            Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.CenterStart) {
                                Text("No EPG schedule returned for this channel", color = GoldPalette.TextMuted, fontSize = 12.sp)
                            }
                        } else {
                            LazyColumn(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                items(epgListToShow.take(16)) { prog ->
                                    val isLiveNow = IstTimeHelper.isNowPlaying(prog, nowEpochSec)
                                    val startLabel = IstTimeHelper.formatIstTime(prog.startEpoch, prog.start, pSettings.use24HourTime)
                                    val stopLabel = IstTimeHelper.formatIstTime(prog.stopEpoch, prog.end, pSettings.use24HourTime)
                                    val timeRange = if (stopLabel.isNotBlank()) "$startLabel - $stopLabel" else startLabel

                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .background(
                                                if (isLiveNow) Color(0xFF221909) else Color(0x88110D07),
                                                RoundedCornerShape(7.dp)
                                            )
                                            .border(
                                                0.7.dp,
                                                if (isLiveNow) GoldPalette.GoldBright else GoldPalette.GoldHairline,
                                                RoundedCornerShape(7.dp)
                                            )
                                            .padding(horizontal = 9.dp, vertical = 5.dp),
                                        verticalArrangement = Arrangement.spacedBy(3.dp)
                                    ) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            if (isLiveNow) {
                                                Text(
                                                    text = "NOW",
                                                    color = GoldPalette.TextOnGold,
                                                    fontSize = 9.sp,
                                                    fontWeight = FontWeight.ExtraBold,
                                                    modifier = Modifier
                                                        .background(GoldPalette.GoldSelectedPillBrush, RoundedCornerShape(4.dp))
                                                        .padding(horizontal = 5.dp, vertical = 1.dp)
                                                )
                                            }
                                            Text(
                                                text = timeRange,
                                                color = GoldPalette.GoldPrimary,
                                                fontSize = 11.sp,
                                                fontWeight = FontWeight.Bold
                                            )
                                            Text(
                                                text = prog.title,
                                                color = GoldPalette.TextGoldLight,
                                                fontSize = 12.sp,
                                                fontWeight = if (isLiveNow) FontWeight.Bold else FontWeight.Medium,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f)
                                            )
                                        }
                                        if (isLiveNow) {
                                            val progress = IstTimeHelper.programProgress(prog, nowEpochSec)
                                            Box(
                                                modifier = Modifier
                                                    .fillMaxWidth()
                                                    .height(3.dp)
                                                    .clip(RoundedCornerShape(2.dp))
                                                    .background(GoldPalette.GoldHairline)
                                            ) {
                                                Box(
                                                    modifier = Modifier
                                                        .fillMaxHeight()
                                                        .fillMaxWidth(progress)
                                                        .background(GoldPalette.GoldSelectedPillBrush)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }

                // Bottom Right Action Row: Favorite + "Live Tv Search"
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (activeChannel != null) {
                            GoldFocusableSurface(
                                onClick = {
                                    controller.toggleFavorite(
                                        FavoriteEntry(
                                            key = "live_${activeChannel.id}",
                                            section = MediaSection.LIVE,
                                            title = activeChannel.name,
                                            streamUrl = activeChannel.streamUrl,
                                            posterUrl = activeChannel.logoUrl,
                                            itemId = activeChannel.id
                                        )
                                    )
                                },
                                shape = RoundedCornerShape(7.dp),
                                backgroundBrush = if (previewIsFav) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Icon(
                                        imageVector = if (previewIsFav) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                                        contentDescription = "Favorite",
                                        tint = if (previewIsFav) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                        modifier = Modifier.size(15.dp)
                                    )
                                    Spacer(Modifier.width(5.dp))
                                    Text(
                                        text = if (previewIsFav) "Favorited" else "Favorite",
                                        color = if (previewIsFav) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }
                        }
                    }

                    GoldFocusableSurface(
                        onClick = {
                            showSearchBar = !showSearchBar
                            if (showSearchBar) {
                                try {
                                    searchFocusRequester.requestFocus()
                                } catch (_: Exception) {
                                }
                            }
                        },
                        shape = RoundedCornerShape(8.dp),
                        backgroundBrush = GoldPalette.GoldTileBrush
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(Icons.Rounded.Search, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(15.dp))
                            Spacer(Modifier.width(5.dp))
                            Text("Live Tv Search", color = GoldPalette.GoldBright, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
        }

        // Bottom Helper Footer
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color(0xFF070608))
                .border(0.5.dp, GoldPalette.GoldHairline)
                .padding(horizontal = 14.dp, vertical = 5.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "Hold & Drag Up/Down to Reorder Categories & Channels (Auto-Saved)",
                color = GoldPalette.TextMuted,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            Spacer(Modifier.width(10.dp))
            Text(
                text = "Bindaas Bro Player • Gold",
                color = GoldPalette.GoldPrimary,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1
            )
        }
        }

        // Permanent Single Video Surface Slot: seamlessly anchors inside 16:9 slot or expands 100% inline fullscreen with ZERO reload!
        val relSlotOffset = IntOffset(
            x = (slotWindowPos.x - outerWindowPos.x).roundToInt(),
            y = (slotWindowPos.y - outerWindowPos.y).roundToInt()
        )
        val videoBoxModifier = when {
            isFullscreen -> Modifier
                .fillMaxSize()
                .zIndex(8f)
                .background(Color.Black)
            slotSizePx.width > 0 && slotSizePx.height > 0 -> Modifier
                .offset { relSlotOffset }
                .size(
                    width = with(density) { slotSizePx.width.toDp() },
                    height = with(density) { slotSizePx.height.toDp() }
                )
                .zIndex(4f)
                .clip(RoundedCornerShape(12.dp))
                .background(Color.Black)
                .border(1.2.dp, GoldPalette.GoldPrimary.copy(alpha = 0.65f), RoundedCornerShape(12.dp))
            else -> Modifier.size(0.dp)
        }

        Box(modifier = videoBoxModifier) {
            if (previewUrl.isNotBlank()) {
                AndroidView(
                    factory = { ctx ->
                        PlayerView(ctx).apply {
                            player = previewPlayer
                            useController = false
                            resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                            keepScreenOn = true
                            attachedPreviewView = this
                        }
                    },
                    update = { pv ->
                        attachedPreviewView = pv
                        if (pv.player !== previewPlayer) {
                            pv.player = previewPlayer
                        }
                        pv.resizeMode = if (isFullscreen) {
                            when (aspectMode) {
                                1 -> AspectRatioFrameLayout.RESIZE_MODE_FILL
                                2 -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                                else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
                            }
                        } else {
                            AspectRatioFrameLayout.RESIZE_MODE_FIT
                        }
                    },
                    onRelease = { pv ->
                        if (pv.player === previewPlayer) pv.player = null
                        if (attachedPreviewView === pv) attachedPreviewView = null
                    },
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text("Select a channel to watch live", color = GoldPalette.TextMuted, fontSize = 13.sp)
                }
            }

            if (isFullscreen) {
                val activeCh = activeChannel
                val qIdx = activeCh?.let { ch -> activeFullscreenQueue.indexOfFirst { it.id == ch.id } }?.coerceAtLeast(0) ?: 0
                val altUrl = alternateFormatUrl(previewUrl)
                FullscreenPlayerHudOverlay(
                    title = activeCh?.name ?: "Live TV",
                    subtitle = activeCh?.categoryName ?: "Live Stream",
                    isLive = true,
                    favKey = activeCh?.let { "live_${it.id}" } ?: "live_preview",
                    streamUrl = previewUrl,
                    posterUrl = activeCh?.logoUrl ?: "",
                    section = MediaSection.LIVE,
                    channelQueue = activeFullscreenQueue,
                    currentQueueIndex = qIdx,
                    exoPlayer = previewPlayer,
                    isBuffering = previewBuffering,
                    isPlaying = previewPlaying,
                    errorText = previewError,
                    hasFallback = altUrl.isNotBlank(),
                    positionMs = 0L,
                    durationMs = 0L,
                    aspectMode = aspectMode,
                    onToggleAspect = { aspectMode = (aspectMode + 1) % 3 },
                    canPip = canPip,
                    isInPip = isInPip,
                    onEnterPip = onEnterPip,
                    onZapChannel = { delta -> zapLiveChannel(delta) },
                    onSeekTo = {},
                    onRetry = {
                        previewError = ""
                        previewBuffering = true
                        previewPlayer.prepare()
                        previewPlayer.playWhenReady = true
                    },
                    onSwitchFormat = {
                        if (altUrl.isNotBlank()) {
                            previewError = ""
                            previewUrl = altUrl
                        }
                    },
                    onExitFullscreen = { controller.setLiveFullscreen(false) },
                    state = state,
                    controller = controller
                )
            } else {
                if (previewError.isNotBlank()) {
                    val altUrl = alternateFormatUrl(previewUrl)
                    GoldNoSignalOverlay(
                        channelTitle = activeChannel?.name ?: "",
                        detailText = previewError,
                        hasFallback = altUrl.isNotBlank(),
                        compactMode = true,
                        onRetry = {
                            previewError = ""
                            previewBuffering = true
                            previewPlayer.prepare()
                            previewPlayer.playWhenReady = true
                        },
                        onSwitchFormat = {
                            if (altUrl.isNotBlank()) {
                                previewError = ""
                                previewUrl = altUrl
                            }
                        }
                    )
                } else {
                    if (previewBuffering) {
                        CircularProgressIndicator(
                            color = GoldPalette.GoldBright,
                            strokeWidth = 2.5.dp,
                            modifier = Modifier.align(Alignment.Center).size(32.dp)
                        )
                    }
                    if (activeChannel != null) {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .clickable { controller.openLiveChannel(activeChannel, activeFullscreenQueue) }
                        )
                        GoldFocusableSurface(
                            onClick = { controller.openLiveChannel(activeChannel, activeFullscreenQueue) },
                            shape = RoundedCornerShape(6.dp),
                            backgroundBrush = Brush.linearGradient(listOf(Color(0xAA000000), Color(0xAA1A1408))),
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .padding(8.dp)
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 9.dp, vertical = 5.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(Icons.Rounded.Fullscreen, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("Fullscreen", color = GoldPalette.GoldBright, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LiveCategoryRow(
    label: String,
    count: Int,
    selected: Boolean,
    isDragging: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .onFocusChanged { focused = it.isFocused || it.hasFocus }
            .then(
                if (isDragging) Modifier.border(1.5.dp, GoldPalette.GoldBright, RoundedCornerShape(6.dp))
                else Modifier
            )
            .background(
                when {
                    isDragging -> Brush.horizontalGradient(listOf(Color(0xFF4A340B), Color(0xFF291D06)))
                    focused -> SelectedRowBrush
                    selected -> SolidColor(Color(0xFF1F1709))
                    else -> SolidColor(Color.Transparent)
                }
            )
            .clickable(onClick = onClick)
            .padding(vertical = 9.dp, horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        if (isDragging) {
            Icon(
                imageVector = Icons.Rounded.DragIndicator,
                contentDescription = "Moving",
                tint = GoldPalette.GoldBright,
                modifier = Modifier.padding(end = 5.dp).size(15.dp)
            )
        }
        Text(
            text = label,
            color = when {
                focused || isDragging -> GoldPalette.GoldBright
                selected -> GoldPalette.GoldBright
                else -> GoldPalette.TextGoldLight
            },
            fontSize = 12.sp,
            fontWeight = if (selected || focused || isDragging) FontWeight.Bold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Spacer(Modifier.width(6.dp))
        Text(
            text = count.toString(),
            color = if (selected || focused) GoldPalette.GoldBright else GoldPalette.TextMuted,
            fontSize = 12.sp,
            fontWeight = if (selected || focused) FontWeight.Bold else FontWeight.Normal
        )
        if (selected || focused) {
            Spacer(Modifier.width(6.dp))
            Box(
                modifier = Modifier
                    .width(3.dp)
                    .height(16.dp)
                    .background(GoldPalette.GoldBright, RoundedCornerShape(2.dp))
            )
        }
    }
}

@Composable
private fun LiveChannelRow(
    channel: LiveChannel,
    isActive: Boolean,
    isFav: Boolean,
    isDragging: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
    onToggleFavorite: () -> Unit
) {
    val context = LocalContext.current
    var focused by remember { mutableStateOf(false) }
    var longPressHandled by remember { mutableStateOf(false) }
    val logoReq = remember(channel.logoUrl) {
        if (channel.logoUrl.isBlank()) null
        else ImageRequest.Builder(context)
            .data(channel.logoUrl)
            .size(84, 84)
            .precision(Precision.INEXACT)
            .memoryCacheKey("logo_${channel.id}_${channel.logoUrl.hashCode()}")
            .diskCacheKey("logo_${channel.id}_${channel.logoUrl.hashCode()}")
            .crossfade(100)
            .build()
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .onFocusChanged { focused = it.isFocused || it.hasFocus }
            .onPreviewKeyEvent { ev ->
                val isOk = ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter
                if (isOk && ev.type == KeyEventType.KeyDown && ev.nativeKeyEvent.repeatCount >= 4 && !longPressHandled) {
                    longPressHandled = true
                    onToggleFavorite()
                    return@onPreviewKeyEvent true
                }
                if (isOk && ev.type == KeyEventType.KeyUp && longPressHandled) {
                    longPressHandled = false
                    return@onPreviewKeyEvent true
                }
                false
            }
            .then(
                if (isDragging) Modifier.border(1.5.dp, GoldPalette.GoldBright, RoundedCornerShape(6.dp))
                else Modifier
            )
            .background(
                when {
                    isDragging -> Brush.horizontalGradient(listOf(Color(0xFF4A340B), Color(0xFF291D06)))
                    focused -> SelectedRowBrush
                    isActive -> SolidColor(Color(0xFF221A0B))
                    else -> SolidColor(Color.Transparent)
                }
            )
            .clickable(onClick = onClick)
            .padding(vertical = 8.dp, horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (isDragging) {
            Icon(
                imageVector = Icons.Rounded.DragIndicator,
                contentDescription = "Moving",
                tint = GoldPalette.GoldBright,
                modifier = Modifier.padding(end = 4.dp).size(15.dp)
            )
        }
        Text(
            text = channel.num.toString(),
            color = if (isActive || focused) GoldPalette.GoldBright else GoldPalette.TextMuted,
            fontSize = 12.sp,
            fontWeight = if (isActive) FontWeight.Bold else FontWeight.Normal,
            modifier = Modifier.width(34.dp)
        )

        Box(
            modifier = Modifier
                .size(26.dp)
                .clip(RoundedCornerShape(4.dp))
                .background(Color(0xFF0A0805))
                .border(0.6.dp, GoldPalette.GoldHairline, RoundedCornerShape(4.dp)),
            contentAlignment = Alignment.Center
        ) {
            Text("B", color = GoldPalette.GoldPrimary.copy(alpha = 0.72f), fontSize = 11.sp, fontWeight = FontWeight.ExtraBold)
            if (logoReq != null) {
                AsyncImage(
                    model = logoReq,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize().padding(2.dp)
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        Text(
            text = channel.name,
            color = if (isActive || focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
            fontSize = 13.sp,
            fontWeight = if (isActive || focused) FontWeight.Bold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        if (channel.tvArchive) {
            Icon(
                imageVector = Icons.Rounded.History,
                contentDescription = "Catchup Available",
                tint = GoldPalette.GoldPrimary,
                modifier = Modifier.padding(end = 4.dp).size(13.dp)
            )
        }

        Box(
            modifier = Modifier
                .size(26.dp)
                .focusProperties { canFocus = false }
                .clickable(onClick = onToggleFavorite),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = if (isFav) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                contentDescription = "Favorite",
                tint = if (isFav) GoldPalette.GoldBright else GoldPalette.TextMuted,
                modifier = Modifier.size(14.dp)
            )
        }

        if (isActive) {
            Icon(
                imageVector = Icons.Rounded.Sensors,
                contentDescription = "Playing",
                tint = GoldPalette.GoldBright,
                modifier = Modifier.padding(start = 3.dp).size(16.dp)
            )
        }
    }
}
