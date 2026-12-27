package com.bindaas.broplayer.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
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
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.automirrored.rounded.Sort
import androidx.compose.material.icons.automirrored.rounded.ViewList
import androidx.compose.material.icons.rounded.Autorenew
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.LiveTv
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.PlayCircleOutline
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Subtitles
import androidx.compose.material.icons.rounded.SystemUpdateAlt
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bindaas.broplayer.BuildConfig
import com.bindaas.broplayer.data.MediaCategory
import com.bindaas.broplayer.data.MediaSection

@Composable
fun AccountScreen(
    state: BindaasUiState,
    controller: PlayerController
) {
    val context = LocalContext.current
    val pl = state.activePlaylist

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
            .padding(24.dp)
    ) {
        Column(modifier = Modifier.fillMaxSize()) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    GoldFocusableSurface(onClick = { controller.navigateTo(AppScreen.Home) }, shape = RoundedCornerShape(8.dp)) {
                        Row(modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("Home", color = GoldPalette.GoldBright, fontWeight = FontWeight.SemiBold, maxLines = 1)
                        }
                    }
                    Text(
                        text = "Account & Playlist Status",
                        color = GoldPalette.GoldBright,
                        fontSize = 19.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Spacer(Modifier.width(8.dp))
                BindaasBrandLogo(compact = true)
            }

            Spacer(modifier = Modifier.height(18.dp))

            Column(
                modifier = Modifier
                    .fillMaxWidth(0.86f)
                    .align(Alignment.CenterHorizontally)
                    .background(GoldPalette.ObsidianPanel, RoundedCornerShape(14.dp))
                    .border(1.5.dp, GoldPalette.GoldPrimary.copy(alpha = 0.65f), RoundedCornerShape(14.dp))
                    .padding(22.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                val lic = state.deviceLicense
                InfoRow("MAC Address", lic.macAddress.ifBlank { "Detecting..." }, highlight = true)
                InfoRow("Device Key", lic.deviceKey.ifBlank { "------" }, highlight = true)
                InfoRow("Device License", lic.statusLabel, highlight = !lic.isAllowed)
                if (lic.expiresDisplay.isNotBlank()) {
                    InfoRow("Device Expires", lic.expiresDisplay)
                }

                if (pl == null) {
                    Text("No Active Playlist", color = GoldPalette.GoldBright, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                    Text("Add or pick any saved M3U / Xtream playlist, or scan the QR code in Change Playlist.", color = GoldPalette.TextMuted, fontSize = 13.sp)
                    Spacer(Modifier.height(6.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        GoldFocusableSurface(
                            onClick = {
                                try {
                                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(lic.effectiveQrUrl())))
                                } catch (_: Exception) {
                                }
                            },
                            shape = RoundedCornerShape(8.dp),
                            backgroundBrush = GoldPalette.GoldSelectedPillBrush
                        ) {
                            Text(
                                text = "Open Cloud Portal (Auto-Login)",
                                color = GoldPalette.TextOnGold,
                                fontWeight = FontWeight.Bold,
                                fontSize = 13.sp,
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp)
                            )
                        }
                        GoldFocusableSurface(
                            onClick = { controller.navigateTo(AppScreen.Playlists) },
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Text(
                                text = "Open QR Studio",
                                color = GoldPalette.GoldBright,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 13.sp,
                                modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                            )
                        }
                    }
                } else {
                    InfoRow("Active Playlist", pl.name, highlight = true)
                    InfoRow("App Edition", "Bindaas Bro Player • Free Gold", highlight = true)
                    InfoRow("Source Type", pl.type.name)
                    InfoRow("Status", pl.status)
                    InfoRow("Expires", pl.formattedExpiry())
                    if (pl.maxCons != null) {
                        InfoRow("Connections", "${pl.activeCons ?: 0} active / ${pl.maxCons} max" + if (pl.isTrial) " (Trial)" else "")
                    }
                    if (pl.serverUrl.isNotBlank()) InfoRow("Server Host", pl.serverUrl)
                    if (pl.username.isNotBlank()) InfoRow("Username", pl.username)
                    InfoRow("Saved Playlists", "${state.playlists.size} stored locally")

                    Spacer(Modifier.height(6.dp))
                    Row(
                        modifier = Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        val exportUrl = pl.effectiveExportUrl()
                        if (exportUrl.isNotBlank()) {
                            GoldFocusableSurface(
                                onClick = {
                                    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                                    cm?.setPrimaryClip(ClipData.newPlainText("M3U URL", exportUrl))
                                },
                                shape = RoundedCornerShape(8.dp),
                                backgroundBrush = GoldPalette.GoldSelectedPillBrush
                            ) {
                                Row(modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Rounded.ContentCopy, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("Copy M3U URL", color = GoldPalette.TextOnGold, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                                }
                            }
                        }
                        GoldFocusableSurface(
                            onClick = {
                                try {
                                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(lic.effectiveQrUrl())))
                                } catch (_: Exception) {
                                }
                            },
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Text(
                                text = "Open Cloud Portal",
                                color = GoldPalette.GoldBright,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 13.sp,
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp)
                            )
                        }
                        GoldFocusableSurface(
                            onClick = { controller.navigateTo(AppScreen.Playlists) },
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Text(
                                text = "Manage / QR Studio",
                                color = GoldPalette.GoldBright,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 13.sp,
                                modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun InfoRow(label: String, value: String, highlight: Boolean = false) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(Color(0xFF0E0B07), RoundedCornerShape(8.dp))
            .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(8.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, color = GoldPalette.TextMuted, fontSize = 13.sp, fontWeight = FontWeight.Medium)
        Spacer(Modifier.width(12.dp))
        Text(
            text = value,
            color = if (highlight) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
            fontSize = 13.sp,
            fontWeight = if (highlight) FontWeight.Bold else FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.End,
            modifier = Modifier.weight(1f, fill = false)
        )
    }
}

private enum class SettingsSubDialog {
    LANGUAGE,
    LAYOUT,
    HIDE_LIVE,
    HIDE_VOD,
    HIDE_SERIES,
    LIVE_SORT,
    EXTERNAL_PLAYER,
    AUTOMATIC,
    SUBTITLES,
    DEVICE_TYPE
}

private data class SettingsGridTileModel(
    val title: String,
    val subtitle: String = "",
    val icon: ImageVector,
    val onClick: () -> Unit
)

@Composable
fun SettingsScreen(
    state: BindaasUiState,
    controller: PlayerController
) {
    val s = state.settings
    var activeDialog by remember { mutableStateOf<SettingsSubDialog?>(null) }

    val langLabel = when (s.preferredLanguage) {
        "en" -> "English"
        "hi" -> "Hindi"
        "ta" -> "Tamil"
        "te" -> "Telugu"
        "ml" -> "Malayalam"
        "kn" -> "Kannada"
        "bn" -> "Bengali"
        "ar" -> "Arabic"
        "es" -> "Spanish"
        "fr" -> "French"
        else -> "Default"
    }
    val layoutLabel = listOf("Standard", "Compact", "Large").getOrElse(s.layoutMode) { "Standard" }
    val sortLabel = listOf("Default", "By Number", "A - Z", "Z - A").getOrElse(s.liveChannelSort) { "Default" }
    val extLabel = listOf("Internal", "Ask App", "VLC", "MX Player").getOrElse(s.externalPlayerMode) { "Internal" }
    val autoLabel = listOf("Smart 24h", "Every Open", "Manual").getOrElse(s.autoUpdateMode) { "Smart 24h" }
    val subScaleLabel = listOf("Small", "Normal", "Large").getOrElse(s.subtitleTextScale) { "Normal" }
    val devLabel = listOf("Auto", "TV Box", "Mobile").getOrElse(s.deviceType) { "Auto" }

    val tiles = listOf(
        // Row 1
        SettingsGridTileModel("Add Playlist", "", Icons.AutoMirrored.Rounded.PlaylistAdd) {
            controller.navigateTo(AppScreen.Playlists)
        },
        SettingsGridTileModel(
            "Parental Control",
            if (s.parentalEnabled) "18+ Lock ON" else "Off",
            Icons.Rounded.Lock
        ) {
            controller.openParentalControlHub()
        },
        SettingsGridTileModel("Change Playlist", "${state.playlists.size} saved", Icons.AutoMirrored.Rounded.ViewList) {
            controller.navigateTo(AppScreen.Playlists)
        },
        SettingsGridTileModel("Change Language", langLabel, Icons.Rounded.Translate) {
            activeDialog = SettingsSubDialog.LANGUAGE
        },
        // Row 2
        SettingsGridTileModel("Change Layout", layoutLabel, Icons.Rounded.GridView) {
            activeDialog = SettingsSubDialog.LAYOUT
        },
        SettingsGridTileModel("Hide Live Categories", "${s.hiddenLiveCategoryIds.size} hidden", Icons.Rounded.VisibilityOff) {
            activeDialog = SettingsSubDialog.HIDE_LIVE
        },
        SettingsGridTileModel("Hide Vod Categories", "${s.hiddenVodCategoryIds.size} hidden", Icons.Rounded.VisibilityOff) {
            activeDialog = SettingsSubDialog.HIDE_VOD
        },
        SettingsGridTileModel("Hide Series Categories", "${s.hiddenSeriesCategoryIds.size} hidden", Icons.Rounded.VisibilityOff) {
            activeDialog = SettingsSubDialog.HIDE_SERIES
        },
        // Row 3
        SettingsGridTileModel("Clear History Channels", "", Icons.Rounded.DeleteSweep) {
            controller.clearWatchHistory(MediaSection.LIVE)
        },
        SettingsGridTileModel("Clear History Movies", "", Icons.Rounded.DeleteSweep) {
            controller.clearWatchHistory(MediaSection.MOVIES)
        },
        SettingsGridTileModel("Clear History Series", "", Icons.Rounded.DeleteSweep) {
            controller.clearWatchHistory(MediaSection.SERIES)
        },
        SettingsGridTileModel("Live Channel Sort", sortLabel, Icons.AutoMirrored.Rounded.Sort) {
            activeDialog = SettingsSubDialog.LIVE_SORT
        },
        // Row 4
        SettingsGridTileModel("Live Stream Format", ".${s.xtreamLiveFormat.uppercase()}", Icons.Rounded.LiveTv) {
            val next = if (s.xtreamLiveFormat == "ts") "m3u8" else "ts"
            controller.updateSettings { it.copy(xtreamLiveFormat = next) }
        },
        SettingsGridTileModel("External players", extLabel, Icons.Rounded.PlayCircleOutline) {
            activeDialog = SettingsSubDialog.EXTERNAL_PLAYER
        },
        SettingsGridTileModel("Automatic", autoLabel, Icons.Rounded.Autorenew) {
            activeDialog = SettingsSubDialog.AUTOMATIC
        },
        SettingsGridTileModel("Time Format", if (s.use24HourTime) "24 Hours" else "12 Hours", Icons.Rounded.Schedule) {
            controller.updateSettings { it.copy(use24HourTime = !it.use24HourTime) }
        },
        // Row 5
        SettingsGridTileModel(
            "Subtitle Settings",
            if (s.subtitlesEnabled) "ON ($subScaleLabel)" else "Off",
            Icons.Rounded.Subtitles
        ) {
            activeDialog = SettingsSubDialog.SUBTITLES
        },
        SettingsGridTileModel("Select Device Type", devLabel, Icons.Rounded.Devices) {
            activeDialog = SettingsSubDialog.DEVICE_TYPE
        },
        SettingsGridTileModel("Reload Playlist", "Refresh channels", Icons.Rounded.Autorenew) {
            controller.reloadActivePlaylist()
        },
        SettingsGridTileModel(
            "Check App Update",
            when {
                state.isDownloadingAppUpdate -> "Downloading ${state.appUpdateDownloadProgress}%"
                state.apkDownloadStatus.isCompleted && state.apkDownloadStatus.versionCode > BuildConfig.VERSION_CODE ->
                    "Install v${state.apkDownloadStatus.versionName}"
                else -> "v${BuildConfig.VERSION_NAME}"
            },
            Icons.Rounded.SystemUpdateAlt
        ) {
            if (state.isDownloadingAppUpdate || (state.apkDownloadStatus.isCompleted && state.apkDownloadStatus.versionCode > BuildConfig.VERSION_CODE)) {
                controller.reopenAppUpdateDialog()
            } else {
                controller.checkForAppUpdate(manualCheck = true)
            }
        }
    )

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
            .padding(horizontal = 24.dp, vertical = 16.dp)
    ) {
        val gridCols = if (maxWidth < 740.dp) 3 else 4
        val rows = tiles.chunked(gridCols)

        val settingsGridCanFocus = activeDialog == null &&
            !state.showParentalHub &&
            !state.showCategoryLockManager &&
            state.parentalModalMode == null &&
            !state.showAppUpdateDialog &&
            !state.showNotificationsDialog &&
            !state.showContactDialog &&
            !state.showDownloadsDialog

        Column(
            modifier = Modifier
                .fillMaxSize()
                .focusProperties { canFocus = settingsGridCanFocus }
        ) {
            // Clean Reference Header: Back Arrow on left, Centered Settings Title
            Box(modifier = Modifier.fillMaxWidth()) {
                GoldFocusableSurface(
                    onClick = { controller.navigateTo(AppScreen.Home) },
                    shape = RoundedCornerShape(8.dp),
                    modifier = Modifier.align(Alignment.CenterStart)
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                        contentDescription = "Back",
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp).size(20.dp)
                    )
                }

                Text(
                    text = "Settings",
                    color = GoldPalette.GoldBright,
                    fontSize = 21.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.align(Alignment.Center)
                )

                BindaasBrandLogo(
                    compact = true,
                    modifier = Modifier.align(Alignment.CenterEnd)
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            // Responsive 3/4-Column Grid (never clips or overlaps tiles on smaller screens)
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                rows.forEach { rowTiles ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        rowTiles.forEach { tile ->
                            SettingsGridTile(
                                model = tile,
                                modifier = Modifier.weight(1f)
                            )
                        }
                        repeat(gridCols - rowTiles.size) {
                            Spacer(modifier = Modifier.weight(1f))
                        }
                    }
                }
            }
        }

        // Back button closes inner settings sub-dialog cleanly instead of exiting Settings
        BackHandler(enabled = state.showParentalHub) {
            controller.closeParentalControlHub()
        }
        BackHandler(enabled = activeDialog != null) {
            activeDialog = null
        }

        // Sub-dialogs inside Settings ONLY (with smooth animation + full touch-through protection)
        AnimatedVisibility(
            visible = state.showParentalHub,
            enter = fadeIn(tween(200)) + scaleIn(initialScale = 0.96f, animationSpec = tween(200)),
            exit = fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150))
        ) {
            ParentalControlHubOverlay(state = state, controller = controller)
        }

        AnimatedContent(
            targetState = activeDialog,
            transitionSpec = {
                (fadeIn(tween(200)) + scaleIn(initialScale = 0.95f, animationSpec = tween(200)))
                    .togetherWith(fadeOut(tween(150)) + scaleOut(targetScale = 0.97f, animationSpec = tween(150)))
            },
            label = "settingsSubDialogAnim"
        ) { dlg ->
            if (dlg != null) {
                when (dlg) {
                    SettingsSubDialog.LANGUAGE -> {
                        val langs = listOf(
                            "" to "System Default",
                            "en" to "English",
                            "hi" to "Hindi",
                            "ta" to "Tamil",
                            "te" to "Telugu",
                            "ml" to "Malayalam",
                            "kn" to "Kannada",
                            "bn" to "Bengali",
                            "ar" to "Arabic",
                            "es" to "Spanish",
                            "fr" to "French"
                        )
                        SettingsOptionListDialog(
                            title = "Preferred Audio Language",
                            options = langs.map { it.second },
                            selectedIndex = langs.indexOfFirst { it.first == s.preferredLanguage }.coerceAtLeast(0),
                            onSelect = { idx ->
                                controller.updateSettings { it.copy(preferredLanguage = langs[idx].first) }
                                activeDialog = null
                            },
                            onDismiss = { activeDialog = null }
                        )
                    }
                    SettingsSubDialog.LAYOUT -> {
                        val layouts = listOf("Standard Poster Grid", "Compact Dense Grid", "Large Showcase Posters")
                        SettingsOptionListDialog(
                            title = "Change Grid Layout",
                            options = layouts,
                            selectedIndex = s.layoutMode.coerceIn(0, 2),
                            onSelect = { idx ->
                                controller.updateSettings { it.copy(layoutMode = idx) }
                                activeDialog = null
                            },
                            onDismiss = { activeDialog = null }
                        )
                    }
                    SettingsSubDialog.LIVE_SORT -> {
                        val sorts = listOf("Default Order", "Order by Number", "Order A - Z", "Order Z - A")
                        SettingsOptionListDialog(
                            title = "Live Channel Sort",
                            options = sorts,
                            selectedIndex = s.liveChannelSort.coerceIn(0, 3),
                            onSelect = { idx ->
                                controller.updateSettings { it.copy(liveChannelSort = idx) }
                                activeDialog = null
                            },
                            onDismiss = { activeDialog = null }
                        )
                    }
                    SettingsSubDialog.EXTERNAL_PLAYER -> {
                        val players = listOf(
                            "Internal Bindaas ExoPlayer (Recommended)",
                            "System Chooser (Ask every time)",
                            "VLC Media Player",
                            "MX Player"
                        )
                        SettingsOptionListDialog(
                            title = "External Players",
                            options = players,
                            selectedIndex = s.externalPlayerMode.coerceIn(0, 3),
                            onSelect = { idx ->
                                controller.updateSettings { it.copy(externalPlayerMode = idx) }
                                activeDialog = null
                            },
                            onDismiss = { activeDialog = null }
                        )
                    }
                    SettingsSubDialog.DEVICE_TYPE -> {
                        val devs = listOf("Auto Detect", "Android TV / Fire TV", "Mobile / Tablet")
                        SettingsOptionListDialog(
                            title = "Select Device Type",
                            options = devs,
                            selectedIndex = s.deviceType.coerceIn(0, 2),
                            onSelect = { idx ->
                                controller.updateSettings { it.copy(deviceType = idx) }
                                activeDialog = null
                            },
                            onDismiss = { activeDialog = null }
                        )
                    }
                    SettingsSubDialog.HIDE_LIVE -> CategoryHidePickerDialog(
                        title = "Hide Live Categories",
                        categories = state.content.liveCategories,
                        hiddenIds = s.hiddenLiveCategoryIds,
                        onToggle = { id -> controller.toggleHiddenCategory(MediaSection.LIVE, id) },
                        onDismiss = { activeDialog = null }
                    )
                    SettingsSubDialog.HIDE_VOD -> CategoryHidePickerDialog(
                        title = "Hide VOD Movie Categories",
                        categories = state.content.vodCategories,
                        hiddenIds = s.hiddenVodCategoryIds,
                        onToggle = { id -> controller.toggleHiddenCategory(MediaSection.MOVIES, id) },
                        onDismiss = { activeDialog = null }
                    )
                    SettingsSubDialog.HIDE_SERIES -> CategoryHidePickerDialog(
                        title = "Hide Series Categories",
                        categories = state.content.seriesCategories,
                        hiddenIds = s.hiddenSeriesCategoryIds,
                        onToggle = { id -> controller.toggleHiddenCategory(MediaSection.SERIES, id) },
                        onDismiss = { activeDialog = null }
                    )
                    SettingsSubDialog.AUTOMATIC -> AutomaticSettingsDialog(
                        state = state,
                        controller = controller,
                        onDismiss = { activeDialog = null }
                    )
                    SettingsSubDialog.SUBTITLES -> SubtitleSettingsDialog(
                        state = state,
                        controller = controller,
                        onDismiss = { activeDialog = null }
                    )
                }
            }
        }
    }
}

