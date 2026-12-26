package com.bindaas.broplayer.ui

import android.app.Activity
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.view.ViewGroup
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import androidx.media3.ui.SubtitleView
import com.bindaas.broplayer.data.PlaybackRequest
import kotlinx.coroutines.delay

@OptIn(UnstableApi::class)
@Composable
fun PlayerScreen(
    initialRequest: PlaybackRequest,
    state: BindaasUiState,
    controller: PlayerController,
    isInPip: Boolean = false,
    onEnterPip: () -> Unit = {},
    onPlaybackMetaChanged: (isPlaying: Boolean, isLive: Boolean) -> Unit = { _, _ -> },
    onExitPlayer: () -> Unit
) {
    val context = LocalContext.current
    val activity = context as? Activity
    val canPip = remember(context) {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    var activeReq by remember(initialRequest) { mutableStateOf(initialRequest) }
    var activeUrl by remember(initialRequest) { mutableStateOf(initialRequest.streamUrl) }
    var triedAutoFallback by remember(activeReq.key) { mutableStateOf(false) }
    var isBuffering by remember { mutableStateOf(true) }
    var isPlaying by remember { mutableStateOf(true) }
    var errorText by remember { mutableStateOf("") }
    var aspectMode by remember { mutableIntStateOf(state.settings.aspectMode.coerceIn(0, 2)) }
    var positionMs by remember { mutableLongStateOf(initialRequest.startPositionMs) }
    var durationMs by remember { mutableLongStateOf(0L) }
    var attachedPlayerView by remember { mutableStateOf<PlayerView?>(null) }

    LaunchedEffect(initialRequest.key) {
        if (initialRequest.isLive) {
            initialRequest.channelQueue.getOrNull(initialRequest.currentQueueIndex)?.let { ch ->
                controller.setSelectedLiveChannelId(ch.id)
            }
        }
    }

    val isSharedLive = remember(initialRequest.isLive, initialRequest.fromCatchup) {
        initialRequest.isLive && !initialRequest.fromCatchup
    }

    val exoPlayer = remember(controller, isSharedLive) {
        if (isSharedLive) {
            controller.acquireLivePlayer(state.settings)
        } else {
            val headers = LinkedHashMap<String, String>()
            if (state.settings.useOttHeaders || state.settings.userAgent.startsWith("OTTPlayer")) {
                headers["X-Requested-With"] = "com.ottplayermobile"
                headers["Referer"] = "https://ottplayer.tv/"
            }
            val httpFactory = DefaultHttpDataSource.Factory()
                .setUserAgent(state.settings.userAgent.ifBlank { "VLC/3.0.20 LibVLC/3.0.20" })
                .setAllowCrossProtocolRedirects(true)
                .setConnectTimeoutMs(15_000)
                .setReadTimeoutMs(20_000)
                .apply {
                    if (headers.isNotEmpty()) setDefaultRequestProperties(headers)
                }

            val dataSourceFactory = DefaultDataSource.Factory(context, httpFactory)

            val loadControl = DefaultLoadControl.Builder()
                .setBufferDurationsMs(4_000, 30_000, 1_200, 2_500)
                .build()

            ExoPlayer.Builder(context)
                .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
                .setLoadControl(loadControl)
                .build()
                .apply {
                    val trackBuilder = trackSelectionParameters.buildUpon()
                        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, !state.settings.subtitlesEnabled)
                    if (state.settings.preferredLanguage.isNotBlank()) {
                        trackBuilder.setPreferredAudioLanguage(state.settings.preferredLanguage)
                    }
                    if (state.settings.subtitleLanguage.isNotBlank()) {
                        trackBuilder.setPreferredTextLanguage(state.settings.subtitleLanguage)
                    }
                    trackSelectionParameters = trackBuilder.build()
                    playWhenReady = true
                }
        }
    }

    LaunchedEffect(activeUrl) {
        val currentlyLoaded = exoPlayer.currentMediaItem?.localConfiguration?.uri?.toString().orEmpty()
        val alreadyRunning = currentlyLoaded == activeUrl &&
            exoPlayer.playbackState != Player.STATE_IDLE &&
            exoPlayer.playbackState != Player.STATE_ENDED
        if (alreadyRunning) {
            errorText = ""
            isBuffering = exoPlayer.playbackState == Player.STATE_BUFFERING
            isPlaying = exoPlayer.isPlaying || exoPlayer.playWhenReady
            durationMs = exoPlayer.duration.coerceAtLeast(0L)
            exoPlayer.playWhenReady = true
        } else {
            errorText = ""
            isBuffering = true
            if (isSharedLive) controller.setSharedLiveUrl(activeUrl)
            val mediaItem = MediaItem.Builder().setUri(Uri.parse(activeUrl)).build()
            exoPlayer.setMediaItem(mediaItem)
            if (!activeReq.isLive && activeReq.startPositionMs > 5_000L) {
                exoPlayer.seekTo(activeReq.startPositionMs)
            }
            exoPlayer.prepare()
            exoPlayer.playWhenReady = true
        }
    }

    DisposableEffect(exoPlayer, isSharedLive) {
        isBuffering = exoPlayer.playbackState == Player.STATE_BUFFERING
        isPlaying = exoPlayer.isPlaying || exoPlayer.playWhenReady
        if (exoPlayer.playbackState == Player.STATE_READY) {
            durationMs = exoPlayer.duration.coerceAtLeast(0L)
        }
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) {
                    durationMs = exoPlayer.duration.coerceAtLeast(0L)
                    errorText = ""
                } else if (playbackState == Player.STATE_ENDED && activeReq.isLive) {
                    errorText = "Stream ended by server"
                }
            }

            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
            }

            override fun onPlayerError(error: PlaybackException) {
                if (!triedAutoFallback && activeReq.fallbackUrl.isNotBlank() && activeReq.fallbackUrl != activeUrl) {
                    triedAutoFallback = true
                    activeUrl = activeReq.fallbackUrl
                    return
                }
                isBuffering = false
                errorText = "Stream unreachable (${error.errorCodeName})"
            }
        }
        exoPlayer.addListener(listener)
        onDispose {
            controller.recordPlaybackProgress(
                activeReq,
                exoPlayer.currentPosition.coerceAtLeast(0L),
                exoPlayer.duration.coerceAtLeast(0L)
            )
            exoPlayer.removeListener(listener)
            attachedPlayerView?.let { pv ->
                if (pv.player === exoPlayer) pv.player = null
            }
            if (!isSharedLive) {
                exoPlayer.release()
            }
        }
    }

    LaunchedEffect(isPlaying, activeReq.isLive) {
        onPlaybackMetaChanged(isPlaying, activeReq.isLive)
    }

    LaunchedEffect(exoPlayer, isPlaying) {
        var tick = 0
        while (true) {
            positionMs = exoPlayer.currentPosition.coerceAtLeast(0L)
            durationMs = exoPlayer.duration.coerceAtLeast(0L)
            tick++
            if (isPlaying && positionMs > 3000L && tick % 15 == 0) {
                controller.recordPlaybackProgress(activeReq, positionMs, durationMs)
            }
            delay(1000L)
        }
    }

    fun zapChannel(delta: Int) {
        val q = activeReq.channelQueue
        if (q.isEmpty()) return
        val nextIdx = ((activeReq.currentQueueIndex + delta) % q.size + q.size) % q.size
        val nextCh = q[nextIdx]
        val nextAlt = when {
            nextCh.streamUrl.endsWith(".ts", true) -> nextCh.streamUrl.dropLast(3) + ".m3u8"
            nextCh.streamUrl.endsWith(".m3u8", true) -> nextCh.streamUrl.dropLast(5) + ".ts"
            else -> ""
        }
        activeReq = activeReq.copy(
            key = "live_${nextCh.id}",
            title = nextCh.name,
            subtitle = nextCh.categoryName,
            streamUrl = nextCh.streamUrl,
            fallbackUrl = nextAlt,
            posterUrl = nextCh.logoUrl,
            currentQueueIndex = nextIdx
        )
        activeUrl = nextCh.streamUrl
        controller.setSelectedLiveChannelId(nextCh.id)
        controller.loadChannelEpg(nextCh)
    }

    LaunchedEffect(controller, exoPlayer) {
        controller.pipCommands.collect { cmd ->
            when (cmd) {
                PipCommand.TogglePlayPause -> {
                    if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                }
                PipCommand.SeekBackward -> {
                    exoPlayer.seekTo((exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L))
                }
                PipCommand.SeekForward -> {
                    exoPlayer.seekTo(exoPlayer.currentPosition + 10_000L)
                }
                PipCommand.PrevChannel -> zapChannel(-1)
                PipCommand.NextChannel -> zapChannel(1)
            }
        }
    }

    val lifecycleOwner = activity as? LifecycleOwner
    DisposableEffect(lifecycleOwner, exoPlayer) {
        val owner = lifecycleOwner
        if (owner == null) {
            onDispose { }
        } else {
            val observer = LifecycleEventObserver { _, event ->
                if (event == Lifecycle.Event.ON_STOP) {
                    val inPipNow = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                        (activity?.isInPictureInPictureMode == true)
                    if (!inPipNow) {
                        controller.recordPlaybackProgress(
                            activeReq,
                            exoPlayer.currentPosition.coerceAtLeast(0L),
                            exoPlayer.duration.coerceAtLeast(0L)
                        )
                        exoPlayer.pause()
                    }
                }
            }
            owner.lifecycle.addObserver(observer)
            onDispose { owner.lifecycle.removeObserver(observer) }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .onPreviewKeyEvent { ev ->
                if (ev.type == KeyEventType.KeyDown) {
                    if (ev.key == Key.DirectionUp && activeReq.isLive && activeReq.channelQueue.isNotEmpty()) {
                        zapChannel(-1)
                        return@onPreviewKeyEvent true
                    }
                    if (ev.key == Key.DirectionDown && activeReq.isLive && activeReq.channelQueue.isNotEmpty()) {
                        zapChannel(1)
                        return@onPreviewKeyEvent true
                    }
                    if (ev.key == Key.DirectionLeft && !activeReq.isLive) {
                        exoPlayer.seekTo((exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L))
                        return@onPreviewKeyEvent true
                    }
                    if (ev.key == Key.DirectionRight && !activeReq.isLive) {
                        exoPlayer.seekTo(exoPlayer.currentPosition + 10_000L)
                        return@onPreviewKeyEvent true
                    }
                }
                false
            }
    ) {
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = false
                    layoutParams = ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                    keepScreenOn = true
                    attachedPlayerView = this
                }
            },
            update = { pv ->
                attachedPlayerView = pv
                if (pv.player !== exoPlayer) {
                    pv.player = exoPlayer
                }
                pv.resizeMode = when (aspectMode) {
                    1 -> AspectRatioFrameLayout.RESIZE_MODE_FILL
                    2 -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                    else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
                }
                val scaleMult = when (state.settings.subtitleTextScale) {
                    0 -> 0.8f
                    2 -> 1.35f
                    else -> 1.0f
                }
                pv.subtitleView?.setFractionalTextSize(SubtitleView.DEFAULT_TEXT_SIZE_FRACTION * scaleMult)
            },
            onRelease = { pv ->
                if (pv.player === exoPlayer) pv.player = null
                if (attachedPlayerView === pv) attachedPlayerView = null
            },
            modifier = Modifier.fillMaxSize()
        )

        FullscreenPlayerHudOverlay(
            title = activeReq.title,
            subtitle = activeReq.subtitle,
            isLive = activeReq.isLive,
            favKey = activeReq.key,
            streamUrl = activeUrl,
            posterUrl = activeReq.posterUrl,
            section = activeReq.section,
            channelQueue = activeReq.channelQueue,
            currentQueueIndex = activeReq.currentQueueIndex,
            exoPlayer = exoPlayer,
            isBuffering = isBuffering,
            isPlaying = isPlaying,
            errorText = errorText,
            hasFallback = activeReq.fallbackUrl.isNotBlank(),
            positionMs = positionMs,
            durationMs = durationMs,
            aspectMode = aspectMode,
            onToggleAspect = { aspectMode = (aspectMode + 1) % 3 },
            canPip = canPip,
            isInPip = isInPip,
            onEnterPip = onEnterPip,
            onZapChannel = { delta -> zapChannel(delta) },
            onSeekTo = { target ->
                positionMs = target
                exoPlayer.seekTo(target)
            },
            onRetry = {
                errorText = ""
                isBuffering = true
                exoPlayer.prepare()
                exoPlayer.playWhenReady = true
            },
            onSwitchFormat = {
                if (activeReq.fallbackUrl.isNotBlank()) {
                    val nextAlt = activeUrl
                    activeUrl = activeReq.fallbackUrl
                    activeReq = activeReq.copy(fallbackUrl = nextAlt)
                }
            },
            onExitFullscreen = onExitPlayer,
            state = state,
            controller = controller
        )
    }
}
