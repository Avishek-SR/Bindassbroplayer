package com.bindaas.broplayer.ui

import android.app.Activity
import android.content.Context
import android.media.AudioManager
import android.provider.Settings
import android.view.WindowManager
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.List
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.AspectRatio
import androidx.compose.material.icons.rounded.Audiotrack
import androidx.compose.material.icons.rounded.Brightness6
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Forward10
import androidx.compose.material.icons.rounded.HighQuality
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PictureInPictureAlt
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Replay10
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.Subtitles
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.WifiOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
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
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.exoplayer.ExoPlayer
import com.bindaas.broplayer.data.FavoriteEntry
import com.bindaas.broplayer.data.IstTimeHelper
import com.bindaas.broplayer.data.LiveChannel
import com.bindaas.broplayer.data.MediaSection
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

data class AudioTrackOption(
    val displayTitle: String,
    val subtitle: String,
    val group: Tracks.Group,
    val trackIndex: Int,
    val isSelected: Boolean,
    val isSupported: Boolean
)

data class VideoQualityOption(
    val displayTitle: String,
    val subtitle: String,
    val group: Tracks.Group,
    val trackIndex: Int,
    val height: Int,
    val bitrate: Int,
    val isSelected: Boolean,
    val isSupported: Boolean
)

enum class GestureOverlayKind {
    NONE,
    BRIGHTNESS,
    VOLUME
}

private val NoSignalBgBrush = Brush.radialGradient(
    colors = listOf(Color(0xFF281D0A), Color(0xFF0E0B07), Color(0xFF050407))
)

