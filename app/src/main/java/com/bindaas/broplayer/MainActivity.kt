package com.bindaas.broplayer

import android.app.DownloadManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Rational
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.annotation.RequiresApi
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.bindaas.broplayer.data.MediaSection
import com.bindaas.broplayer.ui.AccountScreen
import com.bindaas.broplayer.ui.AppScreen
import com.bindaas.broplayer.ui.AppUpdateOverlay
import com.bindaas.broplayer.ui.BrowserScreen
import com.bindaas.broplayer.ui.CatchupScreen
import com.bindaas.broplayer.ui.CategoryLockManagerOverlay
import com.bindaas.broplayer.ui.ContactSupportOverlay
import com.bindaas.broplayer.ui.DownloadsModalOverlay
import com.bindaas.broplayer.ui.GoldPalette
import com.bindaas.broplayer.ui.HomeScreen
import com.bindaas.broplayer.ui.LiveScreen
import com.bindaas.broplayer.ui.NotificationsOverlay
import com.bindaas.broplayer.ui.ParentalPinOverlay
import com.bindaas.broplayer.ui.PersonRelatedContentOverlay
import com.bindaas.broplayer.ui.PipCommand
import com.bindaas.broplayer.ui.PlayerController
import com.bindaas.broplayer.ui.PlayerScreen
import com.bindaas.broplayer.ui.PlaylistManagerScreen
import com.bindaas.broplayer.ui.SeriesHeroDetailOverlay
import com.bindaas.broplayer.ui.SettingsScreen
import com.bindaas.broplayer.ui.TrialExpiredGateOverlay
import com.bindaas.broplayer.ui.VodHeroDetailOverlay
import kotlinx.coroutines.delay

class MainActivity : ComponentActivity() {
    companion object {
        private const val ACTION_PIP_CONTROL = "com.bindaas.broplayer.ACTION_PIP_CONTROL"
        private const val EXTRA_PIP_CMD = "cmd"
        private const val CMD_TOGGLE = "toggle"
        private const val CMD_PREV = "prev"
        private const val CMD_NEXT = "next"
        private const val CMD_REW = "rew"
        private const val CMD_FWD = "fwd"
    }

    private lateinit var controller: PlayerController
    private var isInPipModeState by mutableStateOf(false)
    private var pipPlayerPlaying by mutableStateOf(true)
    private var pipPlayerIsLive by mutableStateOf(false)