@Composable
private fun SettingsGridTile(
    model: SettingsGridTileModel,
    modifier: Modifier = Modifier
) {
    GoldFocusableSurface(
        onClick = model.onClick,
        modifier = modifier.height(66.dp),
        shape = RoundedCornerShape(10.dp),
        backgroundBrush = GoldPalette.GoldHeroTileBrush,
        focusedBackgroundBrush = Brush.linearGradient(listOf(Color(0xFF53390C), Color(0xFF281B06)))
    ) { focused ->
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp)
        ) {
            Icon(
                imageVector = model.icon,
                contentDescription = model.title,
                tint = if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                modifier = Modifier.size(22.dp)
            )
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = model.title,
                    color = if (focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 2,
                    lineHeight = 16.sp,
                    overflow = TextOverflow.Ellipsis
                )
                if (model.subtitle.isNotBlank()) {
                    Text(
                        text = model.subtitle,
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

@Composable
private fun ParentalControlHubOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val s = state.settings
    val firstFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        runCatching { firstFocus.requestFocus() }
    }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {
                controller.closeParentalControlHub()
            }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.76f)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(16.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(16.dp))
                .focusGroup()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "Parental Control (18+ Lock)",
                    color = GoldPalette.GoldBright,
                    fontSize = 19.sp,
                    fontWeight = FontWeight.Bold
                )
                GoldFocusableSurface(
                    onClick = { controller.closeParentalControlHub() },
                    focusRequester = firstFocus,
                    shape = RoundedCornerShape(8.dp),
                    backgroundBrush = GoldPalette.GoldSelectedPillBrush
                ) {
                    Text(
                        text = "Done",
                        color = GoldPalette.TextOnGold,
                        fontWeight = FontWeight.Bold,
                        fontSize = 13.sp,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 7.dp)
                    )
                }
            }

            SettingToggleRow(
                title = "18+ Parental Lock (Default Enabled)",
                subtitle = if (s.parentalEnabled) "Enabled • Adult categories hidden/locked across Live, VOD & Series" else "Disabled • Turn ON to require PIN for 18+ categories",
                checked = s.parentalEnabled
            ) { wantEnable ->
                if (wantEnable) controller.requestEnableParental()
                else controller.requestDisableParental()
            }

            if (s.parentalEnabled) {
                SettingActionRow(
                    title = "18+ Session Visibility",
                    subtitle = if (state.parentalUnlocked) "Unlocked for this session • Re-lock to hide 18+ again" else "Hidden & Locked",
                    actionLabel = if (state.parentalUnlocked) "Lock 18+ Now" else "Unlock 18+"
                ) {
                    if (state.parentalUnlocked) controller.lockParentalNow()
                    else controller.requestUnlockParental()
                }
            }

            SettingToggleRow(
                title = "Auto-Detect & Lock Adult (18+ / XXX) Categories",
                subtitle = "Automatically locks Adult, 18+, XXX & Erotica categories in Live, Movies & Series",
                checked = s.parentalLockAdultAuto
            ) { checked ->
                controller.updateSettings { it.copy(parentalLockAdultAuto = checked, parentalUserConfigured = true) }
            }

            SettingToggleRow(
                title = "Hide 18+ Categories Completely When Locked",
                subtitle = "OFF (Default) = Asks PIN (0000) every time an adult category is opened • ON = Hides completely",
                checked = s.parentalHideAdultCategories
            ) { checked ->
                controller.updateSettings {
                    it.copy(
                        parentalHideAdultCategories = checked,
                        parentalHideCfgV22 = true,
                        parentalUserConfigured = true
                    )
                }
            }

            SettingActionRow(
                title = "Select Specific Locked Categories (${s.parentalLockedCategoryIds.size})",
                subtitle = "Choose custom categories in Live, Movies or Series",
                actionLabel = "Select"
            ) {
                controller.setShowCategoryLockManager(true)
            }

            SettingActionRow(
                title = "Change 4-Digit Parental PIN",
                subtitle = "Default PIN is 0000",
                actionLabel = "Change PIN"
            ) {
                controller.requestChangeParentalPin()
            }
        }
    }
}