@Composable
fun GoldNoSignalOverlay(
    channelTitle: String = "",
    detailText: String = "",
    hasFallback: Boolean = false,
    compactMode: Boolean = false,
    onRetry: () -> Unit,
    onSwitchFormat: (() -> Unit)? = null,
    onBack: (() -> Unit)? = null,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(NoSignalBgBrush)
            .padding(if (compactMode) 12.dp else 24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .clip(RoundedCornerShape(if (compactMode) 12.dp else 18.dp))
                .background(Color(0xDC110D07))
                .border(
                    width = if (compactMode) 1.dp else 1.5.dp,
                    brush = GoldPalette.GoldMetallicBrush,
                    shape = RoundedCornerShape(if (compactMode) 12.dp else 18.dp)
                )
                .padding(
                    horizontal = if (compactMode) 16.dp else 28.dp,
                    vertical = if (compactMode) 12.dp else 22.dp
                ),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(if (compactMode) 6.dp else 10.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(if (compactMode) 36.dp else 56.dp)
                    .clip(CircleShape)
                    .background(Brush.linearGradient(listOf(Color(0xFF34250A), Color(0xFF140F06))))
                    .border(1.2.dp, GoldPalette.GoldBright.copy(alpha = 0.85f), CircleShape),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.WifiOff,
                    contentDescription = "No Signal",
                    tint = GoldPalette.GoldBright,
                    modifier = Modifier.size(if (compactMode) 20.dp else 30.dp)
                )
            }

            Text(
                text = "NO SIGNAL",
                color = GoldPalette.GoldBright,
                fontSize = if (compactMode) 14.sp else 22.sp,
                fontWeight = FontWeight.ExtraBold,
                letterSpacing = 2.6.sp
            )

            if (channelTitle.isNotBlank() && !compactMode) {
                Text(
                    text = channelTitle,
                    color = GoldPalette.TextGoldLight,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Center
                )
            }

            Text(
                text = detailText.ifBlank { "Stream offline or unreachable right now" },
                color = GoldPalette.TextMuted,
                fontSize = if (compactMode) 10.sp else 12.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center
            )

            Row(
                horizontalArrangement = Arrangement.spacedBy(if (compactMode) 8.dp else 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                GoldFocusableSurface(
                    onClick = onRetry,
                    shape = RoundedCornerShape(18.dp),
                    backgroundBrush = GoldPalette.GoldSelectedPillBrush
                ) {
                    Row(
                        modifier = Modifier.padding(
                            horizontal = if (compactMode) 12.dp else 16.dp,
                            vertical = if (compactMode) 6.dp else 9.dp
                        ),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            Icons.Rounded.Refresh,
                            contentDescription = "Retry",
                            tint = GoldPalette.TextOnGold,
                            modifier = Modifier.size(if (compactMode) 14.dp else 17.dp)
                        )
                        Spacer(Modifier.width(5.dp))
                        Text(
                            text = "Retry",
                            color = GoldPalette.TextOnGold,
                            fontWeight = FontWeight.Bold,
                            fontSize = if (compactMode) 11.sp else 13.sp
                        )
                    }
                }

                if (hasFallback && onSwitchFormat != null) {
                    GoldFocusableSurface(
                        onClick = onSwitchFormat,
                        shape = RoundedCornerShape(18.dp),
                        backgroundBrush = GoldPalette.GoldHeroTileBrush
                    ) {
                        Row(
                            modifier = Modifier.padding(
                                horizontal = if (compactMode) 10.dp else 14.dp,
                                vertical = if (compactMode) 6.dp else 9.dp
                            ),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(
                                Icons.Rounded.SwapHoriz,
                                contentDescription = "Switch Format",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.size(if (compactMode) 14.dp else 17.dp)
                            )
                            Spacer(Modifier.width(4.dp))
                            Text(
                                text = ".ts / .m3u8",
                                color = GoldPalette.GoldBright,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = if (compactMode) 10.sp else 12.sp
                            )
                        }
                    }
                }

                if (onBack != null && !compactMode) {
                    GoldFocusableSurface(
                        onClick = onBack,
                        shape = RoundedCornerShape(18.dp)
                    ) {
                        Text(
                            text = "Back",
                            color = GoldPalette.TextGoldLight,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun FullscreenPlayerHudOverlay(
    title: String,
    subtitle: String,
    isLive: Boolean,
    favKey: String,
    streamUrl: String,
    posterUrl: String,
    section: MediaSection,
    channelQueue: List<LiveChannel>,
    currentQueueIndex: Int,
    exoPlayer: ExoPlayer,
    isBuffering: Boolean,
    isPlaying: Boolean,
    errorText: String,
    hasFallback: Boolean,
    positionMs: Long,
    durationMs: Long,
    aspectMode: Int,
    onToggleAspect: () -> Unit,
    canPip: Boolean,
    isInPip: Boolean,
    onEnterPip: () -> Unit,
    onZapChannel: (Int) -> Unit,
    onSeekTo: (Long) -> Unit,
    onRetry: () -> Unit,
    onSwitchFormat: () -> Unit,
    onExitFullscreen: () -> Unit,
    state: BindaasUiState,
    controller: PlayerController
) {
    val context = LocalContext.current
    val activity = context as? Activity
    val audioManager = remember(context) { context.getSystemService(Context.AUDIO_SERVICE) as AudioManager }
    val maxVolume = remember(audioManager) { audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1) }

    var showControls by remember { mutableStateOf(true) }
    var showChannelDrawer by remember { mutableStateOf(false) }
    var showAudioPicker by remember { mutableStateOf(false) }
    var showQualityPicker by remember { mutableStateOf(false) }
    var audioTracks by remember { mutableStateOf(extractAudioTracks(exoPlayer.currentTracks)) }
    var videoQualities by remember { mutableStateOf(extractVideoQualities(exoPlayer.currentTracks)) }
    var manualQualitySelected by remember {
        mutableStateOf(exoPlayer.trackSelectionParameters.overrides.keys.any { it.type == C.TRACK_TYPE_VIDEO })
    }
    var subtitlesActive by remember { mutableStateOf(state.settings.subtitlesEnabled) }
    var lastTapTrigger by remember { mutableLongStateOf(System.currentTimeMillis()) }

    DisposableEffect(exoPlayer) {
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_READY) {
                    audioTracks = extractAudioTracks(exoPlayer.currentTracks)
                    videoQualities = extractVideoQualities(exoPlayer.currentTracks)
                    manualQualitySelected = exoPlayer.trackSelectionParameters.overrides.keys.any { it.type == C.TRACK_TYPE_VIDEO }
                }
            }

            override fun onTracksChanged(tracks: Tracks) {
                audioTracks = extractAudioTracks(tracks)
                videoQualities = extractVideoQualities(tracks)
                manualQualitySelected = exoPlayer.trackSelectionParameters.overrides.keys.any { it.type == C.TRACK_TYPE_VIDEO }
            }
        }
        exoPlayer.addListener(listener)
        onDispose { exoPlayer.removeListener(listener) }
    }

    var containerSize by remember { mutableStateOf(IntSize(1, 1)) }
    var gestureKind by remember { mutableStateOf(GestureOverlayKind.NONE) }
    var gestureFraction by remember { mutableFloatStateOf(0.5f) }
    var brightnessLevel by remember {
        mutableFloatStateOf(
            run {
                val cur = activity?.window?.attributes?.screenBrightness ?: -1f
                if (cur in 0f..1f) cur
                else try {
                    Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
                } catch (_: Exception) {
                    0.5f
                }
            }.coerceIn(0.05f, 1f)
        )
    }
    var volumeFraction by remember {
        mutableFloatStateOf(audioManager.getStreamVolume(AudioManager.STREAM_MUSIC).toFloat() / maxVolume.toFloat())
    }

    // Apply brightness adjustment strictly during active fullscreen; revert to phone brightness on exit or PiP
    DisposableEffect(activity) {
        onDispose {
            activity?.window?.let { win ->
                val lp = win.attributes
                lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                win.attributes = lp
            }
        }
    }

    LaunchedEffect(isInPip, activity) {
        if (isInPip) {
            activity?.window?.let { win ->
                val lp = win.attributes
                lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                win.attributes = lp
            }
        }
    }

    // Auto-hide controls after 4.5s idle
    LaunchedEffect(showControls, showChannelDrawer, showAudioPicker, showQualityPicker, errorText, lastTapTrigger) {
        if (showControls && !showChannelDrawer && !showAudioPicker && !showQualityPicker && errorText.isEmpty()) {
            delay(4500L)
            showControls = false
        }
    }

    val isFav = state.favorites.any { it.key == favKey }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .onSizeChanged { containerSize = it }
    ) {
        // Dedicated vertical-swipe + tap overlay BELOW HUD buttons & ABOVE video surface
        if (!isInPip) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(containerSize, maxVolume) {
                        val slop = viewConfiguration.touchSlop
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            val startX = down.position.x
                            val isLeftHalf = startX < containerSize.width * 0.5f
                            var verticalLocked = false
                            var horizontalRejected = false
                            var totalDx = 0f
                            var totalDy = 0f

                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id } ?: event.changes.firstOrNull()
                                if (change == null || !change.pressed) break
                                val delta = change.positionChange()
                                totalDx += delta.x
                                totalDy += delta.y

                                if (!verticalLocked && !horizontalRejected) {
                                    if (abs(totalDx) > slop && abs(totalDx) > abs(totalDy) * 1.15f) {
                                        horizontalRejected = true
                                    } else if (abs(totalDy) > slop && abs(totalDy) > abs(totalDx) * 1.25f) {
                                        verticalLocked = true
                                        gestureKind = if (isLeftHalf) GestureOverlayKind.BRIGHTNESS else GestureOverlayKind.VOLUME
                                        gestureFraction = if (isLeftHalf) brightnessLevel else volumeFraction
                                    }
                                }

                                if (verticalLocked && abs(delta.y) > 0.01f) {
                                    change.consume()
                                    val h = containerSize.height.coerceAtLeast(200).toFloat()
                                    val pctDelta = -delta.y / (h * 0.60f)
                                    if (isLeftHalf) {
                                        brightnessLevel = (brightnessLevel + pctDelta).coerceIn(0.02f, 1.0f)
                                        gestureFraction = brightnessLevel
                                        activity?.window?.let { win ->
                                            val lp = win.attributes
                                            lp.screenBrightness = brightnessLevel
                                            win.attributes = lp
                                        }
                                    } else {
                                        volumeFraction = (volumeFraction + pctDelta).coerceIn(0f, 1f)
                                        gestureFraction = volumeFraction
                                        val step = (volumeFraction * maxVolume).roundToInt().coerceIn(0, maxVolume)
                                        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, step, 0)
                                    }
                                }
                            }

                            if (verticalLocked) {
                                gestureKind = GestureOverlayKind.NONE
                            } else if (!horizontalRejected && abs(totalDx) <= slop && abs(totalDy) <= slop) {
                                if (showAudioPicker) {
                                    showAudioPicker = false
                                } else if (showQualityPicker) {
                                    showQualityPicker = false
                                } else if (showChannelDrawer) {
                                    showChannelDrawer = false
                                } else {
                                    showControls = !showControls
                                    lastTapTrigger = System.currentTimeMillis()
                                }
                            }
                        }
                    }
            )
        }

        if (isBuffering && errorText.isEmpty()) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = GoldPalette.GoldBright, strokeWidth = 3.dp)
            }
        }

        // Brightness / Volume Swipe HUD
        if (!isInPip && gestureKind != GestureOverlayKind.NONE) {
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .background(Color(0xE0110D06), RoundedCornerShape(14.dp))
                    .border(1.4.dp, GoldPalette.GoldBright, RoundedCornerShape(14.dp))
                    .padding(horizontal = 24.dp, vertical = 14.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Icon(
                        imageVector = if (gestureKind == GestureOverlayKind.BRIGHTNESS) {
                            Icons.Rounded.Brightness6
                        } else {
                            Icons.AutoMirrored.Rounded.VolumeUp
                        },
                        contentDescription = null,
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(28.dp)
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            text = if (gestureKind == GestureOverlayKind.BRIGHTNESS) {
                                "Brightness ${(gestureFraction * 100).roundToInt()}%"
                            } else {
                                "Volume ${(gestureFraction * 100).roundToInt()}%"
                            },
                            color = GoldPalette.GoldBright,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Bold
                        )
                        Box(
                            modifier = Modifier
                                .width(150.dp)
                                .height(6.dp)
                                .clip(RoundedCornerShape(3.dp))
                                .background(GoldPalette.GoldHairline)
                        ) {
                            Box(
                                modifier = Modifier
                                    .fillMaxHeight()
                                    .fillMaxWidth(gestureFraction.coerceIn(0f, 1f))
                                    .background(GoldPalette.GoldSelectedPillBrush)
                            )
                        }
                    }
                }
            }
        }

        // Golden-Black NO SIGNAL Overlay on stream failure
        if (!isInPip && errorText.isNotEmpty()) {
            GoldNoSignalOverlay(
                channelTitle = title,
                detailText = errorText,
                hasFallback = hasFallback,
                compactMode = false,
                onRetry = onRetry,
                onSwitchFormat = onSwitchFormat,
                onBack = onExitFullscreen
            )
        }

        // Gold OSD HUD Overlay
        AnimatedVisibility(
            visible = !isInPip && showControls && errorText.isEmpty(),
            enter = fadeIn(tween(180)),
            exit = fadeOut(tween(180)),
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(
                                Color.Black.copy(alpha = 0.78f),
                                Color.Transparent,
                                Color.Black.copy(alpha = 0.85f)
                            )
                        )
                    )
                    .padding(18.dp)
            ) {
                // Top OSD Bar: Left Title anchored Top-Start, Compact Symbol Cluster anchored strictly Top-Right
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.TopCenter)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .fillMaxWidth(0.46f)
                    ) {
                        GoldFocusableSurface(onClick = onExitFullscreen, shape = RoundedCornerShape(8.dp)) {
                            Icon(
                                Icons.AutoMirrored.Rounded.ArrowBack,
                                contentDescription = "Back",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.padding(8.dp).size(22.dp)
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = title,
                                color = GoldPalette.GoldBright,
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Bold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                text = "$subtitle • Swipe L: Bright | R: Vol",
                                color = GoldPalette.TextMuted,
                                fontSize = 11.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }

                    // Strict Top-Right Control Cluster
                    Row(
                        modifier = Modifier
                            .align(Alignment.CenterEnd)
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        GoldFocusableSurface(
                            onClick = {
                                audioTracks = extractAudioTracks(exoPlayer.currentTracks)
                                showAudioPicker = !showAudioPicker
                                showQualityPicker = false
                                showChannelDrawer = false
                                lastTapTrigger = System.currentTimeMillis()
                            },
                            shape = RoundedCornerShape(10.dp),
                            backgroundBrush = if (showAudioPicker) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Audiotrack,
                                contentDescription = "Audio Tracks",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.padding(8.dp).size(19.dp)
                            )
                        }

                        GoldFocusableSurface(
                            onClick = {
                                videoQualities = extractVideoQualities(exoPlayer.currentTracks)
                                manualQualitySelected = exoPlayer.trackSelectionParameters.overrides.keys.any { it.type == C.TRACK_TYPE_VIDEO }
                                showQualityPicker = !showQualityPicker
                                showAudioPicker = false
                                showChannelDrawer = false
                                lastTapTrigger = System.currentTimeMillis()
                            },
                            shape = RoundedCornerShape(10.dp),
                            backgroundBrush = if (showQualityPicker || manualQualitySelected) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.HighQuality,
                                contentDescription = "Stream Quality",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.padding(8.dp).size(19.dp)
                            )
                        }

                        if (channelQueue.isNotEmpty()) {
                            GoldFocusableSurface(
                                onClick = {
                                    showChannelDrawer = !showChannelDrawer
                                    showAudioPicker = false
                                    showQualityPicker = false
                                },
                                shape = RoundedCornerShape(10.dp),
                                backgroundBrush = if (showChannelDrawer) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.List,
                                    contentDescription = "Channels",
                                    tint = GoldPalette.GoldBright,
                                    modifier = Modifier.padding(8.dp).size(19.dp)
                                )
                            }
                        }

                        if (!isLive) {
                            GoldFocusableSurface(
                                onClick = {
                                    subtitlesActive = !subtitlesActive
                                    exoPlayer.trackSelectionParameters = exoPlayer.trackSelectionParameters
                                        .buildUpon()
                                        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, !subtitlesActive)
                                        .build()
                                    lastTapTrigger = System.currentTimeMillis()
                                },
                                shape = RoundedCornerShape(10.dp),
                                backgroundBrush = if (subtitlesActive) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Subtitles,
                                    contentDescription = "Subtitles",
                                    tint = if (subtitlesActive) GoldPalette.GoldBright else GoldPalette.TextMuted,
                                    modifier = Modifier.padding(8.dp).size(19.dp)
                                )
                            }
                        }

                        if (canPip) {
                            GoldFocusableSurface(
                                onClick = onEnterPip,
                                shape = RoundedCornerShape(10.dp)
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 7.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Icon(Icons.Rounded.PictureInPictureAlt, "PiP", tint = GoldPalette.GoldBright, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(3.dp))
                                    Text("PiP", color = GoldPalette.TextGoldLight, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                                }
                            }
                        }

                        GoldFocusableSurface(
                            onClick = {
                                onToggleAspect()
                                lastTapTrigger = System.currentTimeMillis()
                            },
                            shape = RoundedCornerShape(10.dp)
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(Icons.Rounded.AspectRatio, "Fit", tint = GoldPalette.GoldBright, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(3.dp))
                                Text(listOf("Fit", "Fill", "Zoom")[aspectMode], color = GoldPalette.TextGoldLight, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                            }
                        }

                        GoldFocusableSurface(
                            onClick = {
                                controller.toggleFavorite(
                                    FavoriteEntry(
                                        key = favKey,
                                        section = section,
                                        title = title,
                                        streamUrl = streamUrl,
                                        posterUrl = posterUrl
                                    )
                                )
                            },
                            shape = RoundedCornerShape(10.dp),
                            backgroundBrush = if (isFav) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                        ) {
                            Icon(
                                imageVector = if (isFav) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                                contentDescription = "Favorite",
                                tint = GoldPalette.GoldBright,
                                modifier = Modifier.padding(8.dp).size(19.dp)
                            )
                        }
                    }
                }

                // Bottom Controls
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.BottomCenter),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    if (!isLive && durationMs > 0L) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(formatClock(positionMs), color = GoldPalette.GoldBright, fontSize = 12.sp)
                            Slider(
                                value = (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f),
                                onValueChange = { frac ->
                                    lastTapTrigger = System.currentTimeMillis()
                                    onSeekTo((frac * durationMs).toLong())
                                },
                                colors = SliderDefaults.colors(
                                    thumbColor = GoldPalette.GoldBright,
                                    activeTrackColor = GoldPalette.GoldPrimary,
                                    inactiveTrackColor = GoldPalette.GoldHairline
                                ),
                                modifier = Modifier.weight(1f)
                            )
                            Text(formatClock(durationMs), color = GoldPalette.TextMuted, fontSize = 12.sp)
                        }
                    } else {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.Start,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(modifier = Modifier.size(8.dp).background(GoldPalette.GoldBright, CircleShape))
                            Spacer(Modifier.width(8.dp))
                            Text("LIVE STREAM", color = GoldPalette.GoldBright, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = "• ${IstTimeHelper.formatCurrentIstClock(state.settings.use24HourTime)}",
                                color = GoldPalette.TextMuted,
                                fontSize = 11.sp
                            )
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        if (isLive && channelQueue.isNotEmpty()) {
                            GoldFocusableSurface(onClick = { onZapChannel(-1); lastTapTrigger = System.currentTimeMillis() }, shape = CircleShape) {
                                Icon(Icons.Rounded.SkipPrevious, null, tint = GoldPalette.GoldBright, modifier = Modifier.padding(10.dp).size(26.dp))
                            }
                            Spacer(Modifier.width(16.dp))
                        } else if (!isLive) {
                            GoldFocusableSurface(
                                onClick = {
                                    exoPlayer.seekTo((exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L))
                                    lastTapTrigger = System.currentTimeMillis()
                                },
                                shape = CircleShape
                            ) {
                                Icon(Icons.Rounded.Replay10, null, tint = GoldPalette.GoldBright, modifier = Modifier.padding(10.dp).size(26.dp))
                            }
                            Spacer(Modifier.width(16.dp))
                        }

                        GoldFocusableSurface(
                            onClick = {
                                lastTapTrigger = System.currentTimeMillis()
                                if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                            },
                            shape = CircleShape,
                            backgroundBrush = GoldPalette.GoldSelectedPillBrush
                        ) {
                            Icon(
                                imageVector = if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                contentDescription = "PlayPause",
                                tint = GoldPalette.TextOnGold,
                                modifier = Modifier.padding(12.dp).size(32.dp)
                            )
                        }

                        if (isLive && channelQueue.isNotEmpty()) {
                            Spacer(Modifier.width(16.dp))
                            GoldFocusableSurface(onClick = { onZapChannel(1); lastTapTrigger = System.currentTimeMillis() }, shape = CircleShape) {
                                Icon(Icons.Rounded.SkipNext, null, tint = GoldPalette.GoldBright, modifier = Modifier.padding(10.dp).size(26.dp))
                            }
                        } else if (!isLive) {
                            Spacer(Modifier.width(16.dp))
                            GoldFocusableSurface(
                                onClick = {
                                    exoPlayer.seekTo(exoPlayer.currentPosition + 10_000L)
                                    lastTapTrigger = System.currentTimeMillis()
                                },
                                shape = CircleShape
                            ) {
                                Icon(Icons.Rounded.Forward10, null, tint = GoldPalette.GoldBright, modifier = Modifier.padding(10.dp).size(26.dp))
                            }
                        }
                    }
                }
            }
        }

        // Slide-Out Audio Language Picker
        AnimatedVisibility(
            visible = !isInPip && showAudioPicker,
            enter = slideInHorizontally(initialOffsetX = { it }, animationSpec = tween(220)) + fadeIn(tween(180)),
            exit = slideOutHorizontally(targetOffsetX = { it }, animationSpec = tween(180)) + fadeOut(tween(150)),
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .fillMaxHeight()
                .width(310.dp)
        ) {
            val audioCloseFocus = remember { FocusRequester() }
            LaunchedEffect(Unit) {
                kotlinx.coroutines.delay(40L)
                runCatching { audioCloseFocus.requestFocus() }
            }
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xEE110D07))
                    .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.65f))
                    .focusGroup()
                    .padding(14.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("Audio Language", color = GoldPalette.GoldBright, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                    GoldFocusableSurface(onClick = { showAudioPicker = false }, focusRequester = audioCloseFocus, shape = RoundedCornerShape(6.dp)) {
                        Text("Close", color = GoldPalette.TextGoldLight, fontSize = 12.sp, modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp))
                    }
                }
                Spacer(Modifier.height(10.dp))

                GoldFocusableSurface(
                    onClick = {
                        exoPlayer.trackSelectionParameters = exoPlayer.trackSelectionParameters
                            .buildUpon()
                            .clearOverridesOfType(C.TRACK_TYPE_AUDIO)
                            .build()
                        showAudioPicker = false
                    },
                    shape = RoundedCornerShape(7.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(
                        text = "Auto (Stream Default)",
                        color = GoldPalette.GoldBright,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp)
                    )
                }

                Spacer(Modifier.height(8.dp))

                if (audioTracks.isEmpty()) {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Text("No alternate audio tracks detected in this stream", color = GoldPalette.TextMuted, fontSize = 12.sp)
                    }
                } else {
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        itemsIndexed(audioTracks) { _, trk ->
                            GoldFocusableSurface(
                                onClick = {
                                    exoPlayer.trackSelectionParameters = exoPlayer.trackSelectionParameters
                                        .buildUpon()
                                        .clearOverridesOfType(C.TRACK_TYPE_AUDIO)
                                        .addOverride(TrackSelectionOverride(trk.group.mediaTrackGroup, trk.trackIndex))
                                        .build()
                                    showAudioPicker = false
                                },
                                enabled = trk.isSupported,
                                shape = RoundedCornerShape(7.dp),
                                backgroundBrush = if (trk.isSelected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 12.dp, vertical = 9.dp),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = trk.displayTitle,
                                            color = if (trk.isSelected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1
                                        )
                                        if (trk.subtitle.isNotBlank()) {
                                            Text(
                                                text = trk.subtitle,
                                                color = if (trk.isSelected) GoldPalette.TextOnGold.copy(alpha = 0.8f) else GoldPalette.TextMuted,
                                                fontSize = 11.sp,
                                                maxLines = 1
                                            )
                                        }
                                    }
                                    if (trk.isSelected) {
                                        Icon(Icons.Rounded.Check, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(18.dp))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Slide-Out Server Stream Quality Picker
        AnimatedVisibility(
            visible = !isInPip && showQualityPicker,
            enter = slideInHorizontally(initialOffsetX = { it }, animationSpec = tween(220)) + fadeIn(tween(180)),
            exit = slideOutHorizontally(targetOffsetX = { it }, animationSpec = tween(180)) + fadeOut(tween(150)),
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .fillMaxHeight()
                .width(320.dp)
        ) {
            val qualCloseFocus = remember { FocusRequester() }
            LaunchedEffect(Unit) {
                kotlinx.coroutines.delay(40L)
                runCatching { qualCloseFocus.requestFocus() }
            }
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xEE110D07))
                    .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.65f))
                    .focusGroup()
                    .padding(14.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column {
                        Text("Stream Quality", color = GoldPalette.GoldBright, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                        Text("Server video resolutions & bitrates", color = GoldPalette.TextMuted, fontSize = 11.sp)
                    }
                    GoldFocusableSurface(onClick = { showQualityPicker = false }, focusRequester = qualCloseFocus, shape = RoundedCornerShape(6.dp)) {
                        Text("Close", color = GoldPalette.TextGoldLight, fontSize = 12.sp, modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp))
                    }
                }
                Spacer(Modifier.height(10.dp))

                GoldFocusableSurface(
                    onClick = {
                        exoPlayer.trackSelectionParameters = exoPlayer.trackSelectionParameters
                            .buildUpon()
                            .clearOverridesOfType(C.TRACK_TYPE_VIDEO)
                            .setMaxVideoSize(Int.MAX_VALUE, Int.MAX_VALUE)
                            .build()
                        manualQualitySelected = false
                        showQualityPicker = false
                    },
                    shape = RoundedCornerShape(7.dp),
                    backgroundBrush = if (!manualQualitySelected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 9.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "Auto (Best Server Adaptive)",
                                color = if (!manualQualitySelected) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold
                            )
                            Text(
                                text = "Automatically adapts to connection speed",
                                color = if (!manualQualitySelected) GoldPalette.TextOnGold.copy(alpha = 0.8f) else GoldPalette.TextMuted,
                                fontSize = 10.sp
                            )
                        }
                        if (!manualQualitySelected) {
                            Icon(Icons.Rounded.Check, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(18.dp))
                        }
                    }
                }

                Spacer(Modifier.height(8.dp))

                if (videoQualities.isEmpty()) {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Text("Loading server video track metadata...", color = GoldPalette.TextMuted, fontSize = 12.sp)
                    }
                } else {
                    if (videoQualities.size == 1) {
                        Text(
                            text = "Server provides a single source resolution for this stream:",
                            color = GoldPalette.TextMuted,
                            fontSize = 11.sp,
                            modifier = Modifier.padding(bottom = 6.dp)
                        )
                    }
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        itemsIndexed(videoQualities) { _, qOpt ->
                            val rowSelected = manualQualitySelected && qOpt.isSelected
                            GoldFocusableSurface(
                                onClick = {
                                    exoPlayer.trackSelectionParameters = exoPlayer.trackSelectionParameters
                                        .buildUpon()
                                        .clearOverridesOfType(C.TRACK_TYPE_VIDEO)
                                        .addOverride(TrackSelectionOverride(qOpt.group.mediaTrackGroup, qOpt.trackIndex))
                                        .build()
                                    manualQualitySelected = true
                                    videoQualities = extractVideoQualities(exoPlayer.currentTracks)
                                    showQualityPicker = false
                                },
                                enabled = qOpt.isSupported,
                                shape = RoundedCornerShape(7.dp),
                                backgroundBrush = if (rowSelected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 12.dp, vertical = 9.dp),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = qOpt.displayTitle,
                                            color = if (rowSelected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1
                                        )
                                        if (qOpt.subtitle.isNotBlank()) {
                                            Text(
                                                text = qOpt.subtitle,
                                                color = if (rowSelected) GoldPalette.TextOnGold.copy(alpha = 0.8f) else GoldPalette.TextMuted,
                                                fontSize = 11.sp,
                                                maxLines = 1
                                            )
                                        }
                                    }
                                    if (rowSelected || (videoQualities.size == 1 && qOpt.isSelected)) {
                                        Icon(
                                            imageVector = Icons.Rounded.Check,
                                            contentDescription = null,
                                            tint = if (rowSelected) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                                            modifier = Modifier.size(18.dp)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Slide-Out Quick Channel Zap Drawer
        AnimatedVisibility(
            visible = !isInPip && showChannelDrawer && channelQueue.isNotEmpty(),
            enter = slideInHorizontally(initialOffsetX = { -it }, animationSpec = tween(220)) + fadeIn(tween(180)),
            exit = slideOutHorizontally(targetOffsetX = { -it }, animationSpec = tween(180)) + fadeOut(tween(150)),
            modifier = Modifier
                .align(Alignment.CenterStart)
                .fillMaxHeight()
                .width(300.dp)
        ) {
            val chDrawerFocus = remember { FocusRequester() }
            LaunchedEffect(Unit) {
                kotlinx.coroutines.delay(40L)
                runCatching { chDrawerFocus.requestFocus() }
            }
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xEE110D07))
                    .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.6f))
                    .focusGroup()
                    .padding(12.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("Live Channels (${channelQueue.size})", color = GoldPalette.GoldBright, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                    GoldFocusableSurface(onClick = { showChannelDrawer = false }, focusRequester = chDrawerFocus, shape = RoundedCornerShape(6.dp)) {
                        Text("Close", color = GoldPalette.TextGoldLight, fontSize = 12.sp, modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp))
                    }
                }
                Spacer(Modifier.height(8.dp))
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    itemsIndexed(channelQueue, key = { idx, ch -> "${ch.id}_$idx" }) { idx, ch ->
                        val selected = idx == currentQueueIndex
                        GoldFocusableSurface(
                            onClick = {
                                onZapChannel(idx - currentQueueIndex)
                                showChannelDrawer = false
                            },
                            shape = RoundedCornerShape(6.dp),
                            backgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                        ) {
                            Text(
                                text = "${ch.num}. ${ch.name}",
                                color = if (selected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                fontSize = 13.sp,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

fun extractAudioTracks(tracks: Tracks): List<AudioTrackOption> {
    val result = ArrayList<AudioTrackOption>()
    var counter = 1
    for (group in tracks.groups) {
        if (group.type != C.TRACK_TYPE_AUDIO) continue
        for (i in 0 until group.length) {
            val fmt = group.getTrackFormat(i)
            val rawLang = fmt.language?.trim().orEmpty()
            val langName = if (rawLang.isNotBlank() && !rawLang.equals("und", true)) {
                val loc = Locale.forLanguageTag(rawLang)
                loc.displayLanguage.takeIf { it.isNotBlank() }?.replaceFirstChar { it.uppercase() } ?: rawLang.uppercase()
            } else {
                ""
            }
            val labelPart = fmt.label?.trim().orEmpty()
            val title = when {
                langName.isNotBlank() && labelPart.isNotBlank() && !labelPart.equals(langName, true) -> "$langName ($labelPart)"
                langName.isNotBlank() -> langName
                labelPart.isNotBlank() -> labelPart
                else -> "Audio Track $counter"
            }
            val chText = when (fmt.channelCount) {
                1 -> "Mono"
                2 -> "Stereo"
                6 -> "5.1"
                8 -> "7.1"
                else -> if (fmt.channelCount > 0) "${fmt.channelCount}ch" else ""
            }
            val codecText = fmt.sampleMimeType?.substringAfter('/')?.uppercase().orEmpty()
            val sub = listOfNotNull(
                chText.takeIf { it.isNotBlank() },
                codecText.takeIf { it.isNotBlank() }
            ).joinToString(" • ")

            result.add(
                AudioTrackOption(
                    displayTitle = title,
                    subtitle = sub,
                    group = group,
                    trackIndex = i,
                    isSelected = group.isTrackSelected(i),
                    isSupported = group.isTrackSupported(i)
                )
            )
            counter++
        }
    }
    return result
}

fun extractVideoQualities(tracks: Tracks): List<VideoQualityOption> {
    val result = ArrayList<VideoQualityOption>()
    var counter = 1
    for (group in tracks.groups) {
        if (group.type != C.TRACK_TYPE_VIDEO) continue
        for (i in 0 until group.length) {
            val fmt = group.getTrackFormat(i)
            val h = fmt.height
            val w = fmt.width
            val br = fmt.bitrate
            val fps = fmt.frameRate
            val title = when {
                h >= 2160 -> "4K • 2160p Ultra HD"
                h >= 1440 -> "2K • 1440p QHD"
                h >= 1080 -> "1080p Full HD"
                h >= 720 -> "720p HD"
                h > 0 -> "${h}p SD"
                br > 0 -> "${br / 1000} kbps"
                else -> "Video Stream $counter"
            }
            val resPart = if (w > 0 && h > 0) "${w}x${h}" else ""
            val brPart = when {
                br >= 1_000_000 -> String.format(Locale.US, "%.1f Mbps", br / 1_000_000.0)
                br > 0 -> "${br / 1000} kbps"
                else -> ""
            }
            val fpsPart = if (fps > 1f) "${fps.roundToInt()}fps" else ""
            val codecPart = fmt.sampleMimeType?.substringAfter('/')?.uppercase().orEmpty()
            val sub = listOfNotNull(
                resPart.takeIf { it.isNotBlank() },
                brPart.takeIf { it.isNotBlank() },
                fpsPart.takeIf { it.isNotBlank() },
                codecPart.takeIf { it.isNotBlank() }
            ).joinToString(" • ")

            result.add(
                VideoQualityOption(
                    displayTitle = title,
                    subtitle = sub,
                    group = group,
                    trackIndex = i,
                    height = h.coerceAtLeast(0),
                    bitrate = br.coerceAtLeast(0),
                    isSelected = group.isTrackSelected(i),
                    isSupported = group.isTrackSupported(i)
                )
            )
            counter++
        }
    }
    return result.sortedWith(
        compareByDescending<VideoQualityOption> { it.height }.thenByDescending { it.bitrate }
    )
}

fun formatClock(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    val h = totalSec / 3600L
    val m = (totalSec % 3600L) / 60L
    val s = totalSec % 60L
    return if (h > 0) String.format("%d:%02d:%02d", h, m, s) else String.format("%02d:%02d", m, s)
}