    private val pipReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != ACTION_PIP_CONTROL) return
            when (intent.getStringExtra(EXTRA_PIP_CMD)) {
                CMD_TOGGLE -> controller.sendPipCommand(PipCommand.TogglePlayPause)
                CMD_PREV -> controller.sendPipCommand(PipCommand.PrevChannel)
                CMD_NEXT -> controller.sendPipCommand(PipCommand.NextChannel)
                CMD_REW -> controller.sendPipCommand(PipCommand.SeekBackward)
                CMD_FWD -> controller.sendPipCommand(PipCommand.SeekForward)
            }
        }
    }

    private val downloadCompleteReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
            val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L)
            if (id > 0L) {
                controller.onSystemDownloadComplete(id)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        controller = PlayerController(applicationContext)

        ContextCompat.registerReceiver(
            this,
            pipReceiver,
            IntentFilter(ACTION_PIP_CONTROL),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        ContextCompat.registerReceiver(
            this,
            downloadCompleteReceiver,
            IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE),
            ContextCompat.RECEIVER_EXPORTED
        )

        hideSystemBars()

        setContent {
            val state by controller.state.collectAsState()

            val inAnyPlayerNow = state.currentScreen is AppScreen.Player ||
                (state.currentScreen is AppScreen.Browser &&
                    (state.currentScreen as AppScreen.Browser).section == MediaSection.LIVE &&
                    state.isLiveFullscreen)

            LaunchedEffect(
                state.currentScreen,
                state.isLiveFullscreen,
                pipPlayerPlaying,
                pipPlayerIsLive,
                state.settings.pipAutoEnter
            ) {
                syncPipParameters(
                    inPlayer = inAnyPlayerNow,
                    autoEnter = state.settings.pipAutoEnter,
                    isPlaying = pipPlayerPlaying,
                    isLive = pipPlayerIsLive
                )
            }

            LaunchedEffect(controller) {
                controller.externalPlayEvents.collect { (req, mode) ->
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(Uri.parse(req.streamUrl), "video/*")
                        putExtra("title", req.title)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        when (mode) {
                            2 -> setPackage("org.videolan.vlc")
                            3 -> setPackage("com.mxtech.videoplayer.ad")
                        }
                    }
                    try {
                        if (mode == 1) {
                            startActivity(Intent.createChooser(intent, "Play with External Player"))
                        } else {
                            startActivity(intent)
                        }
                    } catch (_: Exception) {
                        if (mode == 3) {
                            try {
                                val proIntent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(Uri.parse(req.streamUrl), "video/*")
                                    setPackage("com.mxtech.videoplayer.pro")
                                    putExtra("title", req.title)
                                }
                                startActivity(proIntent)
                                return@collect
                            } catch (_: Exception) {
                            }
                        }
                        controller.playInternalForced(req)
                    }
                }
            }

            // Auto-clear status toast banner
            LaunchedEffect(state.statusBanner) {
                if (state.statusBanner.isNotBlank()) {
                    delay(3200L)
                    controller.clearBanner()
                }
            }

            // Trigger Android APK package installer when an OTA update finishes downloading (sideload)
            LaunchedEffect(controller) {
                controller.installApkEvents.collect { rawUri ->
                    if (!BuildConfig.ENABLE_SELF_UPDATE) return@collect
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                            val permIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(permIntent)
                            return@collect
                        }
                        val apkUri = if (rawUri.scheme.equals("file", ignoreCase = true) && !rawUri.path.isNullOrBlank()) {
                            val file = java.io.File(rawUri.path!!)
                            if (!file.exists()) return@collect
                            FileProvider.getUriForFile(this@MainActivity, "${packageName}.fileprovider", file)
                        } else {
                            rawUri
                        }
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                    } catch (_: Exception) {
                    }
                }
            }

            // Open Play Store listing on playStore distribution flavor
            LaunchedEffect(controller) {
                controller.openPlayStoreUpdateEvents.collect { appId ->
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$appId")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$appId")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (_: Exception) {
                        }
                    }
                }
            }

            BackHandler(
                enabled = state.currentScreen != AppScreen.Home ||
                    state.isLiveFullscreen ||
                    state.selectedPersonName != null ||
                    state.selectedMovieForDetail != null ||
                    state.selectedSeriesForDetail != null ||
                    state.showDownloadsDialog ||
                    state.showCategoryLockManager ||
                    state.showParentalHub ||
                    state.showTrialExpiredGate ||
                    state.showAppUpdateDialog ||
                    state.showNotificationsDialog ||
                    state.showContactDialog ||
                    state.parentalModalMode != null
            ) {
                when {
                    state.showAppUpdateDialog -> controller.dismissAppUpdateDialog()
                    state.showNotificationsDialog -> controller.setShowNotificationsDialog(false)
                    state.showContactDialog -> controller.setShowContactDialog(false)
                    state.showTrialExpiredGate -> controller.dismissTrialExpiredGate()
                    state.parentalModalMode != null -> controller.dismissParentalModal()
                    state.showCategoryLockManager -> controller.setShowCategoryLockManager(false)
                    state.showParentalHub -> controller.closeParentalControlHub()
                    state.showDownloadsDialog -> controller.setShowDownloads(false)
                    state.currentScreen is AppScreen.Browser &&
                        (state.currentScreen as AppScreen.Browser).section == MediaSection.LIVE &&
                        state.isLiveFullscreen -> controller.setLiveFullscreen(false)
                    state.currentScreen is AppScreen.Player -> {
                        val req = (state.currentScreen as AppScreen.Player).request
                        if (req.fromCatchup) controller.navigateTo(AppScreen.Catchup)
                        else controller.navigateTo(AppScreen.Browser(req.section))
                    }
                    state.selectedPersonName != null -> controller.closePersonContent()
                    state.selectedMovieForDetail != null || state.selectedSeriesForDetail != null -> controller.dismissDetails()
                    else -> controller.navigateTo(AppScreen.Home)
                }
            }

            Box(modifier = Modifier.fillMaxSize().background(GoldPalette.ObsidianBg)) {
                val hasTopModal = !isInPipModeState && state.currentScreen !is AppScreen.Player && (
                    state.showDownloadsDialog ||
                        state.showCategoryLockManager ||
                        state.parentalModalMode != null ||
                        state.showTrialExpiredGate ||
                        state.showAppUpdateDialog ||
                        state.showNotificationsDialog ||
                        state.showContactDialog
                )
                val hasGlobalOverlay = !isInPipModeState && state.currentScreen !is AppScreen.Player && (
                    hasTopModal ||
                        state.selectedMovieForDetail != null ||
                        state.selectedSeriesForDetail != null ||
                        state.selectedPersonName != null
                )

                AnimatedContent(
                    targetState = state.currentScreen,
                    modifier = Modifier
                        .fillMaxSize()
                        .focusProperties { canFocus = !hasGlobalOverlay },
                    transitionSpec = {
                        val isLivePreviewPlayerHandoff =
                            (initialState is AppScreen.Browser && (initialState as AppScreen.Browser).section == MediaSection.LIVE &&
                                targetState is AppScreen.Player && (targetState as AppScreen.Player).request.let { it.isLive && !it.fromCatchup }) ||
                                (initialState is AppScreen.Player && (initialState as AppScreen.Player).request.let { it.isLive && !it.fromCatchup } &&
                                    targetState is AppScreen.Browser && (targetState as AppScreen.Browser).section == MediaSection.LIVE)
                        if (isLivePreviewPlayerHandoff) {
                            // Zero-overlap instant transition keeps shared Live ExoPlayer buffer continuous
                            EnterTransition.None togetherWith ExitTransition.None
                        } else {
                            (fadeIn(tween(240)) + scaleIn(initialScale = 0.975f, animationSpec = tween(240)))
                                .togetherWith(fadeOut(tween(180)))
                        }
                    },
                    label = "mainScreenNav"
                ) { scr ->
                    when (scr) {
                        AppScreen.Home -> HomeScreen(
                            state = state,
                            onOpenSection = { sec -> controller.navigateTo(AppScreen.Browser(sec)) },
                            onOpenCatchup = { controller.navigateTo(AppScreen.Catchup) },
                            onOpenNotifications = { controller.setShowNotificationsDialog(true) },
                            onOpenContact = { controller.setShowContactDialog(true) },
                            onOpenAccount = { controller.navigateTo(AppScreen.Account) },
                            onOpenPlaylists = { controller.navigateTo(AppScreen.Playlists) },
                            onOpenDownloads = { controller.setShowDownloads(true) },
                            onOpenSettings = { controller.navigateTo(AppScreen.Settings) },
                            onReload = { controller.reloadActivePlaylist() },
                            onExit = { finishAffinity() }
                        )
                        AppScreen.Catchup -> CatchupScreen(
                            state = state,
                            controller = controller
                        )
                        is AppScreen.Browser -> {
                            if (scr.section == MediaSection.LIVE) {
                                LiveScreen(
                                    state = state,
                                    controller = controller,
                                    isInPip = isInPipModeState,
                                    onEnterPip = { enterPipNow() },
                                    onPlaybackMetaChanged = { playing, live ->
                                        pipPlayerPlaying = playing
                                        pipPlayerIsLive = live
                                    }
                                )
                            } else {
                                BrowserScreen(section = scr.section, state = state, controller = controller)
                            }
                        }
                        AppScreen.Playlists -> PlaylistManagerScreen(
                            state = state,
                            controller = controller
                        )
                        AppScreen.Account -> AccountScreen(
                            state = state,
                            controller = controller
                        )
                        AppScreen.Settings -> SettingsScreen(
                            state = state,
                            controller = controller
                        )
                        is AppScreen.Player -> PlayerScreen(
                            initialRequest = scr.request,
                            state = state,
                            controller = controller,
                            isInPip = isInPipModeState,
                            onEnterPip = { enterPipNow() },
                            onPlaybackMetaChanged = { playing, live ->
                                pipPlayerPlaying = playing
                                pipPlayerIsLive = live
                            },
                            onExitPlayer = {
                                if (scr.request.fromCatchup) controller.navigateTo(AppScreen.Catchup)
                                else controller.navigateTo(AppScreen.Browser(scr.request.section))
                            }
                        )
                    }
                }

                if (!isInPipModeState) {
                    AnimatedContent(
                        targetState = if (state.currentScreen !is AppScreen.Player) state.selectedMovieForDetail else null,
                        modifier = Modifier
                            .fillMaxSize()
                            .focusProperties { canFocus = !hasTopModal },
                        transitionSpec = {
                            (fadeIn(tween(220)) + scaleIn(initialScale = 0.96f, animationSpec = tween(220)))
                                .togetherWith(fadeOut(tween(160)) + scaleOut(targetScale = 0.97f, animationSpec = tween(160)))
                        },
                        label = "vodDetailOverlay"
                    ) { movie ->
                        if (movie != null) {
                            VodHeroDetailOverlay(movie = movie, state = state, controller = controller)
                        }
                    }

                    AnimatedContent(
                        targetState = if (state.currentScreen !is AppScreen.Player) state.selectedSeriesForDetail else null,
                        modifier = Modifier
                            .fillMaxSize()
                            .focusProperties { canFocus = !hasTopModal },
                        transitionSpec = {
                            (fadeIn(tween(220)) + scaleIn(initialScale = 0.96f, animationSpec = tween(220)))
                                .togetherWith(fadeOut(tween(160)) + scaleOut(targetScale = 0.97f, animationSpec = tween(160)))
                        },
                        label = "seriesDetailOverlay"
                    ) { series ->
                        if (series != null) {
                            SeriesHeroDetailOverlay(series = series, state = state, controller = controller)
                        }
                    }

                    AnimatedContent(
                        targetState = if (state.currentScreen !is AppScreen.Player) state.selectedPersonName else null,
                        modifier = Modifier
                            .fillMaxSize()
                            .focusProperties { canFocus = !hasTopModal },
                        transitionSpec = {
                            (fadeIn(tween(220)) + scaleIn(initialScale = 0.96f, animationSpec = tween(220)))
                                .togetherWith(fadeOut(tween(160)) + scaleOut(targetScale = 0.97f, animationSpec = tween(160)))
                        },
                        label = "personContentOverlay"
                    ) { pName ->
                        if (pName != null) {
                            PersonRelatedContentOverlay(state = state, controller = controller)
                        }
                    }

                    AnimatedVisibility(
                        visible = state.showDownloadsDialog,
                        enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
                        exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
                    ) {
                        DownloadsModalOverlay(state = state, controller = controller)
                    }

                    AnimatedVisibility(
                        visible = state.showCategoryLockManager,
                        enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
                        exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
                    ) {
                        CategoryLockManagerOverlay(state = state, controller = controller)
                    }

                    AnimatedContent(
                        targetState = state.parentalModalMode,
                        transitionSpec = {
                            (fadeIn(tween(200)) + scaleIn(initialScale = 0.95f, animationSpec = tween(200)))
                                .togetherWith(fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150)))
                        },
                        label = "parentalModalAnim"
                    ) { mode ->
                        if (mode != null) {
                            ParentalPinOverlay(mode = mode, controller = controller)
                        }
                    }

                    AnimatedVisibility(
                        visible = state.showTrialExpiredGate,
                        enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
                        exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
                    ) {
                        TrialExpiredGateOverlay(state = state, controller = controller)
                    }

                    AnimatedVisibility(
                        visible = state.showAppUpdateDialog,
                        enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
                        exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
                    ) {
                        AppUpdateOverlay(state = state, controller = controller)
                    }

                    AnimatedVisibility(
                        visible = state.showNotificationsDialog,
                        enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
                        exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
                    ) {
                        NotificationsOverlay(state = state, controller = controller)
                    }

                    AnimatedVisibility(
                        visible = state.showContactDialog,
                        enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
                        exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
                    ) {
                        ContactSupportOverlay(state = state, controller = controller)
                    }

                    AnimatedVisibility(
                        visible = state.statusBanner.isNotBlank() && state.currentScreen !is AppScreen.Playlists,
                        enter = slideInVertically(initialOffsetY = { it / 2 }, animationSpec = tween(200)) + fadeIn(tween(200)),
                        exit = slideOutVertically(targetOffsetY = { it / 2 }, animationSpec = tween(160)) + fadeOut(tween(160)),
                        modifier = Modifier.align(Alignment.BottomCenter)
                    ) {
                        Box(
                            modifier = Modifier
                                .padding(bottom = 22.dp)
                                .background(Color(0xEE181208), RoundedCornerShape(12.dp))
                                .border(1.2.dp, GoldPalette.GoldBright, RoundedCornerShape(12.dp))
                                .padding(horizontal = 18.dp, vertical = 9.dp)
                        ) {
                            Text(
                                text = state.statusBanner,
                                color = GoldPalette.GoldBright,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(pipReceiver)
        } catch (_: Exception) {
        }
        try {
            unregisterReceiver(downloadCompleteReceiver)
        } catch (_: Exception) {
        }
        controller.releaseAll()
        super.onDestroy()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        val s = controller.state.value
        val inPipNow = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode
        val inPlayer = s.currentScreen is AppScreen.Player ||
            (s.currentScreen is AppScreen.Browser &&
                s.currentScreen.section == MediaSection.LIVE &&
                s.isLiveFullscreen)
        if (inPlayer && s.settings.pipAutoEnter && pipPlayerPlaying && !inPipNow) {
            enterPipNow()
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        isInPipModeState = isInPictureInPictureMode
        if (!isInPictureInPictureMode) {
            hideSystemBars()
        }
    }

    private fun hideSystemBars() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowInsetsControllerCompat(window, window.decorView).apply {
            hide(WindowInsetsCompat.Type.systemBars())
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
    }

    private fun supportsPip(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun enterPipNow() {
        if (!supportsPip()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val s = controller.state.value
                val inPlayer = s.currentScreen is AppScreen.Player ||
                    (s.currentScreen is AppScreen.Browser &&
                        s.currentScreen.section == MediaSection.LIVE &&
                        s.isLiveFullscreen)
                val params = buildPipParams(
                    inPlayer = inPlayer,
                    autoEnter = s.settings.pipAutoEnter,
                    isPlaying = pipPlayerPlaying,
                    isLive = pipPlayerIsLive
                )
                enterPictureInPictureMode(params)
            } catch (_: Exception) {
            }
        }
    }

    private fun syncPipParameters(
        inPlayer: Boolean,
        autoEnter: Boolean,
        isPlaying: Boolean,
        isLive: Boolean
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && supportsPip()) {
            try {
                setPictureInPictureParams(buildPipParams(inPlayer, autoEnter, isPlaying, isLive))
            } catch (_: Exception) {
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipParams(
        inPlayer: Boolean,
        autoEnter: Boolean,
        isPlaying: Boolean,
        isLive: Boolean
    ): PictureInPictureParams {
        val actions = ArrayList<RemoteAction>(3)
        if (isLive) {
            actions.add(makePipAction(101, android.R.drawable.ic_media_previous, "Previous", CMD_PREV))
        } else {
            actions.add(makePipAction(102, android.R.drawable.ic_media_rew, "Rewind 10s", CMD_REW))
        }
        actions.add(
            makePipAction(
                103,
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "Pause" else "Play",
                CMD_TOGGLE
            )
        )
        if (isLive) {
            actions.add(makePipAction(104, android.R.drawable.ic_media_next, "Next", CMD_NEXT))
        } else {
            actions.add(makePipAction(105, android.R.drawable.ic_media_ff, "Forward 10s", CMD_FWD))
        }

        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
            .setActions(actions)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(inPlayer && autoEnter && isPlaying)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun makePipAction(reqCode: Int, iconRes: Int, title: String, cmd: String): RemoteAction {
        val intent = Intent(ACTION_PIP_CONTROL).apply {
            setPackage(packageName)
            putExtra(EXTRA_PIP_CMD, cmd)
        }
        val pi = PendingIntent.getBroadcast(
            this,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return RemoteAction(
            Icon.createWithResource(this, iconRes),
            title,
            title,
            pi
        )
    }
}