@Composable
private fun AutomaticSettingsDialog(
    state: BindaasUiState,
    controller: PlayerController,
    onDismiss: () -> Unit
) {
    val s = state.settings
    val uaOptions = listOf(
        "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)" to "OTTPlayer",
        "VLC/3.0.20 LibVLC/3.0.20" to "VLC/3.0.20",
        "TiviMate/4.7.0 (Android)" to "TiviMate",
        "IPTVSmartersPro" to "IPTVSmarters"
    )
    val autoModes = listOf("Smart 24h (Fastest)", "Every App Launch", "Manual Only")

    val firstFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        runCatching { firstFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onDismiss() }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.76f)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(16.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(16.dp))
                .focusGroup()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Automatic & Playback Options", color = GoldPalette.GoldBright, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                GoldFocusableSurface(onClick = onDismiss, focusRequester = firstFocus, shape = RoundedCornerShape(8.dp), backgroundBrush = GoldPalette.GoldSelectedPillBrush) {
                    Text("Done", color = GoldPalette.TextOnGold, fontWeight = FontWeight.Bold, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp))
                }
            }

            SettingActionRow(
                title = "Auto-Update Playlist on Startup",
                subtitle = "Smart 24h opens instantly from local cache",
                actionLabel = autoModes[s.autoUpdateMode.coerceIn(0, 2)]
            ) {
                controller.updateSettings { it.copy(autoUpdateMode = (it.autoUpdateMode + 1) % 3) }
            }

            SettingToggleRow(
                title = "Auto-Enter Picture-in-Picture (PiP)",
                subtitle = "Floating video window when minimizing player",
                checked = s.pipAutoEnter
            ) { checked ->
                controller.updateSettings { it.copy(pipAutoEnter = checked) }
            }

            SettingActionRow(
                title = "Player User-Agent",
                subtitle = "Request header sent to IPTV servers",
                actionLabel = uaOptions.firstOrNull { it.first == s.userAgent }?.second ?: "OTTPlayer"
            ) {
                val idx = uaOptions.indexOfFirst { it.first == s.userAgent }.let { if (it < 0) 0 else it }
                val next = uaOptions[(idx + 1) % uaOptions.size]
                controller.updateSettings {
                    it.copy(userAgent = next.first, useOttHeaders = next.first.startsWith("OTTPlayer"))
                }
            }

            SettingToggleRow(
                title = "Verify M3U Before Saving",
                subtitle = "Tests active playlist status on import",
                checked = s.verifyBeforeSave
            ) { checked ->
                controller.updateSettings { it.copy(verifyBeforeSave = checked) }
            }

            SettingToggleRow(
                title = "Allow Self-Signed HTTPS Panels",
                subtitle = "Supports custom-port HTTPS IPTV panels",
                checked = s.allowInsecureTls
            ) { checked ->
                controller.updateSettings { it.copy(allowInsecureTls = checked) }
            }
        }
    }
}

@Composable
private fun SubtitleSettingsDialog(
    state: BindaasUiState,
    controller: PlayerController,
    onDismiss: () -> Unit
) {
    val s = state.settings
    val scales = listOf("Small", "Normal", "Large")
    val langs = listOf("" to "Auto", "en" to "English", "hi" to "Hindi", "ta" to "Tamil", "te" to "Telugu", "ar" to "Arabic", "es" to "Spanish")

    val firstFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        runCatching { firstFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onDismiss() }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.76f)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(16.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(16.dp))
                .focusGroup()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("Subtitle Settings", color = GoldPalette.GoldBright, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                GoldFocusableSurface(onClick = onDismiss, focusRequester = firstFocus, shape = RoundedCornerShape(8.dp), backgroundBrush = GoldPalette.GoldSelectedPillBrush) {
                    Text("Done", color = GoldPalette.TextOnGold, fontWeight = FontWeight.Bold, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp))
                }
            }

            SettingToggleRow(
                title = "Enable Subtitles by Default",
                subtitle = "Automatically display subtitle tracks when available",
                checked = s.subtitlesEnabled
            ) { checked ->
                controller.updateSettings { it.copy(subtitlesEnabled = checked) }
            }

            SettingActionRow(
                title = "Subtitle Text Size",
                subtitle = "Display size in internal video player",
                actionLabel = scales[s.subtitleTextScale.coerceIn(0, 2)]
            ) {
                controller.updateSettings { it.copy(subtitleTextScale = (it.subtitleTextScale + 1) % 3) }
            }

            SettingActionRow(
                title = "Preferred Subtitle Language",
                subtitle = "Language selected when multiple subtitle tracks exist",
                actionLabel = langs.firstOrNull { it.first == s.subtitleLanguage }?.second ?: "Auto"
            ) {
                val idx = langs.indexOfFirst { it.first == s.subtitleLanguage }.let { if (it < 0) 0 else it }
                val next = langs[(idx + 1) % langs.size]
                controller.updateSettings { it.copy(subtitleLanguage = next.first) }
            }
        }
    }
}

@Composable
private fun SettingsOptionListDialog(
    title: String,
    options: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onDismiss: () -> Unit
) {
    val selectedFocus = remember(title, options.size) { FocusRequester() }
    val closeFocus = remember(title) { FocusRequester() }
    LaunchedEffect(title, options.size) {
        kotlinx.coroutines.delay(40L)
        if (options.isNotEmpty()) {
            runCatching { selectedFocus.requestFocus() }
        } else {
            runCatching { closeFocus.requestFocus() }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onDismiss() }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.58f)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(16.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(16.dp))
                .focusGroup()
                .padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(title, color = GoldPalette.GoldBright, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                GoldFocusableSurface(onClick = onDismiss, focusRequester = closeFocus, shape = RoundedCornerShape(8.dp)) {
                    Icon(Icons.Rounded.Close, "Close", tint = GoldPalette.TextGoldLight, modifier = Modifier.padding(6.dp).size(18.dp))
                }
            }
            LazyColumn(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                items(options.indices.toList()) { idx ->
                    val selected = idx == selectedIndex
                    val targetIdx = selectedIndex.coerceIn(0, (options.size - 1).coerceAtLeast(0))
                    GoldFocusableSurface(
                        onClick = { onSelect(idx) },
                        focusRequester = if (idx == targetIdx) selectedFocus else null,
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(9.dp),
                        backgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = options[idx],
                                color = if (selected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                fontSize = 14.sp,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                            )
                            if (selected) {
                                Icon(Icons.Rounded.CheckCircle, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CategoryHidePickerDialog(
    title: String,
    categories: List<MediaCategory>,
    hiddenIds: Set<String>,
    onToggle: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val firstItemFocus = remember(title) { FocusRequester() }
    val doneFocus = remember(title) { FocusRequester() }
    LaunchedEffect(title, categories.isEmpty()) {
        kotlinx.coroutines.delay(40L)
        if (categories.isNotEmpty()) {
            runCatching { firstItemFocus.requestFocus() }
        } else {
            runCatching { doneFocus.requestFocus() }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onDismiss() }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize(0.84f)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(16.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(16.dp))
                .focusGroup()
                .padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f).padding(end = 10.dp)) {
                    Text(title, color = GoldPalette.GoldBright, fontSize = 18.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("Use remote Up/Down & press OK to hide or show a category", color = GoldPalette.TextMuted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                GoldFocusableSurface(onClick = onDismiss, focusRequester = doneFocus, shape = RoundedCornerShape(8.dp), backgroundBrush = GoldPalette.GoldSelectedPillBrush) {
                    Text("Done", color = GoldPalette.TextOnGold, fontWeight = FontWeight.Bold, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp))
                }
            }
            if (categories.isEmpty()) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text("No categories loaded yet", color = GoldPalette.TextMuted)
                }
            } else {
                LazyColumn(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    items(categories.indices.toList(), key = { idx -> categories[idx].id }) { idx ->
                        val cat = categories[idx]
                        val isHidden = hiddenIds.contains(cat.id)
                        GoldFocusableSurface(
                            onClick = { onToggle(cat.id) },
                            focusRequester = if (idx == 0) firstItemFocus else null,
                            modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(9.dp),
                            backgroundBrush = if (isHidden) GoldPalette.GoldTileBrush else GoldPalette.GoldHeroTileBrush
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.weight(1f)) {
                                    Icon(
                                        imageVector = if (isHidden) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                        contentDescription = null,
                                        tint = if (isHidden) Color(0xFFFF8A80) else GoldPalette.GoldBright,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Text(
                                        text = "${cat.name} (${cat.count})",
                                        color = if (isHidden) GoldPalette.TextMuted else GoldPalette.TextGoldLight,
                                        fontSize = 14.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                                Text(
                                    text = if (isHidden) "Hidden" else "Visible",
                                    color = if (isHidden) Color(0xFFFF8A80) else GoldPalette.GoldBright,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingActionRow(
    title: String,
    subtitle: String,
    actionLabel: String,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        backgroundBrush = BrushTileFallback
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(title, color = GoldPalette.TextGoldLight, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text(subtitle, color = GoldPalette.TextMuted, fontSize = 11.sp)
            }
            Spacer(Modifier.width(12.dp))
            Box(
                modifier = Modifier
                    .background(GoldPalette.GoldSelectedPillBrush, RoundedCornerShape(7.dp))
            ) {
                Text(
                    text = actionLabel,
                    color = GoldPalette.TextOnGold,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp)
                )
            }
        }
    }
}

@Composable
private fun SettingToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onToggle: (Boolean) -> Unit
) {
    GoldFocusableSurface(
        onClick = { onToggle(!checked) },
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        backgroundBrush = BrushTileFallback
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(title, color = GoldPalette.TextGoldLight, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text(subtitle, color = GoldPalette.TextMuted, fontSize = 11.sp)
            }
            Switch(
                checked = checked,
                onCheckedChange = null,
                modifier = Modifier.focusProperties { canFocus = false },
                colors = SwitchDefaults.colors(
                    checkedThumbColor = GoldPalette.TextOnGold,
                    checkedTrackColor = GoldPalette.GoldBright,
                    uncheckedThumbColor = GoldPalette.GoldPrimary,
                    uncheckedTrackColor = Color(0xFF20180B)
                )
            )
        }
    }
}

private val BrushTileFallback = Brush.linearGradient(
    listOf(Color(0xFF0E0B07), Color(0xFF141008))
)
